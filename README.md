# puppet-manage_foreman

Manages objects inside an existing Foreman through its API, as Puppet
resources: the modules of the Ansible collection
[theforeman.foreman](https://docs.ansible.com/projects/ansible/latest/collections/theforeman/foreman/)
without Katello, with the dependencies between the objects worked out by
Puppet. Installing Foreman itself is left to other modules (e.g.
theforeman/foreman).

Supported: Foreman 3.19 and 5.0 (tested with 3.19.1 and 5.0.1), OpenVox/Puppet
8 and 9.

| Type | Manages |
|---|---|
| `foremanapi_setting` | a setting (no `ensure`) |
| `foremanapi_organization` | an organization and its parameters |
| `foremanapi_location` | a location (nested: `Parent/Child`) and its parameters |
| `foremanapi_common_parameter` | a global parameter |
| `foremanapi_auth_source_ldap` | an LDAP authentication source |
| `foremanapi_user` | a user |
| `foremanapi_usergroup` | a user group |
| `foremanapi_external_usergroup` | the link of a user group to an LDAP or external group |
| `foremanapi_role` | a role and its filters |
| `foremanapi_smart_proxy` | the registration of a smart proxy |
| `foremanapi_architecture` | an architecture |
| `foremanapi_operatingsystem` | an operating system |
| `foremanapi_os_default_template` | the default template of a kind for an operating system |
| `foremanapi_medium` | an installation medium |
| `foremanapi_ptable` | a partition table template |
| `foremanapi_provisioning_template` | a provisioning template or snippet |
| `foremanapi_domain` | a domain |
| `foremanapi_subnet` | a subnet |
| `foremanapi_realm` | a realm |
| `foremanapi_http_proxy` | an HTTP proxy Foreman uses |
| `foremanapi_hostgroup` | a host group (nested: `Parent/Child`) |
| `foremanapi_host` | a host |
| `foremanapi_host_power` | the power state of a host (no `ensure`) |
| `foremanapi_bookmark` | a bookmark |
| `foremanapi_model` | a hardware model |
| `foremanapi_compute_resource` | a compute resource |
| `foremanapi_compute_profile` | a compute profile |
| `foremanapi_compute_attribute` | the VM attributes of a compute profile on a compute resource |
| `foremanapi_image` | an image of a compute resource |
| `foremanapi_environment` | a Puppet environment (foreman_puppet) |
| `foremanapi_puppetclasses_import` | the import of Puppet classes (foreman_puppet) |
| `foremanapi_config_group` | a config group (foreman_puppet) |
| `foremanapi_smart_class_parameter` | a smart class parameter (foreman_puppet, no `ensure`) |
| `foremanapi_override_value` | one override value of a smart class parameter (foreman_puppet) |
| `foremanapi_discovery_rule` | a discovery rule (foreman_discovery) |
| `foremanapi_job_template` | a job template and its inputs (foreman_remote_execution) |
| `foremanapi_webhook` | a webhook (foreman_webhooks) |
| `foremanapi_scap_content` | SCAP content (foreman_openscap) |
| `foremanapi_scap_tailoring_file` | a SCAP tailoring file (foreman_openscap) |
| `foremanapi_scap_policy` | a compliance policy (foreman_openscap) |
| `foremanapi_snapshot` | a snapshot of a virtual host (foreman_snapshot_management) |
| `foremanapi_job_invocation` | runs a job when notified (foreman_remote_execution) |
| `foremanapi_smart_proxy_refresh` | refreshes the features of a smart proxy when notified |
| `foremanapi_templates_import` | imports templates from git when notified (foreman_templates) |

The types are prefixed `foremanapi_` because the module theforeman/foreman
already has types like `foreman_hostgroup`. Each type is documented in
[REFERENCE.md](REFERENCE.md).

The collection's `*_info` modules correspond to `puppet resource`, e.g.
`puppet resource foremanapi_hostgroup` lists all host groups. Katello
(content views, products, repositories, activation keys, ...) is not
supported. `registration_command` and `wait_for_task` have no counterpart:
they produce no state to manage.

## Setup

Include the class `manage_foreman` on the node that applies the resources,
usually the Foreman server itself. It writes the connection settings to
`/etc/puppetlabs/manage_foreman/connections.yaml` (root only, mode 0600). By
default it connects to `https://<fqdn>` and verifies the certificate with the
Puppet CA (`ca_file => 'system'` uses the CA certificates of the system):

```puppet
class { 'manage_foreman':
  username => 'admin',
  password => Sensitive('secret'),
}
```

Instead of a password, a client certificate (`client_cert` and `client_key`)
can be used where Foreman accepts it. Further Foreman servers are added as
named connections:

```puppet
class { 'manage_foreman':
  username    => 'admin',
  password    => Sensitive('secret'),
  connections => {
    'lab' => { 'url' => 'https://foreman.lab.example.com', 'username' => 'admin', 'password' => Sensitive('lab') },
  },
}
```

A resource uses another connection when its title starts with
`[connection] `, e.g. `foremanapi_domain { '[lab] lab.example.com': }`.

The module talks to the API directly (Ruby on the agent); it needs no Ansible,
hammer or extra gems.

### Objects from Hiera

The parameter `config` declares Foreman objects from Hiera. Its keys are the
type names without the `foremanapi_` prefix, which map titles to the
attributes of the resources. Passwords (`password`, `account_password`,
`root_pass`) may be plain strings (e.g. decrypted by hiera-eyaml): the class
wraps them as Sensitive.

```yaml
manage_foreman::username: 'admin'
manage_foreman::config:
  organization:
    'Example Org':
      description: 'Example organization'
  auth_source_ldap:
    'ldap.example.com':
      host: 'ldap.example.com'
      account_password: "%{lookup('ldap_bind_password')}"
  hostgroup:
    'Base/Web':
      operatingsystem: 'Debian 13'
      organizations:
        - 'Example Org'
```

The objects belong to the class `manage_foreman`, so a profile that installs
Foreman can order them after the installation with
`Class['foreman'] -> Class['manage_foreman']`.

## Usage

```puppet
foremanapi_organization { 'Example Org': }

foremanapi_location { ['Europe', 'Europe/Berlin']:
  organizations => ['Example Org'],
}

foremanapi_operatingsystem { 'Debian 13':
  os_name                => 'Debian',
  major                  => '13',
  family                 => 'Debian',
  architectures          => ['x86_64'],
  ptables                => ['Preseed default'],
  provisioning_templates => ['Preseed default', 'Preseed default finish'],
}

foremanapi_hostgroup { 'Base/Web':
  operatingsystem => 'Debian 13',
  architecture    => 'x86_64',
  environment     => 'production',
  puppetclasses   => ['profile::web'],
  parameters      => [{ name => 'ntp_server', value => 'ntp.example.com' }],
  organizations   => ['Example Org'],
  locations       => ['Europe/Berlin'],
}
```

Attributes that are not set are not managed. Other objects are referenced by
their name: host groups, locations and operating systems by their title
(`Base/Web`, `Europe/Berlin`, `Debian 13`), users by their login.

Lists of associations (`organizations`, `architectures`, ...) and of
parameters are complete: entries not listed are removed. Parameters are
compared by the keys given, so leaving out `parameter_type` (default `string`)
or `hidden_value` is fine.

Passwords (`password`, `root_pass`, `account_password`, ...) cannot be read
from Foreman: they are set when an object is created, and sent again whenever
another attribute of the object changes. To change only a password, change it
together with another attribute or recreate the object. Encrypted settings
(`foremanapi_setting { 'root_pass': }`) read as `*****`: they are set while
Foreman reports them empty and are not compared afterwards.

Attributes the Foreman version doesn't know (e.g. `cacert` of LDAP sources
before Foreman 5.0) are left out with a warning and are not compared.

