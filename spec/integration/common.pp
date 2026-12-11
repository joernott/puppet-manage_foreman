class { 'manage_foreman':
  url         => 'http://127.0.0.1:13000',
  username    => 'admin',
  password    => Sensitive('changeme'),
  ca_file     => 'system',
  connections => {
    # the same server again, to test titles with a [connection] prefix
    'second' => {
      'url'      => 'http://127.0.0.1:13000',
      'username' => 'admin',
      'password' => Sensitive('changeme'),
    },
  },
}

$orgs = ['Example Org']
$locs = ['Europe/Berlin']

