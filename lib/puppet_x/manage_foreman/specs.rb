# frozen_string_literal: true

module PuppetX
  module ManageForeman
    # Describes every foremanapi_* type: the API resource, how objects are
    # identified, and how each attribute maps to the API. It is the single
    # source for the providers, the dependencies between resources
    # (Dependencies) and the generated type files (scripts/generate_types.rb).
    #
    # Type keys:
    #   resource    API resource, e.g. 'hostgroups'
    #   identity    namevars besides connection (default [:name])
    #   title       title format, e.g. '%{operatingsystem}/%{template_kind}'
    #   search_by   field that identifies objects (default Resolver::ENTITY_KEYS)
    #   scope       {api_param => attribute} for nested API resources
    #   show_params extra params of the show action
    #   plugin      Foreman plugin the API resource belongs to
    #   refs        extra dependencies, see Dependencies
    #   subscribes  types whose resources (same connection) notify the
    #               resources of a refresh-only type
    #   precedence  order between types that reference each other
    #   kind        :entity (default), :singleton, :action or :refresh
    #   summary, desc, example, title_patterns: documentation of the type
    #
    # Attribute keys:
    #   type        :string (default), :integer, :boolean, :text, :list,
    #               :hash, :data, :entity, :entity_list, :parameters,
    #               :nested_parameters
    #   field       API field (default name, <name>_id, <singular>_ids)
    #   read        field the show response uses, if it differs
    #   embedded    key of embedded objects in the show response
    #   resource    API resource of referenced objects (entity types)
    #   search_by   field identifying referenced objects
    #   association many-to-many association that both sides may declare
    #   ordered     order of a list matters
    #   secret      write-only value (Sensitive), sent on create and with
    #               other changes
    #   create_only sent on create only
    #   read_only   only read
    #   custom      read and written by hooks of the provider
    #   namevar     the attribute is a namevar (in identity)
    #   puppet      Puppet data type (default derived from type)
    #   desc        documentation
    module Specs
      @specs = {}

      class << self
        def define(name, spec)
          @specs[name.to_sym] = spec
        end

        def fetch(name)
          @specs.fetch(name.to_sym) { raise ArgumentError, "no spec for #{name}" }
        end

        def all
          @specs
        end

        def key?(name)
          @specs.key?(name.to_sym)
        end
      end

      ORGANIZATIONS = {
        type: :entity_list, resource: 'organizations',
        desc: 'Organizations the object belongs to.',
      }.freeze
      LOCATIONS = {
        type: :entity_list, resource: 'locations',
        desc: 'Locations the object belongs to (titles, e.g. `Europe/Berlin`).',
      }.freeze
      TAXONOMIES = { organizations: ORGANIZATIONS, locations: LOCATIONS }.freeze
      OPERATINGSYSTEMS = {
        type: :entity_list, resource: 'operatingsystems', association: true,
        desc: 'Operating systems (titles) the object is associated with. Foreman stores the association once, ' \
              'so declare it either here or on the operating system, or identically on both sides.',
      }.freeze
      OS_FAMILIES = %w[AIX Altlinux Archlinux Coreos Debian Fcos Freebsd Gentoo Junos NXOS Rancheros Redhat Rhcos Solaris Suse VRP Windows Xenserver].freeze
      TEMPLATE_KINDS = %w[Bootdisk cloud-init finish host_init_config iPXE job_template kexec POAP provision PXEGrub PXEGrub2 PXELinux registration script user_data ZTP].freeze
      PXE_LOADERS = [
        'PXELinux BIOS', 'PXELinux UEFI', 'Grub2 BIOS', 'Grub2 ELF', 'Grub2 UEFI', 'Grub2 UEFI SecureBoot',
        'Grub2 UEFI HTTP', 'Grub2 UEFI HTTPS', 'Grub2 UEFI HTTPS SecureBoot', 'iPXE Embedded', 'iPXE UEFI HTTP',
        'iPXE Chain BIOS', 'iPXE Chain UEFI', 'None',
      ].freeze
      PARAMETER_STRUCT = <<~TYPE.strip
        Array[Struct[{
          name                     => String[1],
          value                    => Data,
          Optional[parameter_type] => Enum[string, boolean, integer, real, array, hash, yaml, json],
          Optional[hidden_value]   => Boolean,
        }]]
      TYPE

      # @return [String] a Puppet Enum of the values
      def self.enum(values)
        "Enum[#{values.map { |v| v.match?(%r{\A[a-z][a-z0-9_]*\z}) ? v : "'#{v}'" }.join(', ')}]"
      end

      # Parameters of hosts, hostgroups, domains, subnets and operating systems,
      # sent with the object as <field>.
      def self.parameters(field)
        {
          type: :parameters, field: field, puppet: "Optional[#{PARAMETER_STRUCT}]",
          desc: 'Parameters as a list of `name`, `value` and optionally `parameter_type` (default `string`) and ' \
                '`hidden_value`. Arrays and hashes are sent as JSON. The list is complete: other parameters are removed.',
        }
      end

      # Parameters of organizations and locations, managed through their own API.
      def self.nested_parameters(scope_param)
        {
          type: :nested_parameters, scope_param: scope_param, puppet: "Optional[#{PARAMETER_STRUCT}]",
          desc: 'Parameters as a list of `name`, `value` and optionally `parameter_type` (default `string`) and ' \
                '`hidden_value`. The list is complete: other parameters are removed.',
        }
      end

      def self.proxy(field, desc)
        { type: :entity, resource: 'smart_proxies', field: field, desc: desc }
      end
    end
  end
end

Dir[File.join(__dir__, 'specs', '*.rb')].sort.each { |file| require file }
