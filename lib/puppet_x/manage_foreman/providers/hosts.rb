# frozen_string_literal: true

module PuppetX
  module ManageForeman
    module Providers
      # Host groups: nested titles and Ansible roles.
      class Hostgroup < EntityProvider
        include Changes
        include NestedTitle
        include AnsibleRoles
      end

      # Hosts: owner (user or user group), image and Ansible roles.
      class Host < EntityProvider
        include Changes
        include AnsibleRoles

        def post_read(ctx, entity, resource)
          result = super
          case entity['owner_type']
          when 'User' then result[:owner] = ctx.resolver.label('users', entity['owner_id'])
          when 'Usergroup' then result[:owner_group] = ctx.resolver.label('usergroups', entity['owner_id'])
          end
          result[:image] = entity['image_name'] if entity['image_name']
          result
        end

        def post_payload(ctx, payload, should, current)
          if changed?(:owner, should, current)
            payload['owner_type'] = 'User'
            payload['owner_id'] = ctx.resolver.id('users', should[:owner])
          elsif changed?(:owner_group, should, current)
            payload['owner_type'] = 'Usergroup'
            payload['owner_id'] = ctx.resolver.id('usergroups', should[:owner_group])
          end
          if changed?(:image, should, current)
            compute_resource = should[:compute_resource] || (current && current[:compute_resource])
            raise Puppet::ResourceError, 'image needs compute_resource' unless compute_resource

            scope = { 'compute_resource_id' => ctx.resolver.id('compute_resources', compute_resource) }
            payload['image_id'] = ctx.resolver.id('images', should[:image], params: scope)
          end
          payload
        end
      end

      # Smart class parameters of the foreman_puppet plugin and the list of
      # their override values.
      class SmartClassParameter < SingletonProvider
        include TypedValue

        # @return [Hash, nil] the parameter as listed by the index
        def self.lookup(ctx, puppetclass, parameter)
          search = "puppetclass_name = #{Resolver.quote(puppetclass)} and key = #{Resolver.quote(parameter)}"
          ctx.api.list('smart_class_parameters', search: search).find do |e|
            e['parameter'] == parameter && (e['puppetclass_name'].nil? || e['puppetclass_name'] == puppetclass)
          end
        end

        def find_entity(ctx, name)
          found = self.class.lookup(ctx, name[:puppetclass], name[:parameter])
          found && show_entity(ctx, found['id'])
        end

        def list_resources(ctx)
          ctx.api.list(resource_name, search: 'override = true').map do |e|
            entity = show_entity(ctx, e['id'])
            name = { connection: ctx.connection, puppetclass: entity.dig('puppetclass', 'name') || entity['puppetclass_name'], parameter: entity['parameter'] }
            resource_from(ctx, entity, name)
          end
        end

        def post_read(_ctx, entity, resource)
          resource[:hidden_value] = Values.boolean(entity['hidden_value?']) if resource[:hidden_value].nil? && entity.key?('hidden_value?')
          resource[:override_value_order] = entity['override_value_order'].split("\n") if entity['override_value_order'].is_a?(String)
          resource[:parameter_type] = 'none' if entity.key?('parameter_type') && entity['parameter_type'].to_s.empty?
          resource[:override_values] = Array(entity['override_values']).map { |o| override_hash(o) }.sort_by { |o| o['match'] }
          resource
        end

        def insync?(context, name, property, is_hash, should_hash)
          type = should_hash[:parameter_type] || is_hash[:parameter_type]
          case property
          when :default_value then typed_insync?(should_hash[:default_value], is_hash[:default_value], type)
          when :override_values then override_values_insync?(should_hash[:override_values], is_hash[:override_values], type)
          else super
          end
        end

        def in_sync?(key, attribute, should, is)
          return super unless key == :default_value

          typed_insync?(should, is, @parameter_type)
        end

        def build_payload(ctx, should, current)
          @parameter_type = should[:parameter_type] || (current && current[:parameter_type])
          super
        end

        def post_payload(_ctx, payload, should, current)
          type = should[:parameter_type] || (current && current[:parameter_type])
          payload['default_value'] = Values.parameter_value_to_s(should[:default_value], type) if payload.key?('default_value')
          payload['override_value_order'] = Array(should[:override_value_order]).join("\n") if payload.key?('override_value_order')
          payload['parameter_type'] = '' if payload['parameter_type'] == 'none'
          if should[:override] == false
            payload.delete('parameter_type')
            %w[merge_default merge_overrides avoid_duplicates].each { |k| payload[k] = false if current && current[k.to_sym] }
          end
          payload
        end

        def after_save(ctx, name, entity, should, current)
          super
          desired = should[:override_values]
          return if desired.nil?

          type = should[:parameter_type] || (current && current[:parameter_type])
          return if current && override_values_insync?(desired, current[:override_values], type)

          scope = { 'smart_class_parameter_id' => entity['id'] }
          existing = ctx.api.list('override_values', params: scope).to_h { |o| [o['match'], o] }
          desired.each do |value|
            value = Values.stringify(value)
            payload = { 'match' => value['match'] }
            payload['value'] = Values.parameter_value_to_s(value['value'], type) if value.key?('value')
            payload['omit'] = value['omit'] if value.key?('omit')
            current_value = existing.delete(value['match'])
            if current_value.nil?
              ctx.api.create('override_values', payload, scope)
            elsif !override_values_insync?([value], [override_hash(current_value)], type)
              ctx.api.update('override_values', current_value['id'], payload, scope)
            end
          end
          existing.each_value { |o| ctx.api.delete('override_values', o['id'], scope) }
        end

        def override_hash(value)
          { 'match' => value['match'], 'value' => value['value'], 'omit' => value['omit'] ? true : false }
        end

        # Compares the matches and the keys given for each desired value.
        def override_values_insync?(should, is, type)
          should = Array(should).map { |o| Values.stringify(o) }.sort_by { |o| o['match'] }
          is = Array(is).map { |o| Values.stringify(o) }.sort_by { |o| o['match'] }
          return false unless should.map { |o| o['match'] } == is.map { |o| o['match'] }

          should.zip(is).all? do |desired, current|
            (!desired.key?('value') || typed_insync?(desired['value'], current['value'], type)) &&
              (!desired.key?('omit') || desired['omit'] == current['omit'])
          end
        end

        def canonical_value(attribute, value)
          return Values.sort_keys(Values.stringify(value)) if attribute.equal?(attributes[:override_values])

          super
        end
      end

      # A single override value of a smart class parameter.
      class SmartClassParameterOverrideValue < EntityProvider
        include TypedValue

        def scope_params(ctx, name)
          parameter = smart_class_parameter(ctx, name)
          parameter && { 'smart_class_parameter_id' => parameter['id'] }
        end

        def smart_class_parameter(ctx, name)
          @parameters ||= {}
          key = [ctx.connection, name[:puppetclass], name[:parameter], RunState.generation]
          @parameters[key] ||= SmartClassParameter.lookup(ctx, name[:puppetclass], name[:parameter])
        end

        def find_entity(ctx, name)
          params = scope_params(ctx, name)
          return nil if params.nil?

          found = ctx.api.list(resource_name, params: params).find { |o| o['match'] == name[:match] }
          found && show_entity(ctx, found['id'], params)
        end

        def list_resources(_ctx)
          []
        end

        def identity_payload(_ctx, should)
          { 'match' => should[:match] }
        end

        def insync?(context, name, property, is_hash, should_hash)
          return super unless property == :value

          ctx = session(context, name_hash(name)[:connection])
          typed_insync?(should_hash[:value], is_hash[:value], parameter_type(ctx, name_hash(name)))
        end

        def in_sync?(key, attribute, should, is)
          return super unless key == :value

          typed_insync?(should, is, @parameter_type)
        end

        def build_payload(ctx, should, current)
          @parameter_type = parameter_type(ctx, should)
          payload = super
          payload.delete('puppetclass')
          payload.delete('parameter')
          payload['value'] = Values.parameter_value_to_s(should[:value], @parameter_type) if payload.key?('value')
          payload
        end

        def parameter_type(ctx, name)
          parameter = smart_class_parameter(ctx, name)
          (parameter && parameter['parameter_type']) || 'string'
        end
      end

      # Imports Puppet classes from the Puppet server of a smart proxy.
      class PuppetclassesImport < ActionProvider
        def pending(ctx, name, should)
          changes = changes(import(ctx, name, should, true), should)
          return nil if changes.empty?

          "classes to import: #{changes.join(', ')}"
        end

        def run(ctx, name, should)
          result = import(ctx, name, should, false)
          ctx.context.notice(result['message']) if result.is_a?(Hash) && result['message']
        end

        def import(ctx, name, should, dryrun)
          proxy = ctx.resolver.find!('smart_proxies', name[:name])
          params = { 'id' => proxy['id'], 'dryrun' => dryrun }
          params['environment_id'] = ctx.resolver.id('environments', should[:environment]) if should[:environment]
          params['except'] = Array(should[:except]).join(',') unless Array(should[:except]).empty?
          ctx.api.call('smart_proxies', 'import_puppetclasses', params)
        end

        # @return [Array<String>] "environment (actions)" with something to do
        def changes(result, should)
          return [] unless result.is_a?(Hash)

          except = Array(should[:except]).map(&:to_s)
          results = result['results']
          results = [results] if results.is_a?(Hash)
          Array(results).filter_map do |env|
            actions = Array(env['actions']).map(&:to_s) - except
            "#{env['name']} (#{actions.join(', ')})" unless actions.empty?
          end
        end
      end

      # The power state of a host.
      class HostPower < SingletonProvider
        def find_entity(ctx, name)
          host = ctx.resolver.find('hosts', name[:name])
          return nil unless host

          status = ctx.api.call('hosts', 'power_status', 'id' => host['id'])
          { 'id' => host['id'], 'state' => status['state'] }
        end

        def list_resources(_ctx)
          []
        end

        def update_entity(ctx, _name, entity, payload, _should)
          action = (payload['state'] == 'on') ? 'start' : 'stop'
          ctx.api.call('hosts', 'power', 'id' => entity['id'], 'power_action' => action)
          entity
        end
      end
    end
  end
end