## Order of the resources

Puppet orders the resources by the objects they reference, without
`require`:

* An object comes after the objects named in its attributes on the same
  connection: a host group after its operating system, domain, subnet, parent
  group, organizations and locations, a subnet after its domains and smart
  proxies, and so on.
* Settings naming an object (`default_location`, `default_organization`,
  `default_puppet_environment`) come after that object.
* Resources using Puppet classes come after `foremanapi_puppetclasses_import`,
  override values after their smart class parameter.
* Operating systems and templates, media, partition tables and architectures
  can declare their association on either side. Puppet orders them by the
  side that declares it; if both do, the operating system comes first. If an
  associated object does not exist yet, it is skipped with a warning and
  associated when it is created.
* Absent resources are deleted in reverse order: objects before the objects
  they use, child host groups before their parents, subnets before domains
  before smart proxies. If Foreman refuses to delete an object because of an
  association (a subnet and its domains block each other), the module clears
  the object's associations and deletes it again.

The order only covers resources in the catalog. Objects that exist in Foreman
but are not managed by Puppet must exist before they are referenced.

## Refresh-only types and actions

`foremanapi_job_invocation`, `foremanapi_smart_proxy_refresh` and
`foremanapi_templates_import` do nothing in a normal run. They act when
another resource notifies them, like an `exec` with `refreshonly`:

