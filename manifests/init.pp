# @summary Writes the connection settings used by the foremanapi_* types
#
# Include this class on the node that manages `foremanapi_*` resources,
# usually the Foreman server itself. It writes the connection settings to
# `/etc/puppetlabs/manage_foreman/connections.yaml` (owner root, mode 0600).
# The top-level parameters describe the connection named `default`.
# `connections` adds more named connections, which resources select with
# their `connection` parameter.
#
# @example Manage the local Foreman with the admin user
#   class { 'manage_foreman':
#     username => 'admin',
#     password => Sensitive('secret'),
#   }
#
# @param url
#   URL of the default connection. Defaults to the node itself.
# @param username
#   User for basic authentication.
# @param password
#   Password or personal access token of `username`.
# @param ca_file
#   CA certificate (PEM) used to verify Foreman's TLS certificate. Defaults to
#   the Puppet CA, which signs the certificate of a Foreman installed by
#   foreman-installer. `system` uses the CA certificates of the system.
# @param client_cert
#   Client certificate (PEM) for TLS client authentication.
# @param client_key
#   Private key (PEM) belonging to `client_cert`.
# @param verify_tls
#   Whether to verify Foreman's TLS certificate. Only disable this in labs.
# @param timeout
#   HTTP timeout in seconds.
# @param retries
#   How often a request is retried when Foreman is unreachable or answers with
#   502, 503 or 504.
# @param task_timeout
#   How long to wait for asynchronous Foreman tasks, in seconds.
# @param connections
#   Additional named connections. The name `default` is reserved for the
#   connection described by the top-level parameters.
class manage_foreman (
  Pattern[/\Ahttps?:\/\/\S+\z/] $url = "https://${facts['networking']['fqdn']}",
  Optional[String[1]] $username = undef,
  Optional[Variant[String[1], Sensitive[String[1]]]] $password = undef,
  Variant[Enum['system'], Pattern[/\A\//]] $ca_file = '/etc/puppetlabs/puppet/ssl/certs/ca.pem',
  Optional[Pattern[/\A\//]] $client_cert = undef,
  Optional[Pattern[/\A\//]] $client_key = undef,
  Boolean $verify_tls = true,
  Integer[1] $timeout = 60,
  Integer[0] $retries = 3,
  Integer[1] $task_timeout = 600,
  Hash[Pattern[/\A[a-z0-9_]+\z/], Manage_foreman::Connection] $connections = {},
) {
  if 'default' in $connections {
    fail('manage_foreman: use the top-level parameters for the connection "default", not $connections')
  }

  $default_connection = {
    'url'          => $url,
    'username'     => $username,
    'password'     => $password,
    'ca_file'      => $ca_file ? { 'system' => undef, default => $ca_file },
    'client_cert'  => $client_cert,
    'client_key'   => $client_key,
    'verify_tls'   => $verify_tls,
    'timeout'      => $timeout,
    'retries'      => $retries,
    'task_timeout' => $task_timeout,
  }

  # Drop unset values and unwrap passwords. The file content stays Sensitive.
  $all = ({ 'default' => $default_connection } + $connections).reduce({}) |$memo, $entry| {
    $settings = $entry[1].filter |$k, $v| { $v =~ NotUndef }.map |$k, $v| {
      $value = if $v =~ Sensitive { $v.unwrap } else { $v }
      [$k, $value]
    }
    $memo + { $entry[0] => Hash($settings) }
  }

  file { '/etc/puppetlabs/manage_foreman':
    ensure => directory,
    owner  => 'root',
    group  => 'root',
    mode   => '0700',
  }

  file { '/etc/puppetlabs/manage_foreman/connections.yaml':
    ensure  => file,
    owner   => 'root',
    group   => 'root',
    mode    => '0600',
    content => Sensitive(manage_foreman::to_yaml({ 'connections' => $all })),
  }
}
