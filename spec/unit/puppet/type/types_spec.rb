# frozen_string_literal: true

require 'spec_helper'
require 'puppet/resource_api'
load File.expand_path('../../../../scripts/generate_types.rb', __dir__)

describe 'foremanapi types' do
  specs = PuppetX::ManageForeman::Specs.all

  it 'are generated from the current specs (run scripts/generate_types.rb)' do
    root = File.expand_path('../../../..', __dir__)
    stale = TypeGenerator.files.reject { |path, content| File.exist?(File.join(root, path)) && File.read(File.join(root, path)) == content }
    expect(stale.keys).to eq([])
  end

  specs.each do |type_name, spec|
    describe type_name.to_s do
      let(:type) { Puppet::Type.type(type_name) }
      let(:identity) { spec[:identity] || [:name] }

      it 'is registered' do
        expect(type).not_to be_nil
      end

      it 'has a provider class' do
        expect(load_provider(type_name.to_s).ancestors).to include(PuppetX::ManageForeman::EntityProvider)
      end

      if (spec[:identity] || [:name]) == [:name]
        it 'uses the connection "default" for plain titles' do
          resource = type.new(title: 'x/y z')
          expect(resource[:name]).to eq('x/y z')
          expect(resource[:connection]).to eq('default')
        end

        it 'takes the connection from a [connection] prefix' do
          resource = type.new(title: '[other] x')
          expect(resource[:name]).to eq('x')
          expect(resource[:connection]).to eq('other')
        end
      end

      it 'has no ensure unless objects can be created and deleted' do
        expect(type.validattr?(:ensure)).to eq((spec[:kind] || :entity) == :entity)
      end
    end
  end

  describe 'composite titles' do
    {
      foremanapi_os_default_template: ['Debian 13/provision', { operatingsystem: 'Debian 13', template_kind: 'provision' }],
      foremanapi_external_usergroup: ['admins/cn=admins', { usergroup: 'admins', name: 'cn=admins' }],
      foremanapi_smart_class_parameter: ['profile::ntp::servers', { puppetclass: 'profile::ntp', parameter: 'servers' }],
      foremanapi_smart_class_parameter_override_value: [
        '[other] profile::ntp::servers hostgroup=Base/Debian 13',
        { puppetclass: 'profile::ntp', parameter: 'servers', match: 'hostgroup=Base/Debian 13', connection: 'other' },
      ],
      foremanapi_bookmark: ['hosts/Debian hosts', { controller: 'hosts', name: 'Debian hosts' }],
      foremanapi_compute_attribute: ['2-Medium/libvirt01', { compute_profile: '2-Medium', compute_resource: 'libvirt01' }],
    }.each do |type_name, (title, namevars)|
      it "parses '#{title}' for #{type_name}" do
        resource = Puppet::Type.type(type_name).new(title: title)
        expected = { connection: 'default' }.merge(namevars)
        expect(expected.keys.to_h { |k| [k, resource[k]] }).to eq(expected)
      end
    end
  end

  describe 'titles of resources converted from the catalog' do
    {
      'foremanapi_external_usergroup' => 'admins/cn=admins',
      'foremanapi_domain' => '[second] example.com',
      'foremanapi_os_default_template' => 'Debian 13/provision',
      'foremanapi_snapshot' => '[second] web01.example.com/before upgrade',
    }.each do |type_name, title|
      it "keeps '#{title}' for #{type_name}" do
        expect(Puppet::Resource.new(type_name, title).to_ral.title).to eq(title)
      end
    end
  end

  it 'rejects attribute values of the wrong type' do
    expect do
      Puppet::Type.type(:foremanapi_subnet).new(title: 's', cidr: 'twenty-four')
    end.to raise_error(Puppet::ResourceError)
  end

  it 'adds a refresh method to refresh-only types' do
    expect(Puppet::Type.type(:foremanapi_job_invocation).instance_method(:refresh)).not_to be_nil
  end
end
