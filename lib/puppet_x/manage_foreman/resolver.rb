# frozen_string_literal: true

require_relative 'values'

module PuppetX
  module ManageForeman
    # Raised when a referenced Foreman object does not exist.
    class NotFoundError < StandardError; end

    # Translates the names used in manifests into Foreman ids and back.
    #
    # Results are cached for the run. Creating or deleting an object of an
    # API resource drops the cache of that resource.
    class Resolver
      # The field that identifies objects of a resource, if not 'name'
      ENTITY_KEYS = {
        'hostgroups' => 'title',
        'locations' => 'title',
        'operatingsystems' => 'title',
        'scap_contents' => 'title',
        'users' => 'login',
      }.freeze

      attr_reader :api

      def self.search_by(resource)
        ENTITY_KEYS.fetch(resource, 'name')
      end

      def initialize(api)
        @api = api
        @found = {}
        @labels = {}
      end

      # @return [Hash, nil] the object (id and name only), nil if not found
      def find(resource, value, search_by: nil, params: {}, operator: '=')
        search_by ||= self.class.search_by(resource)
        key = [resource, search_by, value.to_s, params.to_a.sort_by(&:first)]
        return @found[key] if @found.key?(key)

        result = case resource
                 when 'operatingsystems' then find_operatingsystem(value, params)
                 when 'puppetclasses' then find_puppetclass(value, params)
                 else find_by(resource, search_by, value, params, operator)
                 end
        remember(resource, result, search_by, value) if result
        @found[key] = result
      end

      # @return [Hash] the object, raises NotFoundError if it does not exist
      def find!(resource, value, **options)
        find(resource, value, **options) || raise(NotFoundError, "#{Values.singular(resource).tr('_', ' ')} '#{value}' not found on #{api.client.url}")
      end

      # @return [Integer, nil] the id of an object
      def id(resource, value, **options)
        find!(resource, value, **options)['id']
      end

      # @return [String, nil] the name (or title, login, ...) of an object
      def label(resource, id, search_by: nil, params: {})
        return nil if id.nil?

        search_by ||= self.class.search_by(resource)
        key = [resource, id.to_s, search_by]
        return @labels[key] if @labels.key?(key)

        entity = if api.apidoc.action?(resource, 'show')
                   api.show(resource, id, params)
                 else
                   # e.g. template_kinds and auth_sources only have an index
                   api.list(resource, params: params).find { |e| e['id'].to_s == id.to_s }
                 end
        @labels[key] = entity && entity[search_by]
      end

      # Caches the label of an object embedded in another API response.
      def remember(resource, entity, search_by = nil, label = nil)
        return unless entity.is_a?(Hash) && entity['id']

        search_by ||= self.class.search_by(resource)
        label ||= entity[search_by]
        @labels[[resource, entity['id'].to_s, search_by]] = label.to_s if label
      end

      # Forgets lookups of a resource after creating or deleting an object.
      def invalidate(resource)
        @found.delete_if { |key, _| key.first == resource }
        @labels.delete_if { |key, _| key.first == resource }
      end

      def self.quote(value)
        %("#{value.to_s.gsub('\\') { '\\\\' }.gsub('"') { '\\"' }}")
      end

      private

      def find_by(resource, field, value, params, operator = '=')
        results = api.list(resource, search: "#{field} #{operator} #{self.class.quote(value)}", params: params.merge('thin' => false))
        pick(results, field, value, resource)
      end

      def pick(results, field, value, resource)
        results = Array(results)
        return nil if results.empty?
        # Some indexes ignore the search; trust a single result only if it
        # does not say otherwise.
        return results.first if results.size == 1 && (!results.first.key?(field) || results.first[field].to_s.casecmp?(value.to_s))

        # The search is case-insensitive, prefer the exact match.
        exact = results.select { |r| r[field].to_s == value.to_s }
        return exact.first if exact.size == 1

        matching = results.select { |r| r[field].to_s.casecmp?(value.to_s) }
        return nil if matching.empty?
        return matching.first if matching.size == 1

        raise NotFoundError, "found #{matching.size} #{resource} matching #{field} = '#{value}' on #{api.client.url}"
      end

      # Operating systems are found by title ("Debian 12" or the description).
      def find_operatingsystem(value, params)
        %w[title description].each do |field|
          results = api.list('operatingsystems', search: "#{field} = #{self.class.quote(value)}", params: params)
          result = pick(results, field, value, 'operatingsystems')
          return result if result
        end
        nil
      end

      # The puppetclasses index groups classes by module:
      # {"results": {"ntp": [{"id": 1, "name": "ntp"}, ...]}}
      def find_puppetclass(value, params)
        results = api.list('puppetclasses', search: "name = #{self.class.quote(value)}", params: params)
        classes = results.is_a?(Hash) ? results.values.flatten : Array(results)
        classes.find { |c| c['name'] == value.to_s }
      end
    end
  end
end
