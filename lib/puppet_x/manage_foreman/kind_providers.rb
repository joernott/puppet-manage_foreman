# frozen_string_literal: true

require_relative 'entity_provider'

module PuppetX
  module ManageForeman
    # Base of types whose objects always exist (settings, smart class
    # parameters, the power state of hosts): there is no ensure, Puppet
    # only changes their attributes.
    class SingletonProvider < EntityProvider
      def set(context, changes)
        changes.each do |name, change|
          name = name_hash(name)
          should = change[:should]
          is = change.key?(:is) ? change[:is] : get(context, [name]).first
          raise NotFoundError, missing_message(name.merge(should || {})) if is.nil?

          context.updating(name) { update(context, name, should) }
        end
      end

      # Singletons come from Foreman and its plugins and are never created,
      # so a missing one usually belongs to a plugin that is not installed.
      def missing_message(name)
        "#{type_name} '#{title_of(name)}' does not exist on connection '#{name[:connection] || 'default'}' " \
          '(is the Foreman plugin that adds it installed?)'
      end

      def resource_from(ctx, entity, name)
        resource = super
        resource.delete(:ensure)
        resource
      end

      def create(_context, name, _should)
        raise Puppet::ResourceError, "#{type_name} #{name.inspect} cannot be created"
      end

      def delete(_context, name)
        raise Puppet::ResourceError, "#{type_name} #{name.inspect} cannot be deleted"
      end
    end

    # Base of types that trigger an API action when Foreman reports that
    # there is something to do (e.g. puppetclasses_import). The check runs
    # as the insync? of the hidden trigger property of the Resource API.
    class ActionProvider < EntityProvider
      def get(_context, names = nil)
        return [] if names.nil? || names.empty?

        names.map do |name|
          name = name_hash(name)
          name.merge(title: title_of(name))
        end
      end

      def set(context, changes)
        changes.each do |name, change|
          name = name_hash(name)
          ctx = session(context, name[:connection])
          check_plugin(ctx)
          context.updating(name) { run(ctx, name, change[:should] || {}) }
          flush_warnings(ctx)
        end
      end

      def insync?(context, name, property, _is_hash, should_hash)
        return nil unless property == :rsapi_custom_insync_trigger

        name = name_hash(name)
        ctx = session(context, name[:connection])
        check_plugin(ctx)
        pending = pending(ctx, name, should_hash)
        flush_warnings(ctx)
        pending.nil? || [false, pending]
      end

      # @return [String, nil] what the action would do, nil if nothing
      def pending(_ctx, _name, _should)
        nil
      end

      def run(_ctx, _name, _should); end
    end

    # Base of refresh-only types: the resource does nothing in a normal run
    # and calls the API when another resource notifies it.
    class RefreshProvider < ActionProvider
      def insync?(_context, _name, _property, _is_hash, _should_hash)
        true
      end

      def set(_context, _changes); end

      # Called by the refresh method of the type.
      def refresh(context, name, values)
        name = name_hash(name)
        ctx = session(context, name[:connection])
        check_plugin(ctx)
        context.info("running #{type_name} '#{title_of(name)}'")
        run(ctx, name, values)
        flush_warnings(ctx)
      end

      # The values of a type instance that a refresh uses.
      def self.values_of(resource, spec)
        name = { connection: resource[:connection] || 'default' }
        (spec[:identity] || [:name]).each { |key| name[key] = resource[key] }
        values = spec[:attributes].keys.each_with_object({}) do |key, hash|
          value = resource[key]
          hash[key] = value unless value.nil?
        end
        [name, values]
      end
    end
  end
end