```puppet
foremanapi_templates_import { 'company templates':
  repo      => 'https://git.example.com/foreman/templates.git',
  branch    => 'main',
  subscribe => Vcsrepo['/srv/foreman-templates'],
}
```

`foremanapi_build_pxe_default` ("Build PXE Default") writes the global PXE
menus to the TFTP smart proxies. Every `foremanapi_provisioning_template` and
`foremanapi_setting` of its connection notifies it, so declaring it once is
enough:

```puppet
foremanapi_build_pxe_default { 'PXE menus': }
```

With `manage_foreman::config` that is `build_pxe_default: { 'PXE menus': {} }`.

`foremanapi_puppetclasses_import` checks with a dry run whether there is
something to import and only imports then.

## Names

The types and their attributes follow the Foreman API (apidoc v2), not the
Ansible collection: a type is named after the API resource
(`common_parameters` is `foremanapi_common_parameter`, `ptables` is
`foremanapi_ptable`), an attribute after the API field (a domain's `fullname`,
a subnet's `from`, `to`, `dhcp`, `tftp`, ...). References to other objects
drop the `_id`/`_ids` suffix and take names instead of ids
(`operatingsystem`, `organizations`), and parameters are a list
(`parameters`) instead of `*_parameters_attributes`.

| Ansible module | Type |
|---|---|
| `global_parameter` | `foremanapi_common_parameter` |
| `hardware_model` | `foremanapi_model` |
| `installation_medium` | `foremanapi_medium` |
| `partition_table` | `foremanapi_ptable` |
| `puppet_environment` | `foremanapi_environment` |
| `smart_class_parameter_override_value` | `foremanapi_override_value` |

Exceptions: an operating system's `name` field is `os_name` (the namevar is
its title), a compute resource's `provider` is `compute_provider` (`provider`
is a Puppet metaparameter), and the OpenSCAP types keep the `scap_` prefix.

## Differences to the Ansible collection

* Host groups and locations are named by their full title; the parent comes
  from the title (no `parent` attribute).
* An operating system is named by its title, which the module stores as its
  description; Foreman's own name field is `os_name`.
* The kind of a new provisioning template is taken from its metadata header
  if neither `template_kind` nor `snippet` is set; `snippet => true` makes a
  snippet.
* Locked templates are unlocked for changes and locked again.
* `state: present_with_defaults` and `updated_name` are not supported.

## Limitations

* Values of parameters with `hidden_value => true` appear in Puppet's change
  messages and reports. Keep secrets in Sensitive attributes.
* Not covered by the integration tests yet: compute resources, compute
  attributes, images, snapshots, realms, HTTP proxies, host power, OpenSCAP,
  job invocations and template imports.

## Development

The type files in `lib/puppet/type` and `lib/puppet/provider` are generated
from the specs in `lib/puppet_x/manage_foreman/specs` by
`scripts/generate_types.rb`; a unit test fails when they are out of date.
Special cases of the API live in `lib/puppet_x/manage_foreman/providers`.

```sh
scripts/ruby.sh bundle install
scripts/ruby.sh bundle exec ruby scripts/generate_types.rb
scripts/ruby.sh bundle exec rake test rubocop
scripts/ruby.sh bundle exec rake strings:generate:reference   # REFERENCE.md
scripts/integration-test.sh 3.19.1 8   # Foreman 3.19.1, OpenVox 8 (Docker)
```

The integration test starts PostgreSQL, Foreman with the plugins of
`spec/integration/foreman/Dockerfile` and a fake smart proxy, and applies the
manifests in `spec/integration/manifests` twice each: the first run must
change something, the second nothing. Foreman 5.0 images need an x86-64-v3
CPU (AVX2).

## License

MIT, see [LICENSE](LICENSE).
