# Settings, taxonomies, authentication, users and roles. Resources are
# declared in an order that does not work as is (e.g. the setting naming a
# location before the location), so the run depends on the autorequires.
foremanapi_setting { 'default_location':
  value => 'Europe/Berlin',
}

foremanapi_setting { 'entries_per_page':
  value => 50,
}

foremanapi_setting { 'login_text':
  value => 'Managed by Puppet',
}

foremanapi_location { 'Europe/Berlin':
  description   => 'Berlin office',
  organizations => $orgs,
}

foremanapi_location { 'Europe':
  organizations => $orgs,
}

foremanapi_organization { 'Example Org':
  description => 'Managed by Puppet',
  parameters  => [
    { name => 'org_param', value => 'x' },
    { name => 'org_list', value => ['a', 'b'], parameter_type => 'array' },
  ],
}

foremanapi_common_parameter { 'ntp_servers':
  value          => ['ntp1.example.com', 'ntp2.example.com'],
  parameter_type => 'array',
}

foremanapi_common_parameter { 'enable_feature':
  value          => true,
  parameter_type => 'boolean',
}

foremanapi_common_parameter { '[second] second_connection_param':
  value => 'set through the connection second',
}

foremanapi_auth_source_ldap { 'ldap.example.com':
  host              => 'ldap.example.com',
  port              => 636,
  tls               => true,
  server_type       => 'free_ipa',
  account           => 'uid=foreman,cn=users,cn=accounts,dc=example,dc=com',
  account_password  => Sensitive('secret'),
  base_dn           => 'cn=users,cn=accounts,dc=example,dc=com',
  groups_base       => 'cn=groups,cn=accounts,dc=example,dc=com',
  attr_login        => 'uid',
  attr_firstname    => 'givenName',
  attr_lastname     => 'sn',
  attr_mail         => 'mail',
  onthefly_register => true,
  usergroup_sync    => true,
  organizations     => $orgs,
  locations         => $locs,
}

foremanapi_user { 'jdoe':
  firstname            => 'Jane',
  lastname             => 'Doe',
  mail                 => 'jane.doe@example.com',
  password             => Sensitive('Changeme-123'),
  roles                => ['Hostgroup viewer', 'Viewer'],
  default_organization => 'Example Org',
  default_location     => 'Europe/Berlin',
  organizations        => $orgs,
  locations            => $locs,
}

foremanapi_role { 'Hostgroup viewer':
  description => 'Can view host groups',
  filters     => [
    { permissions => ['view_hostgroups'], search => 'title ~ Base*' },
    { permissions => ['view_architectures'] },
    { permissions => ['view_operatingsystems'] },
  ],
}

foremanapi_usergroup { 'admins':
  admin => true,
  users => ['jdoe'],
}

foremanapi_external_usergroup { 'admins/foreman-admins':
  auth_source => 'External',
}
