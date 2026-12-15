# frozen_string_literal: true

module PuppetX
  module ManageForeman
    module Providers
      # Locations: nested titles.
      class Location < EntityProvider
        include NestedTitle
      end

      # Users: internal authentication unless an auth source is given.
      class User < EntityProvider
        def post_payload(ctx, payload, _should, current)
          payload['auth_source_id'] ||= ctx.resolver.id('auth_sources', 'Internal') if current.nil?
          payload
        end
      end

      # External user groups embed their source as auth_source_<type>.
      class ExternalUsergroup < EntityProvider
        def post_read(_ctx, entity, resource)
          source = entity.find { |key, value| key.start_with?('auth_source') && value.is_a?(Hash) }
          resource[:auth_source] ||= source.last['name'] if source
          resource
        end
      end

      # LDAP sources: Foreman before 3.x only knows use_netgroups.
      class AuthSourceLdap < EntityProvider
        def post_payload(ctx, payload, _should, current)
          return payload unless payload.key?('ldap_group_membership')
          return payload if ctx.api.supports?(resource_name, current ? 'update' : 'create', 'ldap_group_membership')

          payload['use_netgroups'] = payload.delete('ldap_group_membership') == 'nis_netgroups'
          payload
        end

        def post_read(_ctx, entity, resource)
          resource[:ldap_group_membership] ||= (entity['use_netgroups'] ? 'nis_netgroups' : 'posix') if entity.key?('use_netgroups') && !entity.key?('ldap_group_membership')
          resource
        end
      end

      # Roles and their filters. Filters are compared as a set of
      # (permissions, search) and replaced as a whole when they differ.
      class Role < EntityProvider
        include Changes

        def post_read(ctx, entity, resource)
          filters = Array(entity['filters']).map { |f| ctx.api.show('filters', f['id']) }
          resource[:filters] = normalize_filters(filters.map { |f| { 'permissions' => Array(f['permissions']).map { |p| p['name'] }, 'search' => f['search'] } })
          resource
        end

        def insync?(context, name, property, is_hash, should_hash)
          return super unless property == :filters

          normalize_filters(should_hash[:filters]) == normalize_filters(is_hash[:filters])
        end

        def after_save(ctx, name, entity, should, current)
          super
          return unless changed?(:filters, should, current)

          Array(entity['filters']).each { |f| ctx.api.delete('filters', f['id']) }
          normalize_filters(should[:filters]).each do |filter|
            ids = filter['permissions'].map { |p| ctx.resolver.id('permissions', p) }
            payload = { 'role_id' => entity['id'], 'permission_ids' => ids }
            payload['search'] = filter['search'] unless filter['search'].empty?
            ctx.api.create('filters', payload)
          end
        end

        def normalize_filters(filters)
          normalized = Array(filters).map do |f|
            f = Values.stringify(f)
            { 'permissions' => Values.string_set(f['permissions']), 'search' => f['search'].to_s }
          end
          normalized.sort_by { |f| [f['permissions'], f['search']] }
        end
      end

      # Global parameters: values compared and sent as text of their type.
      class CommonParameter < EntityProvider
        include TypedValue

        def insync?(context, name, property, is_hash, should_hash)
          return super unless property == :value

          typed_insync?(should_hash[:value], is_hash[:value], should_hash[:parameter_type] || is_hash[:parameter_type])
        end

        def post_read(_ctx, entity, resource)
          resource[:hidden_value] = Values.boolean(entity['hidden_value?']) if resource[:hidden_value].nil? && entity.key?('hidden_value?')
          resource
        end

        def post_payload(_ctx, payload, should, _current)
          type = should[:parameter_type] || 'string'
          payload['value'] = Values.parameter_value_to_s(should[:value], type) if payload.key?('value') || payload.key?('parameter_type')
          payload
        end

        def in_sync?(key, attribute, should, is)
          return super unless key == :value

          typed_insync?(should, is, @parameter_type)
        end

        def build_payload(ctx, should, current)
          @parameter_type = should[:parameter_type] || (current && current[:parameter_type])
          super
        end
      end

      # Settings: values compared and sent as text of the setting's type.
      class Setting < SingletonProvider
        include TypedValue

        # Foreman shows the value of an encrypted setting (root_pass) as this.
        MASKED = '*****'

        def insync?(context, name, property, is_hash, should_hash)
          return super unless property == :value
          return true if masked?(is_hash[:value])

          typed_insync?(should_hash[:value], is_hash[:value], setting_type(is_hash[:settings_type]))
        end

        def in_sync?(key, attribute, should, is)
          return super unless key == :value
          return true if masked?(is)

          typed_insync?(should, is, setting_type(@settings_type))
        end

        # An encrypted setting that has a value can't be compared: it is set
        # while Foreman reports it empty, and then left alone.
        def masked?(value)
          value.to_s == MASKED
        end

        def build_payload(ctx, should, current)
          @settings_type = current && current[:settings_type]
          payload = super
          payload['value'] = Values.parameter_value_to_s(should[:value], setting_type(@settings_type)) if payload.key?('value')
          payload
        end

        def setting_type(type)
          case type.to_s
          when 'array', 'hash', 'boolean', 'integer' then type.to_s
          else 'string'
          end
        end
      end
    end
  end
end
