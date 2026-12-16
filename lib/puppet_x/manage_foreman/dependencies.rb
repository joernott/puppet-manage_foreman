# frozen_string_literal: true

require_relative 'config'
require_relative 'run_state'
require_relative 'specs'

module PuppetX
  module ManageForeman
    # Orders foremanapi_* resources by the objects they reference.
    #
    # Each attribute that references other Foreman objects (entity and
    # entity_list attributes, see Specs) makes the resource depend on the
    # resources managing those objects, on the same connection. When both
    # are absent the order is reversed: the referencing object is deleted
    # first. Extra dependencies come from the `refs` of a spec:
    #
    #   from: :parent_title          the parent of a nested title (Parent/Child)
    #   from: :any                   all resources of the type, optionally
    #                                only `when:` an attribute is set
    #   from: :setting_value         the object a setting names (default_location, ...)
    #   from: :smart_class_parameter the parameter of an override value
    #
    # Many-to-many associations that both sides may declare (operating
    # systems and templates, media, partition tables, architectures) only
    # create a dependency from the side that declares it. If both sides do,
    # the type with the lower `precedence` comes first.
    module Dependencies
      # Settings whose value names a Foreman object.
      SETTING_REFS = {
        'default_location' => :foremanapi_location,
        'default_organization' => :foremanapi_organization,
        'default_puppet_environment' => :foremanapi_environment,
        'authorize_login_delegation_auth_source_user_autocreate' => :foremanapi_auth_source_ldap,
      }.freeze

      # API resources that no type is named after, and the type whose
      # objects references to them name (auth_source of users and external
      # user groups).
      RESOURCE_TYPES = {
        'auth_sources' => :foremanapi_auth_source_ldap,
      }.freeze

      class << self
        # Adds the autorequire and autobefore rules to a generated type, and
        # keeps titles intact (see manifest_title).
        def install(type_class, type_name)
          type_name = type_name.to_sym
          type_class.singleton_class.prepend(title_keeper(type_name))
          targets(type_name).each do |target|
            type_class.autorequire(target) { Dependencies.related(self, type_name, target, :require) }
            type_class.autobefore(target) { Dependencies.related(self, type_name, target, :before) }
          end
          (Specs.fetch(type_name)[:subscribes] || []).each do |source|
            type_class.autosubscribe(source) { Dependencies.subscribed(self, source) }
          end
          type_class.autorequire(:file) do
            RunState.track_catalog(catalog)
            [Config.path]
          end
        end

        # The Resource API creates the resource from a hash without title,
        # so Puppet takes the title from `name`. That would drop the
        # [connection] prefix and the other parts of composite titles (and
        # fail to parse them), so the title is rebuilt from the namevars.
        def title_keeper(type_name)
          Module.new do
            define_method(:hash2resource) do |hash|
              unless hash.key?(:title) || hash.key?('title')
                title = Dependencies.manifest_title(type_name, hash)
                hash = hash.merge(title: title) if title
              end
              super(hash)
            end
          end
        end

        # The resources of a type that notify a refresh-only resource: all
        # of them on its connection (see the spec key `subscribes`).
        def subscribed(resource, source)
          catalog = resource.catalog
          return [] if catalog.nil?

          catalog_index(catalog, source, resource[:connection] || 'default').values.uniq
        end

        # @return [String, nil] the title as written in manifests: the title
        #   format of the type, prefixed with [connection] unless it is the
        #   default connection; nil if a namevar is missing
        def manifest_title(type_name, hash)
          spec = Specs.fetch(type_name)
          value = ->(key) { hash[key.to_sym] || hash[key.to_s] }
          return nil if (spec[:identity] || [:name]).any? { |key| value.call(key).nil? }

          title = (spec[:title] || '%{name}').gsub(%r{%\{(\w+)\}}) { value.call(Regexp.last_match(1)).to_s }
          connection = (value.call(:connection) || 'default').to_s
          (connection == 'default') ? title : "[#{connection}] #{title}"
        end

        # @return [Hash{String => Symbol}] API resource => the type managing its objects
        def resource_types
          @resource_types ||= Specs.all.each_with_object(RESOURCE_TYPES.dup) do |(name, spec), map|
            next unless (spec[:kind] || :entity) == :entity

            map[spec[:resource]] ||= name
          end
        end

        # Types a type can depend on.
        def targets(type_name)
          spec = Specs.fetch(type_name)
          types = spec[:attributes].values.filter_map { |a| reference_type(a) }
          types += (spec[:refs] || []).flat_map { |ref| ref[:type] ? [ref[:type]] : SETTING_REFS.values }
          types.uniq
        end

        # The resources of a target type the resource depends on: as
        # dependencies (:require) or as resources to delete afterwards (:before).
        def related(resource, type_name, target, direction)
          catalog = resource.catalog
          return [] if catalog.nil?

          found = references(resource, type_name, target).uniq
          found = found.select do |other|
            both_absent = absent?(resource) && absent?(other)
            (direction == :before) ? both_absent : !both_absent
          end
          found += absent_references(resource, type_name, target) if direction == :before && absent?(resource)
          found.uniq
        end

        # Absent resources usually have no attributes, so the references of
        # their objects are unknown: they are deleted before all absent
        # resources of the types they can reference (e.g. subnets before
        # domains before smart proxies). Associations that both sides may
        # declare do not prevent deleting either side and are left out, as
        # are references to the own type (nested titles handle those).
        def absent_references(resource, type_name, target)
          return [] if target == type_name || !deletion_targets(type_name).include?(target)

          index = catalog_index(resource.catalog, target, resource[:connection] || 'default')
          index.values.uniq.select { |other| absent?(other) && !other.equal?(resource) }
        end

        # Types whose objects can be in use by objects of a type.
        def deletion_targets(type_name)
          @deletion_targets ||= {}
          types = Specs.fetch(type_name)[:attributes].values.filter_map { |a| reference_type(a) unless a[:association] }
          @deletion_targets[type_name] ||= types.uniq - [type_name]
        end

        def references(resource, type_name, target)
          spec = Specs.fetch(type_name)
          connection = resource[:connection] || 'default'
          index = catalog_index(resource.catalog, target, connection)
          result = []
          spec[:attributes].each do |key, attribute|
            next unless reference_type(attribute) == target

            Array(value_of(resource, key)).each do |value|
              other = index[value.to_s]
              next if other.nil? || other.equal?(resource)
              next if attribute[:association] && association_reversed?(type_name, attribute, other)

              result << other
            end
          end
          (spec[:refs] || []).each { |ref| result.concat(extra_references(resource, ref, target, index)) }
          result.reject { |other| other.equal?(resource) }
        end

        def extra_references(resource, ref, target, index)
          case ref[:from]
          when :parent_title
            return [] unless ref[:type] == target

            parent = resource[:name].to_s.rpartition('/').first
            parent.empty? ? [] : [index[parent]].compact
          when :any
            return [] unless ref[:type] == target
            return [] if ref[:when] && empty?(value_of(resource, ref[:when]))

            index.values.uniq
          when :setting_value
            return [] unless SETTING_REFS[resource[:name].to_s] == target

            [index[Values.unwrap(value_of(resource, :value)).to_s]].compact
          when :smart_class_parameter
            return [] unless ref[:type] == target

            [index["#{resource[:puppetclass]}::#{resource[:parameter]}"]].compact
          else
            []
          end
        end

        # true if the other side of an association also declares it and
        # comes first, so it depends on this resource instead.
        def association_reversed?(type_name, _attribute, other)
          other_type = other.class.name.to_sym
          other_spec = Specs.fetch(other_type)
          own_resource = Specs.fetch(type_name)[:resource]
          inverse = other_spec[:attributes].find { |_, a| a[:association] && a[:resource] == own_resource }
          return false if inverse.nil? || empty?(value_of(other, inverse.first))

          (other_spec[:precedence] || 0) > (Specs.fetch(type_name)[:precedence] || 0)
        end

        # The resources of a type in the catalog by the label other objects
        # use for them (name, title, login, ...), for one connection.
        def catalog_index(catalog, type_name, connection)
          @indexes ||= {}
          key = [catalog.object_id, type_name, connection]
          @indexes.clear if @indexes.size > 200
          @indexes[key] ||= begin
            spec = Specs.fetch(type_name)
            catalog.resources.each_with_object({}) do |res, index|
              next unless res.is_a?(Puppet::Type) && res.class.name.to_s == type_name.to_s
              next unless (res[:connection] || 'default') == connection

              labels(res, spec).each { |label| index[label] ||= res }
            end
          end
        end

        def labels(res, spec)
          identity = spec[:identity] || [:name]
          format = spec[:title] || '%{name}'
          label = format.gsub(%r{%\{(\w+)\}}) { res[Regexp.last_match(1).to_sym].to_s }
          labels = [label]
          labels << res[:name].to_s if identity == [:name]
          labels.uniq
        end

        def reference_type(attribute)
          return nil unless %i[entity entity_list].include?(attribute[:type])

          resource_types[attribute[:resource]]
        end

        def value_of(resource, key)
          resource[key]
        rescue StandardError
          nil
        end

        def absent?(resource)
          resource[:ensure].to_s == 'absent'
        rescue StandardError
          false
        end

        def empty?(value)
          value.nil? || (value.respond_to?(:empty?) && value.empty?)
        end
      end
    end
  end
end
