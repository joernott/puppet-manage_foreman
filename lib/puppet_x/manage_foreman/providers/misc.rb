# frozen_string_literal: true

require 'digest'

module PuppetX
  module ManageForeman
    module Providers
      # VM attributes of a compute profile on a compute resource. Only the
      # keys given in vm_attrs are compared.
      class ComputeAttribute < EntityProvider
        def find_entity(ctx, name)
          ids = scope_params(ctx, name)
          return nil if ids.nil?

          profile = ctx.api.show('compute_profiles', ids['compute_profile_id'])
          found = Array(profile['compute_attributes']).find { |a| a['compute_resource_id'] == ids['compute_resource_id'] }
          found && ctx.api.show(resource_name, found['id'], ids)
        end

        def scope_params(ctx, name)
          profile = ctx.resolver.find('compute_profiles', name[:compute_profile])
          resource = ctx.resolver.find('compute_resources', name[:compute_resource])
          return nil unless profile && resource

          { 'compute_profile_id' => profile['id'], 'compute_resource_id' => resource['id'] }
        end

        def list_resources(_ctx)
          []
        end

        def insync?(context, name, property, is_hash, should_hash)
          return super unless property == :vm_attrs

          is = Values.stringify(is_hash[:vm_attrs] || {})
          Values.stringify(should_hash[:vm_attrs] || {}).all? { |k, v| Values.sort_keys(is[k]).to_s == Values.sort_keys(v).to_s }
        end

        def post_payload(_ctx, payload, should, current)
          # send the complete attributes, Foreman replaces them
          payload['vm_attrs'] = Values.stringify(current[:vm_attrs] || {}).merge(Values.stringify(should[:vm_attrs])) if current && payload.key?('vm_attrs')
          payload
        end

        def delete_entity(_ctx, name, _entity)
          raise Puppet::ResourceError, "#{type_name} #{name.inspect}: the Foreman API cannot delete compute attributes"
        end
      end

      # Bookmarks are unique per controller.
      class Bookmark < EntityProvider
        def find_entity(ctx, name)
          found = ctx.api.list(resource_name, search: "name = #{Resolver.quote(name[:name])}").find do |b|
            b['name'] == name[:name] && b['controller'] == name[:controller]
          end
          found && show_entity(ctx, found['id'])
        end
      end

      # Remote execution job templates: locking, defaults from the metadata
      # header and the template inputs.
      class JobTemplate < EntityProvider
        include Changes
        include TemplateLocking

        INPUT_KEYS = %w[name input_type description required advanced fact_name variable_name puppet_class_name
                        puppet_parameter_name options value_type resource_type hidden_value default].freeze

        def post_read(ctx, entity, resource)
          inputs = ctx.api.list('template_inputs', params: { 'template_id' => entity['id'] })
          resource[:template_inputs] = inputs.map { |i| normalize_input(i) }.sort_by { |i| i['name'] }
          resource
        end

        def insync?(context, name, property, is_hash, should_hash)
          return super unless property == :template_inputs

          inputs_insync?(should_hash[:template_inputs], is_hash[:template_inputs])
        end

        def in_sync?(key, attribute, should, is)
          (key == :template_inputs) ? inputs_insync?(should, is) : super
        end

        def post_payload(_ctx, payload, should, current)
          return payload if current

          metadata = Values.template_metadata(should[:template])
          %w[job_category provider_type description_format].each do |key|
            payload[key] ||= metadata[key] if metadata[key]
          end
          payload
        end

        def after_save(ctx, name, entity, should, current)
          super
          return unless changed?(:template_inputs, should, current)

          scope = { 'template_id' => entity['id'] }
          existing = ctx.api.list('template_inputs', params: scope).to_h { |i| [i['name'], i] }
          Array(should[:template_inputs]).each do |input|
            input = input_payload(input)
            current_input = existing.delete(input['name'])
            if current_input.nil?
              ctx.api.create('template_inputs', input, scope)
            elsif !inputs_insync?([input], [normalize_input(current_input)])
              ctx.api.update('template_inputs', current_input['id'], input, scope)
            end
          end
          existing.each_value { |i| ctx.api.delete('template_inputs', i['id'], scope) }
        end

        def input_payload(input)
          input = Values.stringify(input).slice(*INPUT_KEYS)
          input['options'] = Array(input['options']).join("\n") if input.key?('options')
          input
        end

        def normalize_input(input)
          input = Values.stringify(input).slice(*INPUT_KEYS)
          input['options'] = input['options'].split(%r{\r?\n}) if input['options'].is_a?(String)
          input.compact
        end

        # Compares the names and the keys given for each desired input.
        def inputs_insync?(should, is)
          should = Array(should).map { |i| normalize_input(i) }.sort_by { |i| i['name'] }
          is = Array(is).map { |i| normalize_input(i) }.sort_by { |i| i['name'] }
          return false unless should.map { |i| i['name'] } == is.map { |i| i['name'] }

          should.zip(is).all? { |desired, current| desired.all? { |k, v| v.to_s == current[k].to_s || (v == [] && current[k].nil?) } }
        end

        def canonical_value(attribute, value)
          return Array(value).map { |i| normalize_input(i) }.sort_by { |i| i['name'] } if attribute.equal?(attributes[:template_inputs])

          super
        end
      end

      # SCAP files are compared by their SHA256 digest.
      module ScapFile
        include Changes

        def post_read(_ctx, entity, resource)
          resource[:scap_file] = "sha256:#{entity['digest']}" if entity['digest']
          resource
        end

        def insync?(context, name, property, is_hash, should_hash)
          return super unless property == :scap_file

          scap_insync?(should_hash[:scap_file], is_hash[:scap_file])
        end

        def in_sync?(key, attribute, should, is)
          (key == :scap_file) ? scap_insync?(should, is) : super
        end

        def scap_insync?(should, is)
          return true if should.nil?

          is.to_s == "sha256:#{Digest::SHA256.hexdigest(Values.text(should))}"
        end

        def post_payload(_ctx, payload, should, current)
          payload['scap_file'] = Values.text(should[:scap_file]) if changed?(:scap_file, should, current)
          payload
        end
      end

      # SCAP contents (plugin foreman_openscap)
      class ScapContent < EntityProvider
        include ScapFile
      end

      # SCAP tailoring files (plugin foreman_openscap)
      class ScapTailoringFile < EntityProvider
        include ScapFile
      end

      # Compliance policies: the profiles are found by title within the
      # SCAP content or tailoring file.
      class ScapPolicy < EntityProvider
        include Changes

        PROFILES = {
          scap_content_profile: %w[scap_content scap_contents scap_content_profiles],
          tailoring_file_profile: %w[tailoring_file tailoring_files tailoring_file_profiles],
        }.freeze

        def post_read(ctx, entity, resource)
          PROFILES.each do |key, (owner, resource_name, list)|
            id = entity["#{key}_id"]
            next if id.nil? || entity["#{owner}_id"].nil?

            profile = Array(ctx.api.show(resource_name, entity["#{owner}_id"])[list]).find { |p| p['id'] == id }
            resource[key] = profile['title'] if profile
          end
          resource
        end

        def post_payload(ctx, payload, should, current)
          PROFILES.each do |key, (owner, resource_name, list)|
            next unless changed?(key, should, current)

            owner_name = should[owner.to_sym] || (current && current[owner.to_sym])
            raise Puppet::ResourceError, "#{key} needs #{owner}" unless owner_name

            owner_entity = ctx.api.show(resource_name, ctx.resolver.id(resource_name, owner_name, search_by: attributes[owner.to_sym][:search_by]))
            profile = Array(owner_entity[list]).find { |p| p['title'] == should[key] }
            raise NotFoundError, "#{key} '#{should[key]}' not found in #{owner} '#{owner_name}'" unless profile

            payload["#{key}_id"] = profile['id']
          end
          payload
        end
      end

      # Starts a remote execution job.
      class JobInvocation < RefreshProvider
        def run(ctx, name, values)
          payload = { 'targeting_type' => values[:targeting_type] || 'static_query' }
          payload['job_template_id'] = ctx.resolver.id('job_templates', values[:job_template]) if values[:job_template]
          payload['feature'] = values[:feature] if values[:feature]
          payload['search_query'] = values[:search_query] if values[:search_query]
          payload['bookmark_id'] = ctx.resolver.id('bookmarks', values[:bookmark]) if values[:bookmark]
          payload['inputs'] = Values.stringify(Values.unwrap(values[:inputs])) if values[:inputs]
          %i[randomized_ordering execution_timeout_interval description_format].each do |key|
            payload[key.to_s] = values[key] unless values[key].nil?
          end
          %i[ssh concurrency_control scheduling].each do |key|
            payload[key.to_s] = Values.stringify(values[key]) if values[key]
          end
          raise Puppet::ResourceError, "#{name[:name]}: give job_template or feature" unless payload['job_template_id'] || payload['feature']
          raise Puppet::ResourceError, "#{name[:name]}: give search_query or bookmark" unless payload['search_query'] || payload['bookmark_id']

          job = ctx.api.create(resource_name, payload)
          ctx.context.notice("started job #{job['id']}: #{job['description']}") if job.is_a?(Hash)
        end
      end

      # Refreshes the features of a smart proxy.
      class SmartProxyRefresh < RefreshProvider
        def run(ctx, name, _values)
          proxy = ctx.resolver.find!('smart_proxies', name[:name])
          ctx.api.call('smart_proxies', 'refresh', 'id' => proxy['id'])
        end
      end

      # Writes the global PXE menus (pxelinux.cfg/default, grub2 and iPXE
      # defaults) to all TFTP smart proxies.
      class BuildPxeDefault < RefreshProvider
        def run(ctx, _name, _values)
          result = ctx.api.call('provisioning_templates', 'build_pxe_default', {})
          message = result.is_a?(Hash) ? result['message'] : nil
          ctx.context.notice(message || 'built the default PXE menus')
        end
      end

      # Imports templates from git (plugin foreman_templates).
      class TemplatesImport < RefreshProvider
        def run(ctx, _name, values)
          payload = {}
          %i[repo branch dirname filter negate prefix associate force lock verbose http_proxy_policy].each do |key|
            payload[key.to_s] = values[key] unless values[key].nil?
          end
          payload['http_proxy_id'] = ctx.resolver.id('http_proxies', values[:http_proxy]) if values[:http_proxy]
          %i[organizations locations].each do |key|
            next unless values[key]

            resource = key.to_s
            payload["#{Values.singular(resource)}_ids"] = Array(values[key]).map { |v| ctx.resolver.id(resource, v) }
          end
          result = ctx.api.call('templates', 'import', payload)
          templates = result.is_a?(Hash) ? Array(result.dig('message', 'templates')) : []
          failed = templates.reject { |t| t['imported'] }
          ctx.context.notice("imported #{templates.size - failed.size} templates")
          failed.each { |t| ctx.warn("template #{t['name']} not imported: #{t['additional_errors'] || t['exception']}") }
        end
      end
    end
  end
end
