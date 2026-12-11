# frozen_string_literal: true

require 'json'
require 'net/http'
require 'openssl'
require 'uri'
require_relative 'config'

module PuppetX
  module ManageForeman
    # Raised when Foreman answers with an HTTP error.
    class ApiError < StandardError
      attr_reader :status, :body

      def initialize(method, path, status, body)
        @status = status
        @body = body
        super("#{method} #{path} failed with HTTP #{status}: #{self.class.reason(body)}")
      end

      # Extracts the readable part of a Foreman error body, e.g.
      # {"error":{"id":null,"errors":{"name":["has already been taken"]},"full_messages":["Name has already been taken"]}}
      def self.reason(body)
        data = JSON.parse(body.to_s)
        return body.to_s.strip unless data.is_a?(Hash)

        error = data['error'] || data
        return error.to_s unless error.is_a?(Hash)

        messages = Array(error['full_messages'])
        messages = [error['message']] if messages.empty? && error['message']
        messages = error['errors'].map { |field, errs| "#{field} #{Array(errs).join(', ')}" } if messages.empty? && error['errors'].is_a?(Hash)
        messages = [data['displayMessage'] || data.to_json] if messages.empty?
        messages.join('; ')
      rescue JSON::ParserError
        body.to_s.strip[0, 500]
      end
    end

    # Raised when Foreman cannot be reached.
    class ConnectionError < StandardError; end

    # Minimal JSON client for the Foreman REST API (API v2), based on Net::HTTP
    # only, so it runs inside the Puppet agent without extra gems.
    class Client
      RETRY_STATUS = [502, 503, 504].freeze
      RETRY_ERRORS = [
        Errno::ECONNREFUSED, Errno::ECONNRESET, Errno::EHOSTUNREACH, Errno::ETIMEDOUT,
        Net::OpenTimeout, Net::ReadTimeout, EOFError, OpenSSL::SSL::SSLError,
      ].freeze
      METHODS = {
        get: Net::HTTP::Get, put: Net::HTTP::Put, post: Net::HTTP::Post,
        patch: Net::HTTP::Patch, delete: Net::HTTP::Delete,
      }.freeze

      attr_reader :url, :settings, :apipie_checksum, :username, :password

      # @return [Client] a client for a connection from the connection file
      def self.for(name = 'default', overrides = {})
        new(Config.connection(name).merge(overrides.transform_keys(&:to_s)))
      end

      # @param settings [Hash] connection settings, see Manage_foreman::Connection
      def initialize(settings)
        @settings = settings.transform_keys(&:to_s)
        @url = @settings.fetch('url').chomp('/')
        @uri = URI.parse(@url)
        @username = @settings['username']
        @password = @settings['password']
        @ca_file = @settings['ca_file']
        @client_cert = @settings['client_cert']
        @client_key = @settings['client_key']
        @verify_tls = @settings.fetch('verify_tls', true)
        @timeout = Integer(@settings.fetch('timeout', 60))
        @retries = Integer(@settings.fetch('retries', 3))
        @retry_delay = Float(@settings.fetch('retry_delay', 2))
        @apipie_checksum = nil
      end

      # Sends a request, retrying on connection errors and 502/503/504.
      #
      # GET and HEAD send params in the query string (arrays as key[]),
      # all other methods as a JSON body.
      # @return [Object, nil] the parsed JSON response, nil for 204
      def request(method, path, params = {})
        attempt = 0
        begin
          response = perform(method, path, params)
          status = response.code.to_i
          checksum = response['Apipie-Checksum']
          @apipie_checksum = checksum if checksum
          raise ApiError.new(method.to_s.upcase, path, status, response.body) unless (200..299).cover?(status)

          parse(response.body)
        rescue ApiError, *RETRY_ERRORS => e
          retryable = !e.is_a?(ApiError) || RETRY_STATUS.include?(e.status)
          attempt += 1
          if retryable && attempt <= @retries
            sleep(@retry_delay * (2**(attempt - 1)))
            retry
          end
          raise if e.is_a?(ApiError)

          raise ConnectionError, "#{method.to_s.upcase} #{path} on #{@uri.host}:#{@uri.port} failed: #{e.class}: #{e.message}"
        end
      end

      def get(path, params = {})
        request(:get, path, params)
      end

      # Builds a query string the way Rails parses it.
      def self.query_string(params)
        pairs = []
        params.each do |key, value|
          next if value.nil?

          if value.is_a?(Array)
            value.each { |v| pairs << ["#{key}[]", query_value(v)] }
          else
            pairs << [key.to_s, query_value(value)]
          end
        end
        URI.encode_www_form(pairs)
      end

      def self.query_value(value)
        [true, false].include?(value) ? value.to_s : value
      end

      private

      def perform(method, path, params)
        get_like = %i[get head].include?(method)
        full = path.start_with?('/') ? path : "/#{path}"
        full = "#{@uri.path.chomp('/')}#{full}" unless @uri.path.to_s.empty? || full.start_with?(@uri.path)
        query = get_like ? self.class.query_string(params) : ''
        request = METHODS.fetch(method).new(query.empty? ? full : "#{full}?#{query}")
        request['Accept'] = 'application/json;version=2'
        request.basic_auth(@username, @password) if @username
        unless get_like
          request['Content-Type'] = 'application/json'
          request.body = JSON.generate(params || {})
        end
        http.start { |connection| connection.request(request) }
      end

      def http
        http = Net::HTTP.new(@uri.host, @uri.port)
        http.open_timeout = @timeout
        http.read_timeout = @timeout
        return http unless @uri.scheme == 'https'

        http.use_ssl = true
        http.verify_mode = @verify_tls ? OpenSSL::SSL::VERIFY_PEER : OpenSSL::SSL::VERIFY_NONE
        http.ca_file = @ca_file if @ca_file && @verify_tls
        if @client_cert
          http.cert = OpenSSL::X509::Certificate.new(File.read(@client_cert))
          http.key = OpenSSL::PKey.read(File.read(@client_key))
        end
        http
      end

      def parse(body)
        return nil if body.nil? || body.strip.empty?

        JSON.parse(body)
      rescue JSON::ParserError
        body
      end
    end
  end
end
