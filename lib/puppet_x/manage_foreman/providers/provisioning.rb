# frozen_string_literal: true

module PuppetX
  module ManageForeman
    module Providers
      # Operating systems are identified by their title, which Foreman
      # derives from the description.
      class Operatingsystem < EntityProvider
        def identity_payload(_ctx, should)
          { 'description' => should[:name] }
        end
      end

      # Default templates of an operating system, one per template kind.
      class OsDefaultTemplate < EntityProvider
        def find_entity(ctx, name)
          params = scope_params(ctx, name)
          return nil if params.nil?

          kind = ctx.resolver.find('template_kinds', name[:template_kind])
          return nil unless kind

          found = ctx.api.list(resource_name, params: params).find { |e| e['template_kind_id'] == kind['id'] }
          found && show_entity(ctx, found['id'], params)
        end

        def list_resources(ctx)
          ctx.api.list('operatingsystems').flat_map do |os|
            ctx.api.list(resource_name, params: { 'operatingsystem_id' => os['id'] }).map do |e|
              name = { connection: ctx.connection, operatingsystem: os['title'], template_kind: e['template_kind_name'] }
              resource_from(ctx, show_entity(ctx, e['id'], 'operatingsystem_id' => os['id']), name)
            end
          end
        end
      end

      # Provisioning templates: the kind `snippet` sets the snippet flag,
      # an unset kind comes from the metadata header.
      class ProvisioningTemplate < EntityProvider
        include TemplateLocking

        def read_attribute(ctx, entity, key, attribute)
          return 'snippet' if key == :kind && entity['snippet']

          super
        end

        def write_value(ctx, key, attribute, value)
          return nil if key == :kind && value.to_s == 'snippet'

          super
        end

        def post_payload(ctx, payload, should, current)
          kind = should[:kind]
          kind ||= Values.template_metadata(should[:template])['kind'] if current.nil?
          if kind.to_s == 'snippet'
            payload.delete('template_kind_id')
            payload['snippet'] = true if current.nil? || current[:kind] != 'snippet'
          elsif kind && (current.nil? || current[:kind] != kind.to_s)
            payload['template_kind_id'] = ctx.resolver.id('template_kinds', kind)
            payload['snippet'] = false if current && current[:kind] == 'snippet'
          end
          payload
        end
      end

      # Partition tables
      class PartitionTable < EntityProvider
        include TemplateLocking
      end
    end
  end
end
