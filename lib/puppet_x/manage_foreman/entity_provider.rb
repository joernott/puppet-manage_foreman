# frozen_string_literal: true

require 'puppet/resource_api/simple_provider'
require_relative 'config'
require_relative 'run_state'
require_relative 'specs'
require_relative 'values'

module PuppetX
  module ManageForeman
    # The connection, API and resolver a provider works with.
    Session = Struct.new(:connection, :api, :resolver, :context) do
      def warn(message)
        context&.warning(message)
      end
    end

    # Base class of the providers of Foreman objects (foremanapi_*).
    #
    # The provider is driven by the type's entry in Specs: it finds the
    # object by its identifying field, reads the attributes from the show
    # response (translating ids of referenced objects into their names),
    # resolves names into ids when writing and only sends changed attributes.
    # Subclasses override the hooks for the special cases of an API.
    class EntityProvider < Puppet::ResourceApi::SimpleProvider
      # @return [Hash] the spec of the type, see Specs
      def spec
        @spec ||= Specs.fetch(type_name)
      end

      # The type name, derived from the provider class
      # (Puppet::Provider::ForemanapiDomain::ForemanapiDomain => foremanapi_domain).
      def type_name
        @type_name ||= self.class.name.split('::').last.gsub(%r{([a-z\d])([A-Z])}, '\1_\2').downcase.to_sym
      end

      def resource_name
        spec[:resource]
      end

      def attributes
        spec[:attributes]
      end

      def identity
        spec[:identity] || [:name]
      end

      # Resources of the catalog (names), or all objects of all connections
      # when listing (`puppet resource`).
      def get(context, names = nil)
        if names.nil? || names.empty?
          Config.connections.keys.flat_map { |connection| list_resources(session(context, connection)) }
        else
          names.filter_map do |name|
            name = name_hash(name)
            ctx = session(context, name[:connection])
            entity = find_entity(ctx, name)
            flush_warnings(ctx)
            next unless entity

            resource_from(ctx, entity, name)
          end
        end
      end

      def create(context, name, should)
        ctx = session(context, name[:connection])
        check_plugin(ctx)
        payload = build_payload(ctx, should, nil)
        entity = create_entity(ctx, name, payload, should)
        ctx.resolver.invalidate(resource_name)
        converge_lists(ctx, name, entity, should)
        after_save(ctx, name, entity, should, nil)
        flush_warnings(ctx)
      end

      # Foreman adds associations to some new objects on its own (e.g.
      # default templates to operating systems): set the lists again if
      # the new object differs, so one run converges.
      def converge_lists(ctx, name, entity, should)
        keys = attributes.select { |key, a| a[:type] == :entity_list && !a[:custom] && !a[:read_only] && !should[key].nil? }.keys
        return if keys.empty? || !entity.is_a?(Hash) || entity['id'].nil?

        fresh = show_entity(ctx, entity['id'], scope_params(ctx, name) || {})
        quiet = Session.new(ctx.connection, ctx.api, ctx.resolver, nil) # warnings were given on create
        payload = keys.each_with_object({}) do |key, result|
          attribute = attributes[key]
          actual = list_ids(fresh, key, attribute)
          desired = write_value(quiet, key, attribute, should[key])
          next if actual.nil? || actual.map(&:to_s).sort == desired.map(&:to_s).sort

          result[field_of(key, attribute)] = desired
        end
        update_entity(ctx, name, entity, payload, should) unless payload.empty?
      end

      # @return [Array, nil] the ids of an entity_list attribute in a show response
      def list_ids(entity, key, attribute)
        embedded = entity[(attribute[:embedded] || key).to_s]
        return embedded.map { |item| item['id'] } if embedded.is_a?(Array)

        field = field_of(key, attribute)
        entity.key?(field) ? Array(entity[field]) : nil
      end

      def update(context, name, should)
        ctx = session(context, name[:connection])
        entity, current = current_state(ctx, name)
        raise NotFoundError, missing_message(name) unless entity

        payload = build_payload(ctx, should, current)
        entity = update_entity(ctx, name, entity, payload, should) unless payload.empty?
        after_save(ctx, name, entity, should, current)
        flush_warnings(ctx)
      end

      # The error for an object that is gone when it is updated.
      def missing_message(name)
        "#{type_name} #{name.inspect} vanished"
      end

      def delete(context, name)
        ctx = session(context, name[:connection])
        entity, current = current_state(ctx, name)
        return unless entity

        begin
          delete_entity(ctx, name, entity)
        rescue ApiError => e
          raise unless e.status == 422 && release_associations(ctx, name, entity, current)

          delete_entity(ctx, name, entity)
        end
        ctx.resolver.invalidate(resource_name)
        flush_warnings(ctx)
      end

      # Some objects block each other's deletion through an association
      # (e.g. a subnet and its domains): clears the lists of the object.
      # @return [Boolean] whether anything was cleared
      def release_associations(ctx, name, entity, current)
        payload = attributes.each_with_object({}) do |(key, attribute), result|
          next unless attribute[:type] == :entity_list && !attribute[:custom] && !attribute[:read_only]
          next if current.nil? || Array(current[key]).empty?

          result[field_of(key, attribute)] = []
        end
        return false if payload.empty?

        update_entity(ctx, name, entity, payload, {})
        true
      end

      def canonicalize(_context, resources)
        resources.map { |resource| canonicalize_resource(resource) }
      end

      # Compares properties the way Foreman stores them. nil falls back to
      # Puppet's comparison.
      def insync?(_context, _name, property, is_hash, should_hash)
        attribute = attributes[property]
        return nil unless attribute
        # write-only values cannot be compared, they are sent with other changes
        return true if attribute[:secret] || attribute[:write_only]
        return true if unsupported_attribute?(property, attribute, should_hash)

        should = should_hash[property]
        is = is_hash[property]
        case attribute[:type]
        when :parameters, :nested_parameters
          Values.parameters_insync?(should, is)
        when :text
          Values.text(should) == Values.text(is)
        when :entity_list, :list
          attribute[:ordered] ? Array(should).map(&:to_s) == Array(is).map(&:to_s) : Values.string_set(should) == Values.string_set(is)
        when :hash, :data
          Values.sort_keys(Values.stringify(should)) == Values.sort_keys(Values.stringify(is))
        end
      end

      def canonicalize_resource(resource)
        result = resource.dup
        attributes.each do |key, attribute|
          next if result[key].nil?

          result[key] = canonical_value(attribute, result[key])
        end
        result
      end

      def canonical_value(attribute, value)
        case attribute[:type]
        when :entity_list, :list then attribute[:ordered] ? Array(value).map(&:to_s) : Values.string_set(value)
        when :parameters, :nested_parameters then Values.parameters(value)
        when :text then Values.text(value)
        when :integer then integer_or_value(value)
        when :hash, :data then Values.sort_keys(Values.stringify(value))
        else value
        end
      end

      # Integers given as strings; other values are left to the type check.
      def integer_or_value(value)
        Integer(value, 10)
      rescue ArgumentError, TypeError
        value
      end

      ### Hooks

      # Finds the object of a name, returns the full object or nil.
      def find_entity(ctx, name)
        params = scope_params(ctx, name)
        return nil if params.nil?

        found = ctx.resolver.find(resource_name, identity_value(name), search_by: search_by, params: params)
        found && show_entity(ctx, found['id'], params)
      end

      def show_entity(ctx, id, params = {})
        ctx.api.show(resource_name, id, (spec[:show_params] || {}).merge(params))
      end

      # The value searched for, by default the namevar name.
      def identity_value(name)
        name[:name]
      end

      def search_by
        spec[:search_by] || Resolver.search_by(resource_name)
      end

      # Params that scope the API resource (e.g. operatingsystem_id for
      # os_default_templates), nil if a scoping object does not exist.
      def scope_params(ctx, name)
        (spec[:scope] || {}).each_with_object({}) do |(param, key), params|
          attribute = attributes.fetch(key) { { type: :entity, resource: "#{key}s" } }
          found = ctx.resolver.find(attribute[:resource], name[key], search_by: attribute[:search_by])
          return nil unless found

          params[param] = found['id']
        end
      end

      def list_resources(ctx)
        return [] if spec[:scope]

        ctx.api.list(resource_name).map do |summary|
          entity = show_entity(ctx, summary['id'])
          name = { connection: ctx.connection }
          identity.each { |key| name[key] = entity[(key == :name) ? search_by : key.to_s] }
          resource_from(ctx, entity, name)
        end
      end

      def create_entity(ctx, name, payload, _should)
        ctx.api.create(resource_name, payload, scope_params(ctx, name) || {})
      end

      def update_entity(ctx, name, entity, payload, _should)
        ctx.api.update(resource_name, entity['id'], payload, scope_params(ctx, name) || {})
      end

      def delete_entity(ctx, name, entity)
        ctx.api.delete(resource_name, entity['id'], scope_params(ctx, name) || {})
      end

      # Called after creating or updating, e.g. to manage sub-resources.
      def after_save(ctx, _name, entity, should, current)
        attributes.each do |key, attribute|
          next unless attribute[:type] == :nested_parameters && !should[key].nil?

          ensure_nested_parameters(ctx, attribute, entity, should[key], current && current[key])
        end
      end

      # Adjusts the read resource (e.g. derived attributes).
      def post_read(_ctx, _entity, resource)
        resource
      end

      # The identifying fields of a new object, by default the name.
      def identity_payload(_ctx, should)
        return {} unless identity.include?(:name)

        { spec[:search_by] || 'name' => should[:name] }
      end

      # Adjusts the payload before it is sent.
      def post_payload(_ctx, payload, _should, _current)
        payload
      end

      ### Reading

      def resource_from(ctx, entity, name)
        resource = { ensure: 'present', connection: ctx.connection }
        identity.each { |key| resource[key] = name[key] }
        attributes.each do |key, attribute|
          next if attribute[:secret] || attribute[:write_only] || attribute[:custom] || identity.include?(key)

          value = read_attribute(ctx, entity, key, attribute)
          resource[key] = value unless value.nil?
        end
        resource = post_read(ctx, entity, resource)
        resource[:title] = title_of(resource)
        resource = canonicalize_resource(resource)
        current_cache[current_key(resource)] = [entity, resource]
        resource
      end

      def read_attribute(ctx, entity, key, attribute)
        field = (attribute[:read] || field_of(key, attribute)).to_s
        case attribute[:type]
        when :entity then read_entity(ctx, entity, key, attribute, field)
        when :entity_list then read_entity_list(ctx, entity, key, attribute, field)
        when :parameters then read_parameters(entity, attribute)
        when :nested_parameters then Values.parameters(nested_parameters(ctx, attribute, entity))
        when :boolean then entity.key?(field) ? Values.boolean(entity[field]) : nil
        when :integer then (entity[field].nil? || entity[field] == '') ? nil : Integer(entity[field])
        when :list then entity[field].nil? ? nil : Array(entity[field]).map(&:to_s)
        when :string then entity[field]&.to_s
        else entity[field]
        end
      end

      def read_parameters(entity, attribute)
        list = entity[attribute[:read] || 'parameters']
        list.nil? ? nil : Values.parameters(list)
      end

      def read_entity(ctx, entity, key, attribute, field)
        embedded = entity[(attribute[:embedded] || key).to_s]
        id = entity[field]
        id = embedded['id'] if id.nil? && embedded.is_a?(Hash)
        return nil if id.nil? || id == ''

        search = attribute[:search_by] || Resolver.search_by(attribute[:resource])
        ctx.resolver.remember(attribute[:resource], embedded, search) if embedded.is_a?(Hash) && embedded['id'] == id
        ctx.resolver.label(attribute[:resource], id, search_by: search)
      end

      def read_entity_list(ctx, entity, key, attribute, field)
        search = attribute[:search_by] || Resolver.search_by(attribute[:resource])
        embedded = entity[(attribute[:embedded] || key).to_s]
        if embedded.is_a?(Array)
          return embedded.map do |item|
            ctx.resolver.remember(attribute[:resource], item, search)
            item[search] || ctx.resolver.label(attribute[:resource], item['id'], search_by: search)
          end
        end
        return nil unless entity.key?(field)

        Array(entity[field]).map { |id| ctx.resolver.label(attribute[:resource], id, search_by: search) }
      end

      ### Writing

      # The payload of the attributes that are set in `should` and differ
      # from `current` (all set attributes when creating).
      def build_payload(ctx, should, current)
        payload = current ? {} : identity_payload(ctx, should)
        scoped = (spec[:scope] || {}).values
        attributes.each do |key, attribute|
          value = should[key]
          next if value.nil? || attribute[:read_only] || attribute[:custom] || attribute[:type] == :nested_parameters
          next if (attribute[:create_only] || attribute[:namevar]) && current
          next if scoped.include?(key)
          next if current && (attribute[:secret] || attribute[:write_only])
          next if current && in_sync?(key, attribute, value, current[key])

          field = field_of(key, attribute)
          next if field.nil?

          payload[field] = write_value(ctx, key, attribute, value)
        end
        # write-only values are sent along with other changes
        if current && !payload.empty?
          attributes.each do |key, attribute|
            next unless (attribute[:secret] || attribute[:write_only]) && !should[key].nil? && !attribute[:create_only] && !attribute[:custom]

            payload[field_of(key, attribute)] = write_value(ctx, key, attribute, should[key])
          end
        end
        post_payload(ctx, payload, should, current)
      end

      def in_sync?(key, attribute, should, is)
        result = insync?(nil, nil, key, { key => is }, { key => should })
        result.nil? ? canonical_value(attribute, should) == is : result
      end

      def write_value(ctx, key, attribute, value)
        value = Values.unwrap(value)
        case attribute[:type]
        when :entity then resolve_id(ctx, key, attribute, value)
        when :entity_list then resolve_ids(ctx, key, attribute, value)
        when :parameters then Values.parameters(value)
        when :text then Values.text(value)
        when :hash, :data then Values.stringify(value)
        else value
        end
      end

      def resolve_id(ctx, _key, attribute, value)
        ctx.resolver.id(attribute[:resource], value, search_by: attribute[:search_by], params: reference_scope(ctx, attribute))
      end

      def resolve_ids(ctx, key, attribute, values)
        Array(values).filter_map do |value|
          found = ctx.resolver.find(attribute[:resource], value, search_by: attribute[:search_by], params: reference_scope(ctx, attribute))
          if found.nil? && attribute[:association]
            ctx.warn("#{key}: '#{value}' does not exist (yet), it is associated when it is created")
            next
          end
          raise NotFoundError, "#{key}: #{Values.singular(attribute[:resource]).tr('_', ' ')} '#{value}' not found on #{ctx.api.client.url}" unless found

          found['id']
        end
      end

      def reference_scope(_ctx, _attribute)
        {}
      end

      # Values the server's API does not accept, such as `cacert` of LDAP
      # sources before Foreman 5.0 or the remote execution proxies of a subnet
      # without that plugin, cannot be set (the payload drops them with
      # a warning), so they are not compared either.
      CHECKED_TYPES = [nil, :string, :integer, :boolean, :text, :entity, :entity_list].freeze

      def unsupported_attribute?(key, attribute, should_hash)
        return false if should_hash[key].nil? || attribute[:custom] || attribute[:read_only] || attribute[:create_only]
        return false unless CHECKED_TYPES.include?(attribute[:type])

        !RunState.api(should_hash[:connection] || 'default').supports?(resource_name, 'update', field_of(key, attribute))
      rescue UnsupportedError
        false
      end

      def field_of(key, attribute)
        return attribute[:field] if attribute.key?(:field)

        case attribute[:type]
        when :entity then "#{key}_id"
        when :entity_list then "#{Values.singular(key)}_ids"
        else key.to_s
        end
      end

      ### Parameters managed through /api/<scope>/:id/parameters

      def nested_parameters(ctx, attribute, entity)
        ctx.api.list('parameters', params: { attribute[:scope_param] => entity['id'], 'show_hidden' => true })
      end

      def ensure_nested_parameters(ctx, attribute, entity, desired, _current)
        scope = { attribute[:scope_param] => entity['id'] }
        current = nested_parameters(ctx, attribute, entity).to_h { |p| [p['name'], p] }
        Values.parameters(desired).each do |param|
          existing = current.delete(param['name'])
          if existing.nil?
            ctx.api.create('parameters', param, scope)
          elsif !Values.parameters_insync?([param], [existing])
            ctx.api.update('parameters', existing['id'], param, scope)
          end
        end
        current.each_value { |param| ctx.api.delete('parameters', param['id'], scope) }
      end

      ### Helpers

      def session(context, connection)
        connection ||= 'default'
        Session.new(connection, RunState.api(connection), RunState.resolver(connection), context)
      end

      def flush_warnings(ctx)
        ctx.api.warnings.uniq.each { |w| ctx.warn(w) }
        ctx.api.warnings.clear
      end

      def check_plugin(ctx)
        ctx.api.require_plugin(spec[:plugin], type_name) if spec[:plugin]
      end

      def name_hash(name)
        return { connection: 'default', name: name } unless name.is_a?(Hash)

        { connection: 'default' }.merge(name.compact)
      end

      def current_key(name)
        [name[:connection] || 'default'] + identity.map { |key| name[key].to_s }
      end

      # [raw entity, resource] as read by get, re-read if not cached
      def current_state(ctx, name)
        cached = current_cache[current_key(name)]
        return cached if cached

        entity = find_entity(ctx, name)
        return [nil, nil] unless entity

        resource_from(ctx, entity, name)
        current_cache[current_key(name)]
      end

      # Objects read in this run. Providers stay loaded between the runs of
      # the agent daemon, so the cache is dropped with the run state.
      def current_cache
        if @current.nil? || @generation != RunState.generation
          @current = {}
          @generation = RunState.generation
        end
        @current
      end

      def title_of(resource)
        format = spec[:title] || '%{name}'
        title = format.gsub(%r{%\{(\w+)\}}) { resource[Regexp.last_match(1).to_sym].to_s }
        # The Resource API checks that the title parses back to all namevars,
        # so it always contains the connection.
        "[#{resource[:connection] || 'default'}] #{title}"
      end
    end
  end
end
