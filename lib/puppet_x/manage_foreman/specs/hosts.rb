# frozen_string_literal: true

module PuppetX
  module ManageForeman
    # Host groups, hosts and the Puppet ENC of the foreman_puppet plugin.
    module Specs
      # Attributes hosts and host groups share.
      HOST_COMMON = {
        compute_resource: { type: :entity, resource: 'compute_resources', desc: 'Compute resource.' },
        compute_profile: { type: :entity, resource: 'compute_profiles', desc: 'Compute profile.' },
        architecture: { type: :entity, resource: 'architectures', desc: 'Architecture.' },
        operatingsystem: { type: :entity, resource: 'operatingsystems', desc: 'Operating system (title).' },
        medium: { type: :entity, resource: 'media', desc: 'Installation medium.' },
        ptable: { type: :entity, resource: 'ptables', desc: 'Partition table.' },
        pxe_loader: { puppet: "Optional[#{enum(PXE_LOADERS)}]", desc: 'PXE loader.' },
        domain: { type: :entity, resource: 'domains', desc: 'Domain.' },
        subnet: { type: :entity, resource: 'subnets', desc: 'IPv4 subnet.' },
        subnet6: { type: :entity, resource: 'subnets', desc: 'IPv6 subnet.' },
        realm: { type: :entity, resource: 'realms', desc: 'Realm.' },
        root_pass: { secret: true, puppet: 'Optional[Sensitive[String[1]]]', desc: 'Root password of provisioned hosts.' },
        environment: { type: :entity, resource: 'environments', desc: 'Puppet environment (plugin foreman_puppet).' },
        puppetclasses: {
          type: :entity_list, resource: 'puppetclasses',
          desc: 'Puppet classes (plugin foreman_puppet). They must have been imported, see foremanapi_puppetclasses_import.',
        },
        config_groups: { type: :entity_list, resource: 'config_groups', desc: 'Config groups (plugin foreman_puppet).' },
        puppet_proxy: proxy('puppet_proxy_id', 'Smart proxy of the Puppet server.'),
        puppet_ca_proxy: proxy('puppet_ca_proxy_id', 'Smart proxy of the Puppet CA.'),
        openscap_proxy: proxy('openscap_proxy_id', 'Smart proxy for OpenSCAP (plugin foreman_openscap).'),
        ansible_roles: {
          type: :entity_list, resource: 'ansible_roles', ordered: true, custom: true,
          desc: 'Ansible roles in the order they run (plugin foreman_ansible). Roles inherited from the parent are not listed.',
        },
      }.freeze

      define(:foremanapi_hostgroup,
             resource: 'hostgroups',
             show_params: { 'show_hidden_parameters' => true },
             summary: 'Manages a host group.',
             desc: 'The title is the full title of the host group: nested groups are written as `Parent/Child`, ' \
                   'the parent comes from the title. `root_pass` is only set when the group is created or other attributes change.',
             example: <<~EX,
               foremanapi_hostgroup { 'Base/Debian 13':
                 operatingsystem => 'Debian 13',
                 architecture    => 'x86_64',
                 environment     => 'production',
                 puppetclasses   => ['profile::base'],
                 parameters      => [{ name => 'ntp_server', value => 'ntp.example.com' }],
                 organizations   => ['Example Org'],
                 locations       => ['Europe/Berlin'],
               }
             EX
             refs: [
               { type: :foremanapi_hostgroup, from: :parent_title },
               { type: :foremanapi_puppetclasses_import, from: :any, when: :puppetclasses },
             ],
             attributes: {
               description: { desc: 'Description of the host group.' },
               **HOST_COMMON,
               parameters: parameters('group_parameters_attributes'),
               **TAXONOMIES,
             })

      define(:foremanapi_host,
             resource: 'hosts',
             show_params: { 'show_hidden_parameters' => true },
             summary: 'Manages a host.',
             desc: 'The title is the FQDN. `interfaces` and `compute_attributes` are only used when the host is created. ' \
                   '`root_pass` is only set when the host is created or other attributes change.',
             example: <<~EX,
               foremanapi_host { 'web01.example.com':
                 hostgroup    => 'Base/Debian 13',
                 location     => 'Europe/Berlin',
                 organization => 'Example Org',
                 managed      => false,
                 comment      => 'Registered by Puppet',
               }
             EX
             refs: [{ type: :foremanapi_puppetclasses_import, from: :any, when: :puppetclasses }],
             attributes: {
               hostgroup: { type: :entity, resource: 'hostgroups', desc: 'Host group (title).' },
               organization: { type: :entity, resource: 'organizations', desc: 'Organization.' },
               location: { type: :entity, resource: 'locations', desc: 'Location (title).' },
               enabled: { type: :boolean, desc: 'Whether Foreman includes the host in reporting.' },
               managed: { type: :boolean, desc: 'Whether Foreman manages provisioning of the host.' },
               build: { type: :boolean, desc: 'Whether the host is to be (re)built on the next boot.' },
               ip: { desc: 'IPv4 address of the primary interface.' },
               mac: { desc: 'MAC address of the primary interface.' },
               comment: { desc: 'Comment.' },
               model: { type: :entity, resource: 'models', desc: 'Hardware model.' },
               owner: { type: :entity, resource: 'users', field: 'owner_id', custom: true, desc: 'Owner (login), excludes `owner_group`.' },
               owner_group: { type: :entity, resource: 'usergroups', field: 'owner_id', custom: true, desc: 'Owning user group, excludes `owner`.' },
               provision_method: { puppet: 'Optional[Enum[build, image, bootdisk]]', desc: 'Provisioning method.' },
               image: { type: :entity, resource: 'images', custom: true, desc: 'Image of the compute resource (with `provision_method => image`).' },
               compute_attributes: { type: :hash, create_only: true, puppet: 'Optional[Hash]', desc: 'Compute attributes (VM settings), only used when creating.' },
               interfaces: {
                 type: :data, create_only: true, field: 'interfaces_attributes',
                 puppet: 'Optional[Array[Hash]]',
                 desc: 'Network interfaces (`interfaces_attributes` of the API), only used when creating.',
               },
               **HOST_COMMON,
               parameters: parameters('host_parameters_attributes'),
             })

      define(:foremanapi_environment,
             resource: 'environments',
             plugin: 'puppet',
             summary: 'Manages a Puppet environment (plugin foreman_puppet).',
             example: <<~EX,
               foremanapi_environment { 'production':
                 organizations => ['Example Org'],
                 locations     => ['Europe/Berlin'],
               }
             EX
             attributes: TAXONOMIES)

      define(:foremanapi_config_group,
             resource: 'config_groups',
             plugin: 'puppet',
             summary: 'Manages a Puppet config group (plugin foreman_puppet).',
             example: <<~EX,
               foremanapi_config_group { 'web':
                 puppetclasses => ['profile::nginx', 'profile::php'],
               }
             EX
             refs: [{ type: :foremanapi_puppetclasses_import, from: :any, when: :puppetclasses }],
             attributes: {
               puppetclasses: { type: :entity_list, resource: 'puppetclasses', desc: 'Puppet classes of the group.' },
             })

      define(:foremanapi_smart_class_parameter,
             resource: 'smart_class_parameters',
             kind: :singleton,
             plugin: 'puppet',
             identity: %i[puppetclass parameter],
             title: '%{puppetclass}::%{parameter}',
             summary: 'Configures a smart class parameter (plugin foreman_puppet).',
             desc: 'Smart class parameters come with the import of Puppet classes, so the type has no `ensure`. ' \
                   'The title is `class::parameter`.',
             example: <<~EX,
               foremanapi_smart_class_parameter { 'profile::ntp::servers':
                 override        => true,
                 parameter_type  => 'array',
                 default_value   => ['ntp1.example.com'],
                 override_values => [{ match => 'hostgroup=Base/Debian 13', value => ['ntp2.example.com'] }],
               }
             EX
             title_patterns: [
               { pattern: '%r{\A\[(?<connection>[a-z0-9_]+)\] (?<puppetclass>\S+)::(?<parameter>[^:\s]+)\z}', desc: '[connection] class::parameter' },
               { pattern: '%r{\A(?<puppetclass>\S+)::(?<parameter>[^:\s]+)\z}', desc: 'class::parameter' },
             ],
             refs: [{ type: :foremanapi_puppetclasses_import, from: :any }],
             attributes: {
               puppetclass: { namevar: true, puppet: 'String[1]', desc: 'Name of the Puppet class.' },
               parameter: { namevar: true, puppet: 'String[1]', desc: 'Name of the parameter.' },
               override: { type: :boolean, desc: 'Whether Foreman overrides the parameter.' },
               parameter_type: {
                 puppet: 'Optional[Enum[string, boolean, integer, real, array, hash, yaml, json, none]]',
                 desc: 'Type of the values (only with `override => true`).',
               },
               default_value: { type: :data, puppet: 'Optional[Data]', desc: 'Default value.' },
               omit: { type: :boolean, desc: 'Whether Foreman leaves the default to Puppet.' },
               description: { desc: 'Description.' },
               validator_type: { puppet: 'Optional[Enum[list, regexp]]', desc: 'Validation of values.' },
               validator_rule: { desc: 'List or regular expression of the validation.' },
               hidden_value: { type: :boolean, read: 'hidden_value?', desc: 'Whether the value is hidden in the UI.' },
               required: { type: :boolean, desc: 'Whether a value is required.' },
               merge_overrides: { type: :boolean, desc: 'Merge override values (arrays and hashes).' },
               merge_default: { type: :boolean, desc: 'Include the default value in merges.' },
               avoid_duplicates: { type: :boolean, desc: 'Remove duplicates from merged arrays.' },
               override_value_order: { type: :list, ordered: true, desc: 'Order of the matchers, e.g. `fqdn`, `hostgroup`, `os`, `domain`.' },
               override_values: {
                 type: :data, custom: true,
                 puppet: 'Optional[Array[Struct[{ match => String[1], Optional[value] => Data, Optional[omit] => Boolean }]]]',
                 desc: 'Override values. The list is complete: other override values are removed. ' \
                       'Use foremanapi_override_value to manage single values instead.',
               },
             })

      define(:foremanapi_override_value,
             resource: 'override_values',
             plugin: 'puppet',
             identity: %i[puppetclass parameter match],
             title: '%{puppetclass}::%{parameter} %{match}',
             summary: 'Manages one override value of a smart class parameter (plugin foreman_puppet).',
             desc: 'The title is `class::parameter matcher`, e.g. `profile::ntp::servers fqdn=web01.example.com`.',
             example: <<~EX,
               foremanapi_override_value { 'profile::ntp::servers hostgroup=Base/Debian 13':
                 value => ['ntp2.example.com'],
               }
             EX
             title_patterns: [
               { pattern: '%r{\A\[(?<connection>[a-z0-9_]+)\] (?<puppetclass>\S+)::(?<parameter>[^:\s]+)\s+(?<match>\S.*)\z}m', desc: '[connection] class::parameter match' },
               { pattern: '%r{\A(?<puppetclass>\S+)::(?<parameter>[^:\s]+)\s+(?<match>\S.*)\z}m', desc: 'class::parameter match' },
             ],
             refs: [{ type: :foremanapi_smart_class_parameter, from: :smart_class_parameter }, { type: :foremanapi_puppetclasses_import, from: :any }],
             attributes: {
               puppetclass: { namevar: true, puppet: 'String[1]', desc: 'Name of the Puppet class.' },
               parameter: { namevar: true, puppet: 'String[1]', desc: 'Name of the parameter.' },
               match: { namevar: true, puppet: 'String[1]', desc: 'Matcher, e.g. `fqdn=web01.example.com` or `hostgroup=Base`.' },
               value: { type: :data, puppet: 'Optional[Data]', desc: 'The value.' },
               omit: { type: :boolean, desc: 'Whether Foreman leaves the value to Puppet.' },
             })

      define(:foremanapi_puppetclasses_import,
             resource: 'smart_proxies',
             kind: :action,
             plugin: 'puppet',
             summary: 'Imports Puppet classes from the Puppet server of a smart proxy (plugin foreman_puppet).',
             desc: 'The title is the name of the smart proxy. Puppet checks with a dry run whether there is ' \
                   'something to import and imports it then. Other resources that use Puppet classes run after the import.',
             example: <<~EX,
               foremanapi_puppetclasses_import { 'foreman.example.com':
                 environment => 'production',
                 except      => ['obsolete'],
               }
             EX
             attributes: {
               environment: { type: :entity, resource: 'environments', desc: 'Import only this environment.' },
               except: {
                 type: :list, puppet: 'Optional[Array[Enum[new, updated, obsolete]]]',
                 desc: 'Kinds of changes not to import.',
               },
             })

      define(:foremanapi_discovery_rule,
             resource: 'discovery_rules',
             plugin: 'discovery',
             summary: 'Manages a discovery rule (plugin foreman_discovery).',
             desc: 'Foreman does not allow white space in the names of discovery rules.',
             example: <<~EX,
               foremanapi_discovery_rule { 'small-vms':
                 search    => 'facts.virtual = kvm and facts.memorysize_mb < 4096',
                 hostgroup => 'Base/Debian 13',
                 hostname  => 'vm-<%= rand(99999) %>',
                 priority  => 10,
                 enabled   => true,
               }
             EX
             attributes: {
               search: { desc: 'Search query matching discovered hosts. Required when creating.' },
               hostgroup: { type: :entity, resource: 'hostgroups', desc: 'Host group of provisioned hosts. Required when creating.' },
               hostname: { desc: 'Pattern of the host names.' },
               max_count: { type: :integer, read: 'hosts_limit', desc: 'Maximum number of hosts provisioned by the rule (0: unlimited).' },
               priority: { type: :integer, desc: 'Priority, lower values first.' },
               enabled: { type: :boolean, desc: 'Whether the rule is enabled.' },
               **TAXONOMIES,
             })

      define(:foremanapi_host_power,
             resource: 'hosts',
             kind: :singleton,
             summary: 'Manages the power state of a host through its BMC or compute resource.',
             example: <<~EX,
               foremanapi_host_power { 'web01.example.com':
                 state => 'on',
               }
             EX
             attributes: {
               state: { puppet: 'Enum[on, off]', desc: 'The power state.' },
             })

      define(:foremanapi_snapshot,
             resource: 'snapshots',
             plugin: 'snapshot_management',
             identity: %i[host name],
             title: '%{host}/%{name}',
             scope: { 'host_id' => :host },
             summary: 'Manages a snapshot of a virtual host (plugin foreman_snapshot_management).',
             desc: 'The title is `host/snapshot name`.',
             example: <<~EX,
               foremanapi_snapshot { 'web01.example.com/before upgrade':
                 description => 'Taken by Puppet',
                 include_ram => false,
               }
             EX
             title_patterns: [
               { pattern: '%r{\A\[(?<connection>[a-z0-9_]+)\] (?<host>[^/]+)/(?<name>.+)\z}m', desc: '[connection] host/name' },
               { pattern: '%r{\A(?<host>[^/]+)/(?<name>.+)\z}m', desc: 'host/name' },
             ],
             attributes: {
               host: { type: :entity, resource: 'hosts', namevar: true, desc: 'FQDN of the host.' },
               description: { desc: 'Description of the snapshot.' },
               include_ram: { type: :boolean, create_only: true, desc: 'Whether to include the RAM (VMware).' },
               quiesce: { type: :boolean, create_only: true, desc: 'Whether to quiesce the file systems (VMware).' },
             })
    end
  end
end
