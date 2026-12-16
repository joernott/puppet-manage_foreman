# frozen_string_literal: true

# A minimal Foreman smart proxy for the integration tests: it announces the
# features the tests use and serves Puppet environments and classes for the
# class import. Unknown requests are logged and answered with 404.
#
# Usage: ruby fake_proxy.rb [port]

require 'json'
require 'socket'

PORT = Integer(ARGV[0] || 8000)
FEATURES = %w[puppet puppetca dns tftp templates logs].freeze
CLASSES = {
  'ntp' => { 'servers' => ['pool.ntp.org'], 'enable' => true },
  'profile::base' => { 'motd' => 'managed by Puppet' },
  'profile::web' => {},
}.freeze

def v2_features
  FEATURES.to_h do |feature|
    settings = (feature == 'puppet') ? { 'puppet_url' => 'https://puppet.example.com:8140' } : {}
    [feature, { 'http_enabled' => true, 'https_enabled' => false, 'state' => 'running', 'capabilities' => [], 'settings' => settings }]
  end
end

def classes
  CLASSES.map do |name, params|
    mod, _sep, short = name.rpartition('::')
    { name => { 'name' => short, 'module' => (mod.empty? ? nil : mod), 'params' => params } }
  end
end

def route(method, path)
  # PXE default menus written by build_pxe_default
  return {} if method == 'POST' && path.match?(%r{\A/tftp/[^/]+/create_default\z})
  return nil unless method == 'GET'

  case path
  when '/version' then { 'version' => '3.19.0', 'modules' => FEATURES.to_h { |f| [f, '3.19.0'] } }
  when '/features' then FEATURES
  when '/v2/features' then v2_features
  when '/puppet/environments' then ['production']
  when %r{\A/puppet/environments/([^/]+)\z} then { 'name' => Regexp.last_match(1), 'paths' => ['/etc/puppetlabs/code/environments'] }
  when %r{\A/puppet/environments/[^/]+/classes(_and_errors)?\z} then classes
  when '/tftp/serverName' then { 'serverName' => '192.0.2.1' }
  when '/puppet/ca' then {}
  end
end

server = TCPServer.new('0.0.0.0', PORT)
warn "fake smart proxy listening on #{PORT}"
loop do
  client = server.accept
  Thread.new(client) do |socket|
    request = socket.gets.to_s
    method, target = request.split
    length = 0
    while (line = socket.gets) && line != "\r\n"
      length = line.split(':', 2).last.to_i if line.downcase.start_with?('content-length:')
    end
    socket.read(length) if length.positive?
    path = target.to_s.split('?').first
    body = route(method, path)
    status = body.nil? ? '404 Not Found' : '200 OK'
    warn "#{method} #{target} -> #{status}"
    payload = JSON.generate(body.nil? ? { 'error' => 'not found' } : body)
    socket.write("HTTP/1.1 #{status}\r\nContent-Type: application/json\r\nContent-Length: #{payload.bytesize}\r\nConnection: close\r\n\r\n#{payload}")
  rescue StandardError => e
    warn "error: #{e.class}: #{e.message}"
  ensure
    socket.close
  end
end
