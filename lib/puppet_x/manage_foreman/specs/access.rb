# frozen_string_literal: true

module PuppetX
  module ManageForeman
    # Organizations, locations, users, groups, roles and authentication.
    module Specs
      define(:foremanapi_organization,
             resource: 'organizations',
             summary: 'Manages a Foreman organization.',
             example: <<~EX,
               foremanapi_organization { 'Example Org':
                 description => 'Managed by Puppet',
                 parameters  => [{ name => 'support_team', value => 'ops' }],
               }
             EX
             attributes: {
               description: { desc: 'Description of the organization.' },
               ignore_types: {
                 type: :list, read: 'select_all_types',
                 desc: 'Resource types that are associated automatically with all objects of the type, e.g. `ProvisioningTemplate`.',
               },
               parameters: nested_parameters('organization_id'),
             })

      define(:foremanapi_location,
             resource: 'locations',
             summary: 'Manages a Foreman location.',
             desc: 'The title is the full title of the location: nested locations are written as `Parent/Child`, ' \
                   'the parent comes from the title.',
             example: <<~EX,
               foremanapi_location { 'Europe/Berlin':
                 organizations => ['Example Org'],
               }
             EX
             refs: [{ type: :foremanapi_location, from: :parent_title }],
             attributes: {
               description: { desc: 'Description of the location.' },
               organizations: ORGANIZATIONS,
               ignore_types: {
                 type: :list, read: 'select_all_types',
                 desc: 'Resource types that are associated automatically with all objects of the type, e.g. `ProvisioningTemplate`.',
               },
               parameters: nested_parameters('location_id'),
             })

      define(:foremanapi_user,
             resource: 'users',
             search_by: 'login',
             summary: 'Manages a Foreman user.',
             desc: 'The title is the login. `password` is only set when the user is created or other attributes change.',
             example: <<~EX,
               foremanapi_user { 'jdoe':
                 firstname     => 'Jane',
                 lastname      => 'Doe',
                 mail          => 'jane.doe@example.com',
                 auth_source   => 'Internal',
                 password      => Sensitive('changeme'),
                 roles         => ['Viewer'],
                 organizations => ['Example Org'],
                 locations     => ['Europe/Berlin'],
               }
             EX
             attributes: {
               firstname: { desc: 'First name.' },
               lastname: { desc: 'Last name.' },
               mail: { desc: 'E-mail address, required by Foreman when creating a user.' },
               description: { desc: 'Description of the user.' },
               admin: { type: :boolean, desc: 'Whether the user is an administrator.' },
               disabled: { type: :boolean, desc: 'Whether the user is disabled.' },
               password: { secret: true, puppet: 'Optional[Sensitive[String[1]]]', desc: 'Password of an internal user.' },
               auth_source: {
                 type: :entity, resource: 'auth_sources',
                 desc: 'Authentication source: `Internal` (default when creating), `External` or an LDAP source.',
               },
               default_organization: { type: :entity, resource: 'organizations', desc: 'Default organization.' },
               default_location: { type: :entity, resource: 'locations', desc: 'Default location.' },
               timezone: { desc: 'Time zone, e.g. `Europe/Berlin`.' },
               locale: { desc: 'Language, e.g. `en` or `de`.' },
               mail_enabled: { type: :boolean, desc: 'Whether the user receives mail notifications.' },
               ui_compact_mode: { type: :boolean, desc: 'Whether the user sees the compact UI.' },
               roles: { type: :entity_list, resource: 'roles', desc: 'Roles of the user.' },
               **TAXONOMIES,
             })

      define(:foremanapi_usergroup,
             resource: 'usergroups',
             summary: 'Manages a Foreman user group.',
             example: <<~EX,
               foremanapi_usergroup { 'admins':
                 admin => true,
                 users => ['jdoe'],
               }
             EX
             attributes: {
               admin: { type: :boolean, desc: 'Whether members are administrators.' },
               users: { type: :entity_list, resource: 'users', desc: 'Members (logins).' },
               usergroups: { type: :entity_list, resource: 'usergroups', desc: 'Member user groups.' },
               roles: { type: :entity_list, resource: 'roles', desc: 'Roles of the group.' },
             })

      define(:foremanapi_external_usergroup,
             resource: 'external_usergroups',
             identity: %i[usergroup name],
             title: '%{usergroup}/%{name}',
             scope: { 'usergroup_id' => :usergroup },
             summary: 'Links a Foreman user group to a group of an authentication source.',
             desc: 'The title is `usergroup/external group`.',
             example: <<~EX,
               foremanapi_external_usergroup { 'admins/foreman-admins':
                 auth_source => 'ldap.example.com',
               }
             EX
             title_patterns: [
               { pattern: '%r{\A\[(?<connection>[a-z0-9_]+)\] (?<usergroup>[^/]+)/(?<name>.+)\z}m', desc: '[connection] usergroup/name' },
               { pattern: '%r{\A(?<usergroup>[^/]+)/(?<name>.+)\z}m', desc: 'usergroup/name' },
             ],
             attributes: {
               usergroup: { type: :entity, resource: 'usergroups', namevar: true, desc: 'The Foreman user group.' },
               auth_source: {
                 type: :entity, resource: 'auth_sources',
                 desc: 'The authentication source (LDAP source or `External`) of the external group.',
               },
             })

      define(:foremanapi_auth_source_ldap,
             resource: 'auth_source_ldaps',
             summary: 'Manages an LDAP authentication source.',
             desc: '`account_password` is only set when the source is created or other attributes change.',
             example: <<~EX,
               foremanapi_auth_source_ldap { 'ldap.example.com':
                 host              => 'ldap.example.com',
                 port              => 636,
                 tls               => true,
                 server_type       => 'free_ipa',
                 account           => 'uid=foreman,cn=users,dc=example,dc=com',
                 account_password  => Sensitive('secret'),
                 base_dn           => 'cn=users,dc=example,dc=com',
                 attr_login        => 'uid',
                 onthefly_register => true,
                 organizations     => ['Example Org'],
               }
             EX
             attributes: {
               host: { desc: 'LDAP server name.' },
               port: { type: :integer, desc: 'LDAP port.' },
               tls: { type: :boolean, desc: 'Whether to use LDAPS.' },
               cacert: {
                 type: :text,
                 desc: 'PEM encoded CA certificates that verify the LDAPS server instead of the system trust store. ' \
                       'Foreman 5.0 and later; older versions ignore it.',
               },
               account: { desc: 'Bind account.' },
               account_password: { secret: true, puppet: 'Optional[Sensitive[String[1]]]', desc: 'Password of the bind account.' },
               base_dn: { desc: 'Base DN of user searches.' },
               groups_base: { desc: 'Base DN of group searches.' },
               ldap_filter: { desc: 'Additional LDAP filter.' },
               attr_login: { desc: 'Attribute of the login name.' },
               attr_firstname: { desc: 'Attribute of the first name.' },
               attr_lastname: { desc: 'Attribute of the last name.' },
               attr_mail: { desc: 'Attribute of the e-mail address.' },
               attr_photo: { desc: 'Attribute of the photo.' },
               onthefly_register: { type: :boolean, desc: 'Whether users are created on their first login.' },
               usergroup_sync: { type: :boolean, desc: 'Whether external user groups are synchronized on login.' },
               server_type: { puppet: 'Optional[Enum[free_ipa, active_directory, posix, netiq]]', desc: 'Type of the LDAP server.' },
               ldap_group_membership: {
                 puppet: 'Optional[Enum[posix, nis_netgroups, rfc4519]]',
                 desc: 'How group membership is stored (POSIX servers only). Older Foreman versions only know ' \
                       '`use_netgroups`, which is derived from this value then.',
               },
               use_netgroups: { type: :boolean, desc: 'Whether to use NIS netgroups instead of POSIX groups.' },
               **TAXONOMIES,
             })

      define(:foremanapi_role,
             resource: 'roles',
             summary: 'Manages a Foreman role and its filters.',
             example: <<~EX,
               foremanapi_role { 'Hostgroup viewer':
                 description => 'Can view host groups',
                 filters     => [{ permissions => ['view_hostgroups'], search => 'title ~ Base/*' }],
               }
             EX
             attributes: {
               description: { desc: 'Description of the role.' },
               filters: {
                 type: :data, custom: true,
                 puppet: 'Optional[Array[Struct[{ permissions => Array[String[1], 1], Optional[search] => String }]]]',
                 desc: 'Filters of the role: permissions (of one resource type per filter), optionally limited by a search. The list is complete.',
               },
               **TAXONOMIES,
             })

      define(:foremanapi_common_parameter,
             resource: 'common_parameters',
             summary: 'Manages a global parameter.',
             example: <<~EX,
               foremanapi_common_parameter { 'ntp_servers':
                 value          => ['ntp1.example.com', 'ntp2.example.com'],
                 parameter_type => 'array',
               }
             EX
             show_params: { 'show_hidden' => true },
             attributes: {
               value: { type: :data, puppet: 'Optional[Data]', desc: 'The value. Arrays and hashes are stored as JSON.' },
               parameter_type: { puppet: 'Optional[Enum[string, boolean, integer, real, array, hash, yaml, json]]', desc: 'Type of the value (default `string`).' },
               hidden_value: { type: :boolean, read: 'hidden_value?', desc: 'Whether the value is hidden in the UI.' },
             })

      define(:foremanapi_setting,
             resource: 'settings',
             kind: :singleton,
             summary: 'Manages a Foreman setting.',
             desc: 'Settings always exist, so the type has no `ensure`. Foreman shows encrypted settings like ' \
                   '`root_pass` as `*****`, so their value cannot be compared: it is set while the setting is ' \
                   'empty and left alone afterwards. Change it in Foreman (or clear it there) to set a new value.',
             example: <<~EX,
               foremanapi_setting { 'entries_per_page':
                 value => 50,
               }
             EX
             refs: [{ from: :setting_value }],
             attributes: {
               value: { type: :data, puppet: 'Data', desc: 'The value of the setting.' },
               settings_type: { read_only: true, puppet: 'Optional[String]', desc: 'Type of the setting, as reported by Foreman.' },
             })
    end
  end
end
