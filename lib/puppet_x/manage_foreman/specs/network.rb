# frozen_string_literal: true

module PuppetX
  module ManageForeman
    # Domains, subnets, smart proxies, realms and HTTP proxies.
    module Specs
      define(:foremanapi_domain,
             resource: 'domains',
             summary: 'Manages a domain.',
             example: <<~EX,
               foremanapi_domain { 'example.com':
                 description   => 'Example domain',
                 dns_proxy     => 'foreman.example.com',
                 organizations => ['Example Org'],
                 locations     => ['Europe/Berlin'],
               }
             EX
             attributes: {
               description: { field: 'fullname', desc: 'Full name or description of the domain.' },
               dns_proxy: proxy('dns_id', 'Smart proxy that manages DNS records of the domain.'),
               parameters: parameters('domain_parameters_attributes'),
               **TAXONOMIES,
             })

      define(:foremanapi_subnet,
             resource: 'subnets',
             summary: 'Manages a subnet.',
             desc: 'Give either `mask` or `cidr`, the other is derived when the subnet is created or changed.',
             example: <<~EX,
               foremanapi_subnet { 'servers':
                 network                  => '192.0.2.0',
                 cidr                     => 24,
                 gateway                  => '192.0.2.1',
                 dns_primary              => '192.0.2.53',
                 ipam                     => 'Internal DB',
                 from_ip                  => '192.0.2.100',
                 to_ip                    => '192.0.2.199',
                 boot_mode                => 'Static',
                 domains                  => ['example.com'],
                 tftp_proxy               => 'foreman.example.com',
                 remote_execution_proxies => ['foreman.example.com'],
                 organizations            => ['Example Org'],
                 locations                => ['Europe/Berlin'],
               }
             EX
             attributes: {
               description: { desc: 'Description of the subnet.' },
               network_type: { puppet: 'Optional[Enum[IPv4, IPv6]]', desc: 'IPv4 or IPv6, derived from `network` when creating.' },
               network: { desc: 'Network address. Required when creating.' },
               cidr: { type: :integer, desc: 'Prefix length.' },
               mask: { desc: 'Netmask (IPv4).' },
               gateway: { desc: 'Gateway address.' },
               dns_primary: { desc: 'Primary DNS server.' },
               dns_secondary: { desc: 'Secondary DNS server.' },
               from_ip: { field: 'from', desc: 'Start of the IP range for IP address management.' },
               to_ip: { field: 'to', desc: 'End of the IP range for IP address management.' },
               ipam: { puppet: "Optional[Enum[DHCP, 'Internal DB', 'Random DB', EUI-64, 'External IPAM', None]]", desc: 'IP address management.' },
               boot_mode: { puppet: 'Optional[Enum[DHCP, Static]]', desc: 'Default boot mode of interfaces in the subnet.' },
               vlanid: { type: :integer, desc: 'VLAN id.' },
               mtu: { type: :integer, desc: 'MTU.' },
               externalipam_group: { desc: 'Group of the external IPAM.' },
               domains: { type: :entity_list, resource: 'domains', desc: 'Domains of the subnet.' },
               dhcp_proxy: proxy('dhcp_id', 'Smart proxy for DHCP.'),
               tftp_proxy: proxy('tftp_id', 'Smart proxy for TFTP.'),
               httpboot_proxy: proxy('httpboot_id', 'Smart proxy for HTTP boot.'),
               dns_proxy: proxy('dns_id', 'Smart proxy for reverse DNS.'),
               template_proxy: proxy('template_id', 'Smart proxy for templates.'),
               discovery_proxy: proxy('discovery_id', 'Smart proxy for discovery (plugin foreman_discovery).'),
               bmc_proxy: proxy('bmc_id', 'Smart proxy for BMC.'),
               externalipam_proxy: proxy('externalipam_id', 'Smart proxy for external IPAM.'),
               remote_execution_proxies: {
                 type: :entity_list, resource: 'smart_proxies', field: 'remote_execution_proxy_ids',
                 desc: 'Smart proxies for remote execution (plugin foreman_remote_execution).',
               },
               parameters: parameters('subnet_parameters_attributes'),
               **TAXONOMIES,
             })

      define(:foremanapi_smart_proxy,
             resource: 'smart_proxies',
             summary: 'Registers a smart proxy.',
             desc: 'Foreman contacts the proxy when it is registered or its URL changes, so it must be reachable.',
             example: <<~EX,
               foremanapi_smart_proxy { 'foreman.example.com':
                 url           => 'https://foreman.example.com:8443',
                 organizations => ['Example Org'],
                 locations     => ['Europe/Berlin'],
               }
             EX
             attributes: {
               url: { desc: 'URL of the proxy. Required when creating.' },
               **TAXONOMIES,
             })

      define(:foremanapi_realm,
             resource: 'realms',
             summary: 'Manages a realm (Kerberos/FreeIPA/AD host enrolment).',
             example: <<~EX,
               foremanapi_realm { 'EXAMPLE.COM':
                 realm_proxy => 'foreman.example.com',
                 realm_type  => 'FreeIPA',
               }
             EX
             attributes: {
               realm_proxy: proxy('realm_proxy_id', 'Smart proxy with the realm feature.'),
               realm_type: { puppet: "Optional[Enum['Red Hat Identity Management', FreeIPA, 'Active Directory']]", desc: 'Type of the realm.' },
               **TAXONOMIES,
             })

      define(:foremanapi_http_proxy,
             resource: 'http_proxies',
             summary: 'Manages an HTTP proxy Foreman uses for outgoing requests.',
             example: <<~EX,
               foremanapi_http_proxy { 'corporate':
                 url => 'http://proxy.example.com:3128',
               }
             EX
             attributes: {
               url: { desc: 'URL of the proxy. Required when creating.' },
               proxy_username: { field: 'username', desc: 'User for the proxy.' },
               proxy_password: { field: 'password', secret: true, puppet: 'Optional[Sensitive[String[1]]]', desc: 'Password for the proxy.' },
               **TAXONOMIES,
             })
    end
  end
end
