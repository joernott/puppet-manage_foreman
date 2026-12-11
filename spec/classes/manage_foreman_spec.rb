# frozen_string_literal: true

require 'spec_helper'
require 'yaml'

describe 'manage_foreman' do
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

      context 'with a connection named default' do
        let(:params) { { connections: { 'default' => { 'url' => 'https://x' } } } }

        it { is_expected.to compile.and_raise_error(%r{use the top-level parameters}) }
      end
    end
  end
end
