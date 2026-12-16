# Smart proxy, operating system and what provisioning needs. The operating
# system lists templates, media and partition tables declared after it.
foremanapi_operatingsystem { 'Debian 13':
  os_name                => 'Debian',
  major                  => '13',
  family                 => 'Debian',
  release_name           => 'trixie',
  password_hash          => 'SHA512',
  architectures          => ['x86_64', 'aarch64'],
  media                  => ['Debian mirror'],
  ptables                => ['Example LVM'],
  provisioning_templates => ['Example finish', 'Example provision'],
  parameters             => [{ name => 'os_param', value => 1, parameter_type => 'integer' }],
}

foremanapi_os_default_template { 'Debian 13/finish':
  provisioning_template => 'Example finish',
}

foremanapi_os_default_template { 'Debian 13/provision':
  provisioning_template => 'Example provision',
}

foremanapi_architecture { 'aarch64': }

foremanapi_medium { 'Debian mirror':
  path          => 'http://deb.debian.org/debian',
  os_family     => 'Debian',
  organizations => $orgs,
  locations     => $locs,
}

foremanapi_ptable { 'Example LVM':
  layout        => "<%#\nkind: ptable\nname: Example LVM\nmodel: Ptable\noses:\n- Debian\n%>\nd-i partman-auto/method string lvm\n",
  os_family     => 'Debian',
  locked        => true,
  organizations => $orgs,
  locations     => $locs,
}

foremanapi_provisioning_template { 'Example finish':
  template_kind => 'finish',
  template      => "#!/bin/sh\necho finished <%= @host.name %>\n",
  organizations => $orgs,
  locations     => $locs,
}

# the kind comes from the metadata header
foremanapi_provisioning_template { 'Example provision':
  template      => "<%#\nkind: provision\nname: Example provision\n%>\n<%= snippet('Example snippet') %>\n",
  organizations => $orgs,
  locations     => $locs,
}

foremanapi_provisioning_template { 'Example snippet':
  snippet       => true,
  template      => "echo snippet\n",
  organizations => $orgs,
  locations     => $locs,
}

foremanapi_smart_proxy { 'proxy.example.com':
  url           => 'http://mf-proxy:8000',
  organizations => $orgs,
  locations     => $locs,
}

foremanapi_domain { 'example.com':
  fullname      => 'Example domain',
  dns           => 'proxy.example.com',
  parameters    => [{ name => 'domain_param', value => 'd' }],
  organizations => $orgs,
  locations     => $locs,
}

foremanapi_subnet { 'servers':
  description   => 'Server network',
  network       => '192.0.2.0',
  cidr          => 24,
  gateway       => '192.0.2.1',
  dns_primary   => '192.0.2.53',
  ipam          => 'Internal DB',
  from          => '192.0.2.100',
  to            => '192.0.2.199',
  boot_mode     => 'Static',
  vlanid        => 42,
  mtu           => 1500,
  domains       => ['example.com'],
  tftp          => 'proxy.example.com',
  parameters    => [{ name => 'subnet_param', value => 's' }],
  organizations => $orgs,
  locations     => $locs,
}

foremanapi_subnet { 'servers-v6':
  network       => '2001:db8::',
  network_type  => 'IPv6',
  cidr          => 64,
  ipam          => 'EUI-64',
  domains       => ['example.com'],
  organizations => $orgs,
  locations     => $locs,
}

# rebuilt when the templates above change (the fake proxy accepts it)
foremanapi_build_pxe_default { 'PXE menus': }
