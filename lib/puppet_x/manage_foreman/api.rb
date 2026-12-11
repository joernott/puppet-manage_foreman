# frozen_string_literal: true

require 'digest'
require 'fileutils'
require 'json'
require 'tmpdir'
require_relative 'apidoc'
require_relative 'client'

module PuppetX
  module ManageForeman
    # The Foreman API of one connection: CRUD and actions of API resources,
    # routed through the server's apidoc, plus task handling.
    class Api
      PER_PAGE = 1000
      TASK_POLL = 4
      # API resources that tell whether a plugin is installed
      PLUGIN_RESOURCES = {
        'ansible' => 'ansible_roles',
        'discovery' => 'discovery_rules',
        'katello' => 'subscriptions',
        'openscap' => 'scap_contents',
        'puppet' => 'puppetclasses',
        'remote_execution' => 'remote_execution_features',
        'snapshot_management' => 'snapshots',
        'tasks' => 'foreman_tasks',
        'templates' => 'templates',
        'webhooks' => 'webhooks',
      }.freeze

      attr_reader :client, :warnings

      def initialize(client, task_timeout: nil)
        @client = client
        @task_timeout = Integer(task_timeout || client.settings.fetch('task_timeout', 600))
        @warnings = []
      end

      # @return [Hash] GET /api/status, e.g. {"version" => "3.19.1", ...}
      def status
        @status ||= client.get('/api/status')
      end

      # @return [Gem::Version] the Foreman version
      def version
        @version ||= Gem::Version.new(status['version'].to_s[%r{\A\d+(\.\d+)*}] || '0')
      end

      def apidoc
        @apidoc ||= Apidoc.new(load_apidoc)
      end

      def resource?(name)
        apidoc.resource?(name)
      end

      def plugin?(name)
        resource?(PLUGIN_RESOURCES.fetch(name) { raise ArgumentError, "unknown plugin #{name}" })
      end

      def require_plugin(name, what)
        return if plugin?(name)

        raise UnsupportedError, "#{what} needs the Foreman plugin #{name}, which is not installed on #{client.url}"
      end

      # Calls an action of an API resource. Waits for foreman-tasks.
      def call(resource, action, params = {})
        params = params.transform_keys(&:to_s)
        prepared = apidoc.prepare_params(resource, action, params)
        route = apidoc.find_route(resource, action, prepared)
        path = route['path'].dup
        Apidoc.path_params(route['path']).each do |p|
          path.sub!(":#{p}", escape(prepared.delete(p)))
        end
        result = client.request(route['method'].to_sym, path, prepared)
        task?(result) ? wait_for_task(result) : result
      end

      # @return [Array<Hash>] all results of resource#index
      def list(resource, search: nil, params: {})
        query = params.transform_keys(&:to_s).merge('per_page' => PER_PAGE)
        query['search'] = search if search
        results = []
        page = 1
        loop do
          response = call(resource, 'index', query.merge('page' => page))
          return [] if response.nil?

          batch = response['results']
          # the puppetclasses index groups classes by module
          return batch if batch.is_a?(Hash)

          results.concat(Array(batch))
          total = response['subtotal'] || response['total'] || results.size
          break if batch.nil? || batch.empty? || results.size >= total.to_i

          page += 1
        end
        results
      end

      def show(resource, id, params = {})
        call(resource, 'show', params.merge('id' => id))
      end

      # Creates an entity. Parameters the server does not know are dropped
      # with a warning.
      def create(resource, payload, params = {})
        call(resource, 'create', supported(resource, 'create', payload).merge(params))
      end

      def update(resource, id, payload, params = {})
        call(resource, 'update', supported(resource, 'update', payload).merge(params).merge('id' => id))
      end

      def delete(resource, id, params = {})
        result = call(resource, 'destroy', params.merge('id' => id))
        # https://projects.theforeman.org/issues/26937
        message = result.is_a?(Hash) && result.dig('error', 'message')
        raise ApiError.new('DELETE', resource, 200, JSON.generate(result)) if message

        result
      end

      # @return [Hash] the payload without the keys the action does not accept
      def supported(resource, action, payload)
        payload = payload.transform_keys(&:to_s)
        _prepared, unsupported = apidoc.validate_payload(resource, action, payload)
        @warnings << "The server does not support #{unsupported.to_a.sort.join(', ')} when performing #{action} on #{resource}; ignored" unless unsupported.empty?
        payload.reject { |k, _v| unsupported.include?(k) }
      end

      def supports?(resource, action, key)
        _prepared, unsupported = apidoc.validate_payload(resource, action, key.to_s => 1)
        unsupported.empty?
      end

      def wait_for_task(task)
        deadline = Time.now + @task_timeout
        until %w[paused stopped].include?(task['state'])
          raise ApiError.new('GET', "foreman_tasks/#{task['id']}", 408, "Timeout waiting for task #{task['id']}") if Time.now > deadline

          sleep(TASK_POLL)
          task = call('foreman_tasks', 'show', 'id' => task['id'])
        end
        return task if task['result'] == 'success'

        raise ApiError.new('GET', "foreman_tasks/#{task['id']}", 500,
                           "Task #{task['action']} (#{task['id']}) did not succeed: #{task.dig('humanized', 'errors')}")
      end

      private

      def task?(result)
        result.is_a?(Hash) && result.key?('action') && result.key?('state') && result.key?('started_at')
      end

      def escape(value)
        value.to_s.b.gsub(%r{[^a-zA-Z0-9_.\-~]}) { |c| format('%%%02X', c.ord) }
      end

      # Loads the apidoc, from the cache when its checksum matches the
      # Apipie-Checksum header of the server.
      def load_apidoc
        status
        checksum = client.apipie_checksum
        file = cache_file(checksum) if checksum
        if file && File.exist?(file)
          begin
            return JSON.parse(File.read(file))
          rescue JSON::ParserError
            File.delete(file)
          end
        end
        data = client.get('/apidoc/v2.json')
        write_cache(file, data) if file
        data
      end

      def cache_dir
        ENV['MANAGE_FOREMAN_CACHE_DIR'] || begin
          vardir = Puppet[:vardir] if defined?(Puppet) && Puppet.respond_to?(:[])
          vardir ? File.join(vardir, 'manage_foreman') : File.join(Dir.tmpdir, 'manage_foreman')
        rescue StandardError
          File.join(Dir.tmpdir, 'manage_foreman')
        end
      end

      def cache_file(checksum)
        File.join(cache_dir, "apidoc-#{Digest::SHA256.hexdigest(client.url)[0, 16]}-#{checksum.gsub(%r{[^a-zA-Z0-9]}, '')}.json")
      end

      def write_cache(file, data)
        FileUtils.mkdir_p(File.dirname(file), mode: 0o700)
        prefix = File.basename(file).split('-')[0, 2].join('-')
        Dir.glob(File.join(File.dirname(file), "#{prefix}-*.json")).each { |old| File.delete(old) }
        File.write(file, JSON.generate(data))
      rescue SystemCallError
        nil # the cache is an optimization only
      end
    end
  end
end
