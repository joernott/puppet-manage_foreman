# Puppet ENC (plugin foreman_puppet): environment, class import, smart class
# parameters and host groups that use the imported classes.
foremanapi_hostgroup { 'Base/Web':
  description   => 'Web servers',
  puppetclasses => ['profile::web'],
  parameters    => [{ name => 'web_param', value => 'w' }],
  organizations => $orgs,
  locations     => $locs,
}

foremanapi_hostgroup { 'Base':
  operatingsystem => 'Debian 13',
  architecture    => 'x86_64',
  medium          => 'Debian mirror',
  ptable          => 'Example LVM',
  pxe_loader      => 'Grub2 UEFI',
  domain          => 'example.com',
  subnet          => 'servers',
  environment     => 'production',
  puppet_proxy    => 'proxy.example.com',
  puppetclasses   => ['ntp'],
  config_groups   => ['Base classes'],
  root_pass       => Sensitive('Secret-123'),
  parameters      => [
    { name => 'hg_param', value => { 'a' => 1, 'b' => [true] }, parameter_type => 'hash' },
    { name => 'hg_secret', value => 'hidden', hidden_value => true },
  ],
  organizations   => $orgs,
  locations       => $locs,
}

foremanapi_config_group { 'Base classes':
  puppetclasses => ['ntp', 'profile::base'],
}

foremanapi_smart_class_parameter { 'ntp::servers':
  override        => true,
  parameter_type  => 'array',
  default_value   => ['ntp1.example.com'],
  override_values => [{ match => 'domain=example.com', value => ['ntp2.example.com'] }],
}

foremanapi_smart_class_parameter { 'profile::base::motd':
  override => true,
}

foremanapi_smart_class_parameter_override_value { 'profile::base::motd hostgroup=Base/Web':
  value => 'Welcome to a web server',
}

foremanapi_puppetclasses_import { 'proxy.example.com':
  environment => 'production',
}

foremanapi_puppet_environment { 'production':
  organizations => $orgs,
  locations     => $locs,
}
