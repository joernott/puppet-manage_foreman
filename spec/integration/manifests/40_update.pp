# Changes to existing objects.
foremanapi_setting { 'entries_per_page':
  value => '30',
}

foremanapi_organization { 'Example Org':
  description => 'Changed by Puppet',
  parameters  => [{ name => 'org_param', value => 'y' }],
}

foremanapi_global_parameter { 'ntp_servers':
  value          => ['ntp3.example.com'],
  parameter_type => 'array',
}

foremanapi_role { 'Hostgroup viewer':
  filters => [{ permissions => ['view_hostgroups', 'edit_hostgroups'], search => 'title ~ Base*' }],
}

foremanapi_user { 'jdoe':
  mail     => 'jdoe@example.com',
  password => Sensitive('Changed-456'),
}

foremanapi_operatingsystem { 'Debian 13':
  minor                  => '1',
  provisioning_templates => ['Example finish'],
}

# locked: unlocked for the update and locked again
foremanapi_partition_table { 'Example LVM':
  layout => "<%#\nkind: ptable\nname: Example LVM\nmodel: Ptable\noses:\n- Debian\n%>\nd-i partman-auto/method string regular\n",
}

foremanapi_provisioning_template { 'Example finish':
  template => "#!/bin/sh\necho done <%= @host.name %>\n",
}

foremanapi_subnet { 'servers':
  description => 'Changed server network',
  mask        => '255.255.254.0',
  network     => '192.0.2.0',
}

foremanapi_hostgroup { 'Base':
  parameters => [{ name => 'hg_param', value => { 'a' => 2 }, parameter_type => 'hash' }],
}

foremanapi_smart_class_parameter { 'ntp::servers':
  default_value   => ['ntp9.example.com'],
  override_values => [],
}

foremanapi_job_template { 'Example restart service':
  template_inputs => [
    { name => 'service', input_type => 'user', required => false },
    { name => 'delay', input_type => 'user', options => ['0', '10'] },
  ],
}
