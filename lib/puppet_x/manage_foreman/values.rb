# frozen_string_literal: true

require 'date'
require 'json'
require 'yaml'

module PuppetX
  module ManageForeman
    # Value conversions shared by the providers.
    module Values
      PARAMETER_TYPES = %w[string boolean integer real array hash yaml json].freeze

      module_function

      # Converts symbol keys to strings, recursively.
      def stringify(value)
        case value
        when Hash then value.each_with_object({}) { |(k, v), h| h[k.to_s] = stringify(v) }
        when Array then value.map { |v| stringify(v) }
        when Symbol then value.to_s
        else value
        end
      end

      # Unwraps Puppet Sensitive values.
      def unwrap(value)
        value.respond_to?(:unwrap) ? value.unwrap : value
      end

      # Sorts hash keys recursively, so JSON output is stable.
      def sort_keys(value)
        case value
        when Hash then value.to_h { |k, v| [k.to_s, sort_keys(v)] }.sort.to_h
        when Array then value.map { |v| sort_keys(v) }
        else value
        end
      end

      # The string form Foreman stores for a parameter value of a type
      # (the helper parameter_value_to_str of the Ansible collection, but
      # booleans become strings too, so both sides compare equal).
      def parameter_value_to_s(value, parameter_type)
        value = unwrap(value)
        case parameter_type.to_s
        when 'array', 'hash', 'yaml', 'json'
          return value if value.is_a?(String) && !json_text?(value)

          JSON.generate(sort_keys(value.is_a?(String) ? JSON.parse(value) : value))
        when 'boolean'
          value.to_s.downcase
        else
          value.nil? ? '' : value.to_s
        end
      end

      def json_text?(value)
        stripped = value.strip
        return false unless stripped.start_with?('{', '[')

        JSON.parse(stripped)
        true
      rescue JSON::ParserError
        false
      end

      # Normalizes a list of parameters as given in a manifest or read from
      # Foreman: sorted by name, values as strings, default type string.
      def parameters(list)
        normalized = Array(list).map do |param|
          param = stringify(param)
          type = (param['parameter_type'] || 'string').to_s
          result = {
            'name' => param['name'].to_s,
            'value' => parameter_value_to_s(param['value'], type),
            'parameter_type' => type,
          }
          # Foreman reports the flag as hidden_value? and the masked value as hidden_value
          hidden = param.key?('hidden_value?') ? param['hidden_value?'] : param['hidden_value']
          hidden = nil unless [true, false, nil].include?(hidden)
          result['hidden_value'] = hidden ? true : false unless hidden.nil?
          result
        end
        normalized.sort_by { |param| param['name'] }
      end

      # Compares desired parameters with current ones, only looking at the
      # keys given for each desired parameter.
      def parameters_insync?(should, is)
        should = parameters(should)
        is = parameters(is)
        return false unless should.map { |p| p['name'] } == is.map { |p| p['name'] }

        should.zip(is).all? do |desired, current|
          desired.all? { |key, value| (key == 'hidden_value' && value == false) ? current[key] != true : current[key] == value }
        end
      end

      # Unordered list of strings without duplicates.
      def string_set(value)
        Array(value).map(&:to_s).uniq.sort
      end

      # Templates and layouts: same line endings, no trailing whitespace at
      # the end, as Foreman strips it.
      def text(value)
        return nil if value.nil?

        unwrap(value).to_s.gsub("\r\n", "\n").rstrip
      end

      def boolean(value)
        case value
        when true, 'true', :true, 1, '1', 'yes' then true
        when false, 'false', :false, 0, '0', 'no', nil then false
        else raise ArgumentError, "not a boolean: #{value.inspect}"
        end
      end

      # Parses the metadata header of a Foreman template, e.g.
      #   <%#
      #   kind: provision
      #   name: Kickstart default
      #   oses:
      #   - RedHat
      #   %>
      # @return [Hash] the metadata, {} if there is none
      def template_metadata(template)
        match = %r{<%#(.*?)-?%>}m.match(template.to_s)
        return {} unless match

        data = YAML.safe_load(match[1], permitted_classes: [Date, Time])
        data.is_a?(Hash) ? data : {}
      rescue Psych::Exception
        {}
      end

      # Singular of an API resource name (enough for the names Foreman uses).
      def singular(word)
        word = word.to_s
        return 'medium' if word == 'media'
        return word.sub(%r{ies\z}, 'y') if word.end_with?('ies')
        return word.sub(%r{(ss|x|ch|sh)es\z}, '\1') if word.match?(%r{(ss|x|ch|sh)es\z})

        word.sub(%r{s\z}, '')
      end
    end
  end
end
