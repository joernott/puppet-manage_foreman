# Removes everything again, in a single run: the dependencies are reversed,
# so objects are deleted before the objects they use.
Foremanapi_architecture { ensure => absent }
Foremanapi_auth_source_ldap { ensure => absent }
Foremanapi_bookmark { ensure => absent }
Foremanapi_compute_profile { ensure => absent }
Foremanapi_config_group { ensure => absent }
Foremanapi_discovery_rule { ensure => absent }
Foremanapi_domain { ensure => absent }
Foremanapi_external_usergroup { ensure => absent }
Foremanapi_global_parameter { ensure => absent }
Foremanapi_hardware_model { ensure => absent }
Foremanapi_host { ensure => absent }
Foremanapi_hostgroup { ensure => absent }
Foremanapi_installation_medium { ensure => absent }
Foremanapi_job_template { ensure => absent }
Foremanapi_location { ensure => absent }
Foremanapi_operatingsystem { ensure => absent }
Foremanapi_organization { ensure => absent }
Foremanapi_os_default_template { ensure => absent }
Foremanapi_partition_table { ensure => absent }
Foremanapi_provisioning_template { ensure => absent }
Foremanapi_puppet_environment { ensure => absent }
Foremanapi_role { ensure => absent }
Foremanapi_smart_class_parameter_override_value { ensure => absent }
Foremanapi_smart_proxy { ensure => absent }
Foremanapi_subnet { ensure => absent }
Foremanapi_user { ensure => absent }
Foremanapi_usergroup { ensure => absent }
Foremanapi_webhook { ensure => absent }

foremanapi_setting { 'default_location':
  value => '',
}

foremanapi_host { 'web01.example.com': }
foremanapi_discovery_rule { 'small-vms': }
foremanapi_bookmark { 'hosts/Web servers': }
foremanapi_hardware_model { 'Example 1000': }
foremanapi_compute_profile { '9-Test': }
foremanapi_webhook { 'host created': }
foremanapi_job_template { 'Example restart service': }
foremanapi_smart_class_parameter_override_value { 'profile::base::motd hostgroup=Base/Web': }
foremanapi_hostgroup { ['Base', 'Base/Web']: }
foremanapi_config_group { 'Base classes': }
foremanapi_puppet_environment { 'production': }
foremanapi_subnet { ['servers', 'servers-v6']: }
foremanapi_domain { 'example.com': }
foremanapi_smart_proxy { 'proxy.example.com': }
foremanapi_os_default_template { ['Debian 13/finish', 'Debian 13/provision']: }
foremanapi_operatingsystem { 'Debian 13': }
foremanapi_provisioning_template { ['Example finish', 'Example provision', 'Example snippet']: }
foremanapi_partition_table { 'Example LVM': }
foremanapi_installation_medium { 'Debian mirror': }
foremanapi_architecture { 'aarch64': }
foremanapi_external_usergroup { 'admins/foreman-admins': }
foremanapi_usergroup { 'admins': }
foremanapi_user { 'jdoe': }
foremanapi_role { 'Hostgroup viewer': }
foremanapi_auth_source_ldap { 'ldap.example.com': }
foremanapi_global_parameter { ['ntp_servers', 'enable_feature', '[second] second_connection_param']: }
foremanapi_location { ['Europe/Berlin', 'Europe']: }
foremanapi_organization { 'Example Org': }
