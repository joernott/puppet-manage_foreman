# frozen_string_literal: true

module PuppetX
  module ManageForeman
    # Compute resources, bookmarks, webhooks, job templates, OpenSCAP and the
    # refresh-only types.
    module Specs
      COMPUTE_PROVIDERS = %w[Libvirt Ovirt Proxmox Vmware EC2 AzureRm GCE Openstack].freeze

      define(:foremanapi_compute_resource,
             resource: 'compute_resources',
             summary: 'Manages a compute resource (virtualization or cloud provider).',
             desc: 'Which connection attributes apply depends on the provider. `password` is only set when the ' \
                   'compute resource is created or other attributes change.',
             example: <<~EX,
               foremanapi_compute_resource { 'libvirt01':
                 compute_provider => 'Libvirt',
                 url              => 'qemu+ssh://root@libvirt01.example.com/system',
                 display_type     => 'VNC',
                 organizations    => ['Example Org'],
                 locations        => ['Europe/Berlin'],
               }
             EX
             attributes: {
               compute_provider: { field: 'provider', puppet: "Optional[#{enum(COMPUTE_PROVIDERS)}]", create_only: true, desc: 'Provider, required when creating.' },
               description: { desc: 'Description.' },
               url: { desc: 'URL of the provider (Libvirt, oVirt, Proxmox, VMware, OpenStack).' },
               user: { desc: 'User (oVirt, Proxmox, VMware, OpenStack), access key (EC2) or client id (AzureRm).' },
               password: { secret: true, puppet: 'Optional[Sensitive[String[1]]]', desc: 'Password or secret key.' },
               datacenter: { desc: 'Datacenter (oVirt, VMware).' },
               display_type: { puppet: 'Optional[Enum[VNC, SPICE, vnc, spice]]', desc: 'Console type (Libvirt, oVirt).' },
               set_console_password: { type: :boolean, desc: 'Whether to set a random console password (Libvirt, VMware).' },
               caching_enabled: { type: :boolean, desc: 'Whether to cache provider data (VMware).' },
               ssl_verify_peer: { type: :boolean, desc: 'Whether to verify the TLS certificate (Proxmox).' },
               use_v4: { type: :boolean, desc: 'Whether to use the oVirt API v4.' },
               ovirt_quota: { desc: 'oVirt quota.' },
               keyboard_layout: { desc: 'Keyboard layout of the console (oVirt).' },
               public_key: { desc: 'Public key of the oVirt engine CA.' },
               region: { desc: 'Region (EC2, AzureRm).' },
               tenant: { desc: 'Tenant (OpenStack, AzureRm).' },
               domain: { desc: 'Domain (OpenStack).' },
               project_domain_name: { desc: 'Project domain name (OpenStack).' },
               project_domain_id: { desc: 'Project domain id (OpenStack).' },
               app_ident: { desc: 'Application id (AzureRm).' },
               sub_id: { desc: 'Subscription id (AzureRm).' },
               cloud: { desc: 'Cloud (AzureRm).' },
               project: { desc: 'Project (GCE).' },
               email: { desc: 'Service account e-mail (GCE).' },
               key_path: { desc: 'Path of the JSON key on the Foreman server (GCE).' },
               zone: { desc: 'Zone (GCE).' },
               **TAXONOMIES,
             })

      define(:foremanapi_compute_profile,
             resource: 'compute_profiles',
             summary: 'Manages a compute profile.',
             desc: 'Manage the VM attributes per compute resource with foremanapi_compute_attribute.',
             example: <<~EX,
               foremanapi_compute_profile { '2-Medium': }
             EX
             attributes: {})

      define(:foremanapi_compute_attribute,
             resource: 'compute_attributes',
             identity: %i[compute_profile compute_resource],
             title: '%{compute_profile}/%{compute_resource}',
             summary: 'Manages the VM attributes of a compute profile on a compute resource.',
             desc: 'The title is `compute profile/compute resource`. Only the keys given in `vm_attrs` are compared.',
             example: <<~EX,
               foremanapi_compute_attribute { '2-Medium/libvirt01':
                 vm_attrs => { 'cpus' => '2', 'memory' => '4294967296' },
               }
             EX
             title_patterns: [
               { pattern: '%r{\A\[(?<connection>[a-z0-9_]+)\] (?<compute_profile>[^/]+)/(?<compute_resource>.+)\z}m', desc: '[connection] compute_profile/compute_resource' },
               { pattern: '%r{\A(?<compute_profile>[^/]+)/(?<compute_resource>.+)\z}m', desc: 'compute_profile/compute_resource' },
             ],
             attributes: {
               compute_profile: { type: :entity, resource: 'compute_profiles', namevar: true, desc: 'The compute profile.' },
               compute_resource: { type: :entity, resource: 'compute_resources', namevar: true, desc: 'The compute resource.' },
               vm_attrs: { type: :hash, puppet: 'Optional[Hash]', desc: 'VM attributes, as the compute resource expects them.' },
             })

      define(:foremanapi_image,
             resource: 'images',
             identity: %i[compute_resource name],
             title: '%{compute_resource}/%{name}',
             scope: { 'compute_resource_id' => :compute_resource },
             summary: 'Manages an image of a compute resource.',
             desc: 'The title is `compute resource/image name`. `password` is only set when the image is created or other attributes change.',
             example: <<~EX,
               foremanapi_image { 'libvirt01/debian-13':
                 uuid            => '/var/lib/libvirt/images/debian-13.qcow2',
                 username        => 'root',
                 architecture    => 'x86_64',
                 operatingsystem => 'Debian 13',
               }
             EX
             title_patterns: [
               { pattern: '%r{\A\[(?<connection>[a-z0-9_]+)\] (?<compute_resource>[^/]+)/(?<name>.+)\z}m', desc: '[connection] compute_resource/name' },
               { pattern: '%r{\A(?<compute_resource>[^/]+)/(?<name>.+)\z}m', desc: 'compute_resource/name' },
             ],
             attributes: {
               compute_resource: { type: :entity, resource: 'compute_resources', namevar: true, desc: 'The compute resource.' },
               uuid: { desc: 'Image id or path on the compute resource. Required when creating.' },
               username: { desc: 'User to log in with. Required when creating.' },
               password: { secret: true, puppet: 'Optional[Sensitive[String[1]]]', desc: 'Password of the user.' },
               architecture: { type: :entity, resource: 'architectures', desc: 'Architecture. Required when creating.' },
               operatingsystem: { type: :entity, resource: 'operatingsystems', desc: 'Operating system (title). Required when creating.' },
               user_data: { type: :boolean, desc: 'Whether the image supports user data (cloud-init).' },
             })

      define(:foremanapi_model,
             resource: 'models',
             summary: 'Manages a hardware model.',
             example: <<~EX,
               foremanapi_model { 'PowerEdge R660':
                 vendor_class => 'Dell Inc.',
               }
             EX
             attributes: {
               info: { desc: 'Description.' },
               vendor_class: { desc: 'Vendor class.' },
               hardware_model: { desc: 'Hardware model name.' },
             })

      define(:foremanapi_bookmark,
             resource: 'bookmarks',
             identity: %i[controller name],
             title: '%{controller}/%{name}',
             summary: 'Manages a bookmark (saved search).',
             desc: 'The title is `controller/name`, e.g. `hosts/Debian hosts`.',
             example: <<~EX,
               foremanapi_bookmark { 'hosts/Debian hosts':
                 query  => 'os = Debian',
                 public => true,
               }
             EX
             title_patterns: [
               { pattern: '%r{\A\[(?<connection>[a-z0-9_]+)\] (?<controller>[a-z_]+)/(?<name>.+)\z}m', desc: '[connection] controller/name' },
               { pattern: '%r{\A(?<controller>[a-z_]+)/(?<name>.+)\z}m', desc: 'controller/name' },
             ],
             attributes: {
               controller: { namevar: true, puppet: 'Pattern[/\A[a-z_]+\z/]', desc: 'The page the bookmark belongs to, e.g. `hosts`.' },
               query: { desc: 'The search query. Required when creating.' },
               public: { type: :boolean, desc: 'Whether all users see the bookmark.' },
             })

      define(:foremanapi_webhook,
             resource: 'webhooks',
             plugin: 'webhooks',
             summary: 'Manages a webhook (plugin foreman_webhooks).',
             desc: '`password` is only set when the webhook is created or other attributes change.',
             example: <<~EX,
               foremanapi_webhook { 'host created':
                 target_url       => 'https://hooks.example.com/foreman',
                 http_method      => 'POST',
                 event            => 'host_created.event.foreman',
                 webhook_template => 'Webhook Template - Payload Default',
                 enabled          => true,
               }
             EX
             attributes: {
               target_url: { desc: 'URL to call. Required when creating.' },
               http_method: { puppet: 'Optional[Enum[POST, GET, PUT, DELETE, PATCH]]', desc: 'HTTP method.' },
               http_content_type: { desc: 'Content type of the payload.' },
               http_headers: { desc: 'Additional headers as JSON.' },
               event: { desc: 'Event that triggers the webhook, e.g. `host_created.event.foreman`. Required when creating.' },
               webhook_template: { type: :entity, resource: 'webhook_templates', desc: 'Template of the payload.' },
               enabled: { type: :boolean, desc: 'Whether the webhook is enabled.' },
               verify_ssl: { type: :boolean, desc: 'Whether to verify the TLS certificate of the target.' },
               ssl_ca_certs: { type: :text, desc: 'CA certificates (PEM) to verify the target with.' },
               proxy_authorization: { type: :boolean, desc: 'Whether to authenticate with the client certificate of the smart proxy.' },
               user: { desc: 'User for basic authentication.' },
               password: { secret: true, puppet: 'Optional[Sensitive[String[1]]]', desc: 'Password for basic authentication.' },
             })

      define(:foremanapi_job_template,
             resource: 'job_templates',
             plugin: 'remote_execution',
             summary: 'Manages a remote execution job template (plugin foreman_remote_execution).',
             desc: 'Unset `job_category`, `provider_type` and `description_format` are taken from the ' \
                   'metadata header of the template when it is created. Locked templates are unlocked for an update and locked again.',
             example: <<~EX,
               foremanapi_job_template { 'Restart service':
                 job_category    => 'Services',
                 provider_type   => 'script',
                 template        => "systemctl restart <%= input('service') %>",
                 template_inputs => [{ name => 'service', input_type => 'user', required => true }],
                 organizations   => ['Example Org'],
               }
             EX
             attributes: {
               template: { type: :text, desc: 'The template. Required when creating.' },
               description: { desc: 'Description.' },
               description_format: { desc: 'Format of the job description, e.g. `%{template_name} %{service}`.' },
               job_category: { desc: 'Job category.' },
               provider_type: { desc: 'Remote execution provider, e.g. `script` (SSH) or `Ansible`.' },
               snippet: { type: :boolean, desc: 'Whether the template is a snippet.' },
               locked: { type: :boolean, desc: 'Whether the template is locked against changes in the UI.' },
               template_inputs: {
                 type: :data, custom: true,
                 puppet: <<~TYPE.strip,
                   Optional[Array[Struct[{
                     name                            => String[1],
                     input_type                      => Enum[user, fact, variable, puppet_parameter],
                     Optional[description]           => String,
                     Optional[required]              => Boolean,
                     Optional[advanced]              => Boolean,
                     Optional[fact_name]             => String[1],
                     Optional[variable_name]         => String[1],
                     Optional[puppet_class_name]     => String[1],
                     Optional[puppet_parameter_name] => String[1],
                     Optional[options]               => Array[String],
                     Optional[value_type]            => Enum[plain, search, date, resource],
                     Optional[resource_type]         => String[1],
                     Optional[hidden_value]          => Boolean,
                     Optional['default']             => String,
                   }]]]
                 TYPE
                 desc: 'Inputs of the template. The list is complete: other inputs are removed.',
               },
               audit_comment: { write_only: true, puppet: 'Optional[String]', desc: 'Comment for the audit log of a change.' },
               **TAXONOMIES,
             })

      define(:foremanapi_scap_content,
             resource: 'scap_contents',
             plugin: 'openscap',
             search_by: 'title',
             summary: 'Manages SCAP content (plugin foreman_openscap).',
             desc: 'The title is the title of the SCAP content. The content is compared by its SHA256 digest.',
             example: <<~EX,
               foremanapi_scap_content { 'Debian 13 SSG':
                 scap_file => file('profile/ssg-debian13-ds.xml'),
               }
             EX
             attributes: {
               scap_file: { type: :text, custom: true, desc: 'The SCAP data stream (XML). Required when creating.' },
               original_filename: { desc: 'Original file name of the content.' },
               **TAXONOMIES,
             })

      define(:foremanapi_scap_tailoring_file,
             resource: 'tailoring_files',
             plugin: 'openscap',
             summary: 'Manages a SCAP tailoring file (plugin foreman_openscap).',
             desc: 'The content is compared by its SHA256 digest.',
             example: <<~EX,
               foremanapi_scap_tailoring_file { 'Example tailoring':
                 scap_file => file('profile/tailoring.xml'),
               }
             EX
             attributes: {
               scap_file: { type: :text, custom: true, desc: 'The tailoring file (XML). Required when creating.' },
               original_filename: { desc: 'Original file name.' },
               **TAXONOMIES,
             })

      define(:foremanapi_scap_policy,
             resource: 'policies',
             plugin: 'openscap',
             summary: 'Manages a compliance policy (plugin foreman_openscap).',
             example: <<~EX,
               foremanapi_scap_policy { 'Debian baseline':
                 scap_content         => 'Debian 13 SSG',
                 scap_content_profile => 'Standard System Security Profile for Debian 13',
                 deploy_by            => 'ansible',
                 period               => 'weekly',
                 weekday              => 'monday',
                 hostgroups           => ['Base/Debian 13'],
               }
             EX
             attributes: {
               description: { desc: 'Description.' },
               scap_content: { type: :entity, resource: 'scap_contents', search_by: 'title', desc: 'SCAP content (title).' },
               scap_content_profile: { custom: true, desc: 'Profile (title) of the SCAP content.' },
               tailoring_file: { type: :entity, resource: 'tailoring_files', desc: 'Tailoring file.' },
               tailoring_file_profile: { custom: true, desc: 'Profile (title) of the tailoring file.' },
               deploy_by: { puppet: 'Optional[Enum[puppet, ansible, manual]]', desc: 'How the policy is deployed.' },
               period: { puppet: 'Optional[Enum[weekly, monthly, custom]]', desc: 'Schedule of the scans.' },
               weekday: { puppet: 'Optional[Enum[monday, tuesday, wednesday, thursday, friday, saturday, sunday]]', desc: 'Day of weekly scans.' },
               day_of_month: { type: :integer, desc: 'Day of monthly scans.' },
               cron_line: { desc: 'Cron line of custom schedules.' },
               hostgroups: { type: :entity_list, resource: 'hostgroups', desc: 'Host groups (titles) the policy applies to.' },
               hosts: { type: :entity_list, resource: 'hosts', desc: 'Hosts the policy applies to.' },
               **TAXONOMIES,
             })

      define(:foremanapi_job_invocation,
             resource: 'job_invocations',
             kind: :refresh,
             plugin: 'remote_execution',
             summary: 'Runs a remote execution job when notified (plugin foreman_remote_execution).',
             desc: 'The resource does nothing in a normal run. When another resource notifies it, Puppet starts ' \
                   'the job (without waiting for it to finish). The title is free text.',
             example: <<~EX,
               foremanapi_job_invocation { 'restart nginx on web servers':
                 job_template => 'Run Command - Script Default',
                 search_query => 'hostgroup_title ~ Web',
                 inputs       => { 'command' => 'systemctl restart nginx' },
                 subscribe    => Foremanapi_provisioning_template['nginx config'],
               }
             EX
             attributes: {
               job_template: { type: :entity, resource: 'job_templates', desc: 'Job template to run (or `feature`).' },
               feature: { desc: 'Remote execution feature to run (or `job_template`).' },
               search_query: { desc: 'Search query selecting the hosts (or `bookmark`).' },
               bookmark: { type: :entity, resource: 'bookmarks', custom: true, desc: 'Bookmark (of hosts) selecting the hosts.' },
               inputs: { type: :hash, puppet: 'Optional[Hash[String[1], Data]]', desc: 'Template inputs, e.g. `{ command => "uptime" }`.' },
               targeting_type: { puppet: 'Optional[Enum[static_query, dynamic_query]]', desc: 'Whether the hosts are resolved now or when the job runs.' },
               randomized_ordering: { type: :boolean, desc: 'Run on the hosts in random order.' },
               execution_timeout_interval: { type: :integer, desc: 'Timeout of the job on a host, in seconds.' },
               description_format: { desc: 'Format of the job description.' },
               ssh: { type: :hash, puppet: 'Optional[Struct[{ Optional[effective_user] => String[1] }]]', desc: 'SSH options.' },
               concurrency_control: {
                 type: :hash, puppet: 'Optional[Struct[{ Optional[time_span] => Integer, Optional[concurrency_level] => Integer }]]',
                 desc: 'Concurrency control.',
               },
               scheduling: { type: :hash, puppet: 'Optional[Struct[{ Optional[start_at] => String, Optional[start_before] => String }]]', desc: 'Scheduling.' },
             })

      define(:foremanapi_smart_proxy_refresh,
             resource: 'smart_proxies',
             kind: :refresh,
             summary: 'Refreshes the features of a smart proxy when notified.',
             desc: 'The title is the name of the smart proxy. The resource does nothing in a normal run.',
             example: <<~EX,
               foremanapi_smart_proxy_refresh { 'foreman.example.com':
                 subscribe => Service['foreman-proxy'],
               }
             EX
             attributes: {})

      define(:foremanapi_build_pxe_default,
             resource: 'provisioning_templates',
             kind: :refresh,
             subscribes: %i[foremanapi_provisioning_template foremanapi_setting],
             summary: 'Builds the default PXE menus on all TFTP smart proxies when notified ("Build PXE Default").',
             desc: 'The title is free text. The resource does nothing in a normal run. It is notified by every ' \
                   'foremanapi_provisioning_template and foremanapi_setting of its connection, as the global ' \
                   'menus come from templates named in settings, and can subscribe to other resources.',
             example: <<~EX,
               foremanapi_build_pxe_default { 'PXE menus': }
             EX
             attributes: {})

      define(:foremanapi_templates_import,
             resource: 'templates',
             kind: :refresh,
             plugin: 'templates',
             summary: 'Imports templates from a git repository when notified (plugin foreman_templates).',
             desc: 'The resource does nothing in a normal run. The title is free text.',
             example: <<~EX,
               foremanapi_templates_import { 'company templates':
                 repo      => 'https://git.example.com/foreman/templates.git',
                 branch    => 'main',
                 prefix    => 'Company ',
                 associate => 'new',
                 subscribe => Vcsrepo['/srv/templates'],
               }
             EX
             attributes: {
               repo: { desc: 'Repository URL or path on the Foreman server.' },
               branch: { desc: 'Branch.' },
               dirname: { desc: 'Directory in the repository.' },
               filter: { desc: 'Import only templates whose names match this regular expression.' },
               negate: { type: :boolean, desc: 'Negate the filter.' },
               prefix: { desc: 'Prefix of the names of imported templates.' },
               associate: { puppet: 'Optional[Enum[always, new, never]]', desc: 'When to associate templates with operating systems, organizations and locations.' },
               force: { type: :boolean, desc: 'Update locked templates.' },
               lock: { type: :boolean, desc: 'Lock imported templates.' },
               verbose: { type: :boolean, desc: 'Log details.' },
               http_proxy_policy: { puppet: 'Optional[Enum[global, none, selected]]', desc: 'Which HTTP proxy to use.' },
               http_proxy: { type: :entity, resource: 'http_proxies', desc: 'HTTP proxy (with `http_proxy_policy => selected`).' },
               **TAXONOMIES,
             })
    end
  end
end
