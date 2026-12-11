# frozen_string_literal: true

require_relative 'api'
require_relative 'resolver'

module PuppetX
  module ManageForeman
    # The API clients and lookup caches of the current Puppet run, one per
    # connection. The agent daemon keeps providers loaded between runs, so
    # the state is dropped whenever a new catalog is applied.
    module RunState
      @apis = {}
      @resolvers = {}
      @catalog_id = nil
      @generation = 0

      class << self
        def api(connection = 'default')
          @apis[connection] ||= Api.new(Client.for(connection))
        end

        def resolver(connection = 'default')
          @resolvers[connection] ||= Resolver.new(api(connection))
        end

        def reset!
          @apis = {}
          @resolvers = {}
          @generation += 1
        end

        # Changes whenever the state is reset, so providers can drop their caches.
        attr_reader :generation

        # Resets the state when a different catalog is seen.
        def track_catalog(catalog)
          return if catalog.nil? || catalog.object_id == @catalog_id

          @catalog_id = catalog.object_id
          reset!
        end
      end
    end
  end
end
