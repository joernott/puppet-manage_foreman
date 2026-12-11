# frozen_string_literal: true

require 'set'

module PuppetX
  module ManageForeman
    # Raised when the server's API does not offer a resource or action.
    class UnsupportedError < StandardError; end

    # The apipie documentation of the server (GET /apidoc/v2.json).
    #
    # It tells which routes and parameters a Foreman version and its plugins
    # offer. The client uses it like apypie, the library of the Ansible
    # collection: to pick the route of an action, to wrap parameters into the
    # nested hash the action expects, and to drop parameters the server does
    # not know, so the same resource works on Foreman 3.19 and 5.0.
    class Apidoc
      def initialize(data)
        @resources = data.dig('docs', 'resources') || {}
      end

      def resource?(name)
        @resources.key?(name)
      end

      def resources
        @resources.keys
      end

      def action?(resource, action)
        resource?(resource) && methods_of(resource).any? { |m| m['name'] == action }
      end

      # @return [Hash] the apidoc of an action
      def action(resource, action)
        raise UnsupportedError, "The server has no API resource '#{resource}', is the right plugin installed?" unless resource?(resource)

        method = methods_of(resource).find { |m| m['name'] == action }
        raise UnsupportedError, "The API resource '#{resource}' has no action '#{action}'" unless method

        method
      end

      # @return [Array<Hash>] routes as {'path' =>, 'method' =>}
      def routes(resource, action)
        action(resource, action)['apis'].map do |api|
          { 'path' => api['api_url'], 'method' => api['http_method'].downcase }
        end
      end

      # The route whose path parameters are all given, preferring the most
      # specific one (as apypie does).
      def find_route(resource, action, params)
        given = params.compact.keys.to_set(&:to_s)
        sorted = routes(resource, action).sort_by { |r| [-path_params(r['path']).size, r['path']] }
        sorted.find { |r| path_params(r['path']).to_set.subset?(given) } || sorted.last
      end

      def self.path_params(path)
        path.split('/').select { |part| part.start_with?(':') }.map { |part| part[1..] }
      end

      def path_params(path)
        self.class.path_params(path)
      end

      # Keeps the params the action accepts, wrapping entity attributes into
      # the action's nested hash, e.g. {'name' => 'x'} becomes
      # {'architecture' => {'name' => 'x'}} for architectures#create.
      def prepare_params(resource, action, input)
        input = input.transform_keys(&:to_s)
        result = prepare(action(resource, action)['params'], input)
        route = find_route(resource, action, input)
        path_params(route['path']).each { |p| result[p] = input[p] if input.key?(p) }
        result
      end

      # @return [Array(Hash, Set)] the prepared payload and the keys of
      #   `payload` the server does not accept
      def validate_payload(resource, action, payload)
        prepared = prepare_params(resource, action, payload)
        [prepared, payload.keys.to_set(&:to_s) - self.class.recursive_keys(prepared)]
      end

      def self.recursive_keys(hash)
        hash.each_with_object(Set.new) do |(key, value), keys|
          keys << key.to_s
          keys.merge(recursive_keys(value)) if value.is_a?(Hash)
        end
      end

      private

      def methods_of(resource)
        @resources.fetch(resource)['methods'] || []
      end

      def prepare(params, input)
        params.each_with_object({}) do |param, result|
          name = param['name']
          if param['expected_type'] == 'hash' && !Array(param['params']).empty?
            nested_input = input[name].is_a?(Hash) ? input[name].transform_keys(&:to_s) : input
            nested = prepare(param['params'], nested_input)
            result[name] = nested unless nested.empty?
          elsif input.key?(name)
            result[name] = input[name]
          end
        end
      end
    end
  end
end
