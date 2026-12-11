# frozen_string_literal: true

require 'ipaddr'

module PuppetX
  module ManageForeman
    module Providers
      # Subnets: the network type comes from the address, the netmask from
      # the prefix length and vice versa.
      class Subnet < EntityProvider
        def post_payload(_ctx, payload, should, current)
          network = should[:network] || (current && current[:network])
          ipv6 = (should[:network_type] || (current && current[:network_type])) == 'IPv6' || network.to_s.include?(':')
          payload['network_type'] ||= ipv6 ? 'IPv6' : 'IPv4' if current.nil?
          return payload if ipv6

          if payload.key?('cidr') && should[:mask].nil?
            payload['mask'] = IPAddr.new('255.255.255.255').mask(Integer(payload['cidr'])).to_s
          elsif payload.key?('mask') && should[:cidr].nil?
            payload['cidr'] = IPAddr.new(payload['mask']).to_i.to_s(2).count('1')
          end
          payload
        end
      end
    end
  end
end
