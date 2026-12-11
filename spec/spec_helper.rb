# frozen_string_literal: true

require 'voxpupuli/test/spec_helper'
require 'webmock/rspec'
require 'tmpdir'
require 'yaml'
require 'zlib'
require 'json'

# Unit tests never talk to a real Foreman.
WebMock.disable_net_connect!

# Helpers for the provider and library tests.
module ManageForemanSpecHelpers
  URL = 'https://foreman.example.com'
  APIDOC = File.expand_path('fixtures/apidoc/foreman-3.19.1.json.gz', __dir__)

  def self.apidoc
    @apidoc ||= Zlib::GzipReader.open(APIDOC, &:read)
  end

  # Points the library at a temporary connection file for the example.
  def use_connections(connections = { 'default' => { 'url' => URL, 'username' => 'admin', 'password' => 'pw', 'retries' => 0 } })
    dir = Dir.mktmpdir
    path = File.join(dir, 'connections.yaml')
    File.write(path, { 'connections' => connections }.to_yaml)
    ENV['MANAGE_FOREMAN_CONFIG'] = path
    ENV['MANAGE_FOREMAN_CACHE_DIR'] = File.join(dir, 'cache')
    PuppetX::ManageForeman::RunState.reset!
    path
  end

  # Stubs the status and the apidoc of Foreman 3.19.1 with the plugins of
  # the integration test image.
  def stub_foreman(url = URL)
    headers = { 'Content-Type' => 'application/json', 'Apipie-Checksum' => 'abc123' }
    stub_request(:get, "#{url}/api/status").to_return(status: 200, body: '{"version":"3.19.1"}', headers: headers)
    stub_request(:get, "#{url}/apidoc/v2.json").to_return(status: 200, body: ManageForemanSpecHelpers.apidoc, headers: headers)
  end

  # Stubs an index request; the search is matched exactly when given.
  def stub_index(path, results, search: nil, query: {})
    expected = { 'per_page' => '1000', 'page' => '1' }.merge(query)
    expected['search'] = search if search
    stub_request(:get, "#{URL}/api/#{path}").with(query: hash_including(expected))
                                            .to_return(json('results' => results, 'subtotal' => results.size, 'total' => results.size))
  end

  # Loads a provider class the way the Resource API does.
  def load_provider(type)
    module_name = type.split('_').map(&:capitalize).join
    Puppet::Provider.const_set(module_name, Module.new) unless Puppet::Provider.const_defined?(module_name, false)
    require "puppet/provider/#{type}/#{type}"
    Puppet::Provider.const_get(module_name).const_get(module_name)
  end

  def json(body, status = 200)
    { status: status, body: JSON.generate(body), headers: { 'Content-Type' => 'application/json' } }
  end

  # The JSON body of a request.
  def body_of(request)
    JSON.parse(request.body)
  end
end

RSpec.configure do |config|
  config.include ManageForemanSpecHelpers
  config.after do
    ENV.delete('MANAGE_FOREMAN_CONFIG')
    ENV.delete('MANAGE_FOREMAN_CACHE_DIR')
  end
end

require_relative '../lib/puppet_x/manage_foreman/providers'
require_relative '../lib/puppet_x/manage_foreman/dependencies'
