# Hosts, bookmarks, compute profiles, webhooks, job templates, discovery
# rules and a refresh-only type.
foremanapi_host { 'web01.example.com':
  hostgroup    => 'Base/Web',
  organization => 'Example Org',
  location     => 'Europe/Berlin',
  managed      => false,
  comment      => 'Registered by Puppet',
  owner        => 'jdoe',
  parameters   => [{ name => 'host_param', value => 'h' }],
}

foremanapi_bookmark { 'hosts/Web servers':
  query  => 'hostgroup_title ~ Base/Web',
  public => true,
}

foremanapi_hardware_model { 'Example 1000':
  vendor_class => 'Example Inc.',
  info         => 'Test model',
}

foremanapi_compute_profile { '9-Test': }

foremanapi_webhook { 'host created':
  target_url       => 'https://hooks.example.com/foreman',
  http_method      => 'POST',
  event            => 'host_created.event.foreman',
  webhook_template => 'Webhook Template - Payload Default',
  enabled          => false,
}

foremanapi_job_template { 'Example restart service':
  job_category    => 'Services',
  provider_type   => 'script',
  template        => "systemctl restart <%= input('service') %>\n",
  template_inputs => [
    { name => 'service', input_type => 'user', required => true, description => 'Name of the service' },
  ],
  organizations   => $orgs,
  locations       => $locs,
}

foremanapi_discovery_rule { 'small-vms':
  search        => 'facts.virtual = kvm',
  hostgroup     => 'Base/Web',
  hostname      => 'vm-<%= rand(99999) %>',
  priority      => 10,
  max_count     => 5,
  enabled       => false,
  organizations => $orgs,
  locations     => $locs,
}

# runs once, when the bookmark is created
foremanapi_smart_proxy_refresh { 'proxy.example.com':
  subscribe => Foremanapi_bookmark['hosts/Web servers'],
}
