# frozen_string_literal: true

require_relative 'kind_providers'

module PuppetX
  module ManageForeman
    # Providers with special cases of the Foreman API. The provider files in
    # lib/puppet/provider are generated (scripts/generate_types.rb) and
    # subclass the class of this module named after the type
    # (foremanapi_hostgroup => Hostgroup), or the base class of the kind.
    module Providers
      # @return [String] the base class of a type's provider
      def self.base_class_name(type_name)
        const = type_name.to_s.delete_prefix('foremanapi_').split('_').map(&:capitalize).join
        return "PuppetX::ManageForeman::Providers::#{const}" if const_defined?(const, false)

        case Specs.fetch(type_name)[:kind] || :entity
        when :singleton then 'PuppetX::ManageForeman::SingletonProvider'
        when :action then 'PuppetX::ManageForeman::ActionProvider'
        when :refresh then 'PuppetX::ManageForeman::RefreshProvider'
        else 'PuppetX::ManageForeman::EntityProvider'
        end
      end

      # Helpers of providers that handle custom attributes.
      module Changes
        # true if a custom attribute is set and differs from the current value
        def changed?(key, should, current)
          return false if should[key].nil?
          return true if current.nil?

          !in_sync?(key, attributes[key], should[key], current[key])
        end
      end

      # Objects with nested titles (host groups, locations): the namevar is
      # the full title, Foreman stores the name and the parent.
      module NestedTitle
        def identity_payload(ctx, should)
          parent, _sep, name = should[:name].to_s.rpartition('/')
          payload = { 'name' => name }
          payload['parent_id'] = ctx.resolver.id(resource_name, parent) unless parent.empty?
          payload
        end
      end

      # Templates that Foreman can lock: unlocked for an update and locked
      # again afterwards.
      module TemplateLocking
        def update_entity(ctx, name, entity, payload, should)
          return super unless entity['locked'] && payload.keys != ['locked']

          ctx.api.update(resource_name, entity['id'], { 'locked' => false }, scope_params(ctx, name) || {})
          payload = payload.merge('locked' => should[:locked].nil? || should[:locked])
          super
        end

        def delete_entity(ctx, name, entity)
          ctx.api.update(resource_name, entity['id'], { 'locked' => false }, scope_params(ctx, name) || {}) if entity['locked']
          super
        end
      end

      # Ansible roles of hosts and host groups (plugin foreman_ansible),
      # assigned with their own API action.
      module AnsibleRoles
        def post_read(ctx, entity, resource)
          result = super
          roles = entity['ansible_roles']
          result[:ansible_roles] = roles.map { |r| r['name'] } if roles.is_a?(Array)
          result
        end

        def after_save(ctx, name, entity, should, current)
          super
          return unless changed?(:ansible_roles, should, current)

          ctx.api.require_plugin('ansible', "#{type_name} ansible_roles")
          ids = resolve_ids(ctx, :ansible_roles, attributes[:ansible_roles], should[:ansible_roles])
          ctx.api.call(resource_name, 'assign_ansible_roles', 'id' => entity['id'], 'ansible_role_ids' => ids)
        end
      end

      # Values stored as text by parameter type (global parameters, smart
      # class parameters, override values).
      module TypedValue
        def typed_insync?(should, is, type)
          Values.parameter_value_to_s(should, type || 'string') == Values.parameter_value_to_s(is, type || 'string')
        end
      end
    end
  end
end

Dir[File.join(__dir__, 'providers', '*.rb')].sort.each { |file| require file }
