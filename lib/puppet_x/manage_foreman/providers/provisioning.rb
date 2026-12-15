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

      # Provisioning templates: without template_kind and snippet, a new
      # template takes its kind from the metadata header (`kind: snippet` for
      # a snippet). A snippet has no template kind.
      class ProvisioningTemplate < EntityProvider
        include TemplateLocking

        def post_payload(ctx, payload, should, current)
          if current.nil? && should[:template_kind].nil? && should[:snippet].nil?
            kind = Values.template_metadata(should[:template])['kind']
            if kind.to_s == 'snippet'
              payload['snippet'] = true
            elsif kind
              payload['template_kind_id'] = ctx.resolver.id('template_kinds', kind)
            end
          end
          payload.delete('template_kind_id') if should[:snippet]
          payload
        end
      end

      # Partition tables
      class Ptable < EntityProvider
        include TemplateLocking
      end
    end
  end
end
