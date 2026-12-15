# frozen_string_literal: true

require 'spec_helper'
require 'yaml'
require 'puppet_x/manage_foreman/specs'

describe 'manage_foreman' do
  it 'wraps all secret attributes of the types in config' do
    manifest = File.read(File.expand_path('../../manifests/init.pp', __dir__))
    listed = manifest[%r{\$secrets = \[([^\]]*)\]}, 1].scan(%r{'([a-z_]+)'})
    secrets = PuppetX::ManageForeman::Specs.all.values.flat_map do |spec|
      spec[:attributes].select { |_, attribute| attribute[:secret] }.keys.map(&:to_s)
    end
    expect(listed.flatten.sort).to eq(secrets.uniq.sort)
  end

  on_supported_os.each do |os, os_facts|
    context "on #{os}" do
      let(:facts) { os_facts }
      let(:config_file) { '/etc/puppetlabs/manage_foreman/connections.yaml' }
      let(:written_config) do
        content = catalogue.resource('File', config_file)[:content]
        content = content.unwrap if content.respond_to?(:unwrap)
        YAML.safe_load(content)
      end

      context 'with defaults' do
        it { is_expected.to compile.with_all_deps }
        it { is_expected.to contain_file('/etc/puppetlabs/manage_foreman').with(ensure: 'directory', mode: '0700') }
        it { is_expected.to contain_file(config_file).with(ensure: 'file', owner: 'root', mode: '0600') }

        it 'points the default connection at the local node' do
          expect(written_config['connections']['default']).to eq(
            'url' => "https://#{facts[:networking]['fqdn']}",
            'ca_file' => '/etc/puppetlabs/puppet/ssl/certs/ca.pem',
            'verify_tls' => true, 'timeout' => 60, 'retries' => 3, 'task_timeout' => 600
          )
        end
      end

      context 'with credentials and extra connections' do
        let(:params) do
          {
            username: 'admin',
            password: sensitive('s3cret'),
            connections: { 'other' => { 'url' => 'https://other.example.com', 'username' => 'api', 'password' => sensitive('pw2') } },
          }
        end

        it 'writes unwrapped passwords for all connections' do
          expect(written_config['connections']['default']).to include('username' => 'admin', 'password' => 's3cret')
          expect(written_config['connections']['other']).to eq('url' => 'https://other.example.com', 'username' => 'api', 'password' => 'pw2')
        end
      end

      context 'with the system CA certificates' do
        let(:params) { { ca_file: 'system' } }

        it 'writes no ca_file' do
          expect(written_config['connections']['default']).not_to have_key('ca_file')
        end
      end

      context 'with Foreman objects in config' do
        let(:params) do
          {
            config: {
              'organization' => { 'Example Org' => { 'description' => 'Example' } },
              'auth_source_ldap' => { 'ldap.example.com' => { 'host' => 'ldap.example.com', 'account_password' => 'bind' } },
              'setting' => { 'entries_per_page' => { 'value' => 50 } },
            },
          }
        end

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to contain_foremanapi_organization('Example Org').with(description: 'Example') }
        it { is_expected.to contain_foremanapi_setting('entries_per_page').with(value: 50) }

        it 'wraps passwords as Sensitive' do
          resource = catalogue.resource('Foremanapi_auth_source_ldap', 'ldap.example.com')
          expect(resource.sensitive_parameters).to include(:account_password)
          expect(resource[:account_password]).to eq('bind')
        end
      end

      context 'with a config key that is no type' do
        let(:params) { { config: { 'no_such_type' => { 'x' => {} } } } }

        it { is_expected.to compile.and_raise_error(%r{foremanapi_no_such_type}i) }
      end

      context 'with a connection named default' do
        let(:params) { { connections: { 'default' => { 'url' => 'https://x' } } } }

        it { is_expected.to compile.and_raise_error(%r{use the top-level parameters}) }
      end
    end
  end
end
