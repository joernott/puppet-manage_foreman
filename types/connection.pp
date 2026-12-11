# @summary Settings of one connection to a Foreman server
#
# Authenticate with a user and password, or with a user and a personal access
# token as password.
#
# @example A connection with a password
#   {
#     'url'      => 'https://foreman.example.com',
#     'username' => 'admin',
#     'password' => Sensitive('secret'),
#     'ca_file'  => '/etc/puppetlabs/puppet/ssl/certs/ca.pem',
#   }
type Manage_foreman::Connection = Struct[{
  url                    => Pattern[/\Ahttps?:\/\/\S+\z/],
  Optional[username]     => String[1],
  Optional[password]     => Variant[String[1], Sensitive[String[1]]],
  Optional[ca_file]      => Pattern[/\A\//],
  Optional[client_cert]  => Pattern[/\A\//],
  Optional[client_key]   => Pattern[/\A\//],
  Optional[verify_tls]   => Boolean,
  Optional[timeout]      => Integer[1],
  Optional[retries]      => Integer[0],
  Optional[task_timeout] => Integer[1],
}]
