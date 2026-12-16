# frozen_string_literal: true

require 'spec_helper'
require 'puppet/resource_api'

describe 'foremanapi providers' do
  let(:context) { instance_double(Puppet::ResourceApi::BaseContext, debug: nil, warning: nil, info: nil, notice: nil) }

  before do
    use_connections
    stub_foreman
  end

  describe 'foremanapi_domain (generic entity)' do
    let(:provider) { load_provider('foremanapi_domain').new }
    let(:name) { { name: 'example.com', connection: 'default' } }
    let(:domain) do
      {
        'id' => 5, 'name' => 'example.com', 'fullname' => 'Example', 'dns_id' => 3,
        'parameters' => [{ 'name' => 'a', 'value' => '1', 'parameter_type' => 'string' }],
        'organizations' => [{ 'id' => 1, 'name' => 'Org' }],
        'locations' => [{ 'id' => 2, 'name' => 'Berlin', 'title' => 'Europe/Berlin' }],
      }
    end

    it 'returns nothing for missing objects' do
      stub_index('domains', [], search: 'name = "example.com"')
      expect(provider.get(context, [name])).to eq([])
    end

    it 'reads objects with the names of referenced objects' do
      stub_index('domains', [{ 'id' => 5, 'name' => 'example.com' }], search: 'name = "example.com"')
      stub_request(:get, "#{ManageForemanSpecHelpers::URL}/api/domains/5").to_return(json(domain))
      stub_request(:get, "#{ManageForemanSpecHelpers::URL}/api/smart_proxies/3").to_return(json('id' => 3, 'name' => 'proxy.example.com'))
      expect(provider.get(context, [name])).to eq(
        [{
          ensure: 'present', connection: 'default', name: 'example.com', title: '[default] example.com',
          fullname: 'Example', dns: 'proxy.example.com',
          parameters: [{ 'name' => 'a', 'value' => '1', 'parameter_type' => 'string' }],
          organizations: ['Org'], locations: ['Europe/Berlin'],
        }],
      )
    end

    it 'creates objects with resolved ids' do
      stub_index('organizations', [{ 'id' => 1, 'name' => 'Org' }], search: 'name = "Org"')
      create = stub_request(:post, "#{ManageForemanSpecHelpers::URL}/api/domains").to_return(json('id' => 6))
      stub_request(:get, "#{ManageForemanSpecHelpers::URL}/api/domains/6").to_return(json('id' => 6, 'organizations' => [{ 'id' => 1, 'name' => 'Org' }]))
      provider.create(context, name, name.merge(ensure: 'present', fullname: 'Example', organizations: ['Org'],
                                                parameters: [{ 'name' => 'p', 'value' => [1, 2], 'parameter_type' => 'array' }]))
      expect(create.with do |req|
        body_of(req) == { 'domain' => {
          'name' => 'example.com', 'fullname' => 'Example', 'organization_ids' => [1],
          'domain_parameters_attributes' => [{ 'name' => 'p', 'value' => '[1,2]', 'parameter_type' => 'array' }],
        } }
      end).to have_been_requested
    end

    it 'fails for unknown references' do
      stub_index('organizations', [], search: 'name = "Nope"')
      expect do
        provider.create(context, name, name.merge(ensure: 'present', organizations: ['Nope']))
      end.to raise_error(PuppetX::ManageForeman::NotFoundError, %r{organization 'Nope' not found})
    end

    it 'only sends changed attributes' do
      stub_index('domains', [{ 'id' => 5, 'name' => 'example.com' }], search: 'name = "example.com"')
      stub_request(:get, "#{ManageForemanSpecHelpers::URL}/api/domains/5").to_return(json(domain.merge('dns_id' => nil)))
      update = stub_request(:put, "#{ManageForemanSpecHelpers::URL}/api/domains/5")
               .with(body: { 'domain' => { 'fullname' => 'New' } }).to_return(json('id' => 5))
      provider.get(context, [name])
      provider.update(context, name, name.merge(ensure: 'present', fullname: 'New', organizations: ['Org']))
      expect(update).to have_been_requested
    end

    it 'deletes objects' do
      stub_index('domains', [{ 'id' => 5, 'name' => 'example.com' }], search: 'name = "example.com"')
      stub_request(:get, "#{ManageForemanSpecHelpers::URL}/api/domains/5").to_return(json(domain.merge('dns_id' => nil)))
      delete = stub_request(:delete, "#{ManageForemanSpecHelpers::URL}/api/domains/5").to_return(json('id' => 5))
      provider.delete(context, name)
      expect(delete).to have_been_requested
    end

    it 'compares parameters by the keys given' do
      is = { parameters: [{ 'name' => 'a', 'value' => '1', 'parameter_type' => 'string', 'hidden_value' => false }] }
      expect(provider.insync?(context, name, :parameters, is, { parameters: [{ 'name' => 'a', 'value' => 1 }] })).to be(true)
    end
  end

  describe 'foremanapi_hostgroup' do
    let(:provider) { load_provider('foremanapi_hostgroup').new }

    it 'creates nested groups below their parent' do
      stub_index('hostgroups', [{ 'id' => 7, 'title' => 'Base', 'name' => 'Base' }], search: 'title = "Base"')
      create = stub_request(:post, "#{ManageForemanSpecHelpers::URL}/api/hostgroups")
               .with(body: { 'hostgroup' => { 'name' => 'Web', 'parent_id' => 7, 'description' => 'x' } })
               .to_return(json('id' => 8))
      name = { name: 'Base/Web', connection: 'default' }
      provider.create(context, name, name.merge(ensure: 'present', description: 'x'))
      expect(create).to have_been_requested
    end

    it 'sends secrets along with other changes only' do
      stub_index('hostgroups', [{ 'id' => 8, 'title' => 'Web', 'name' => 'Web' }], search: 'title = "Web"')
      stub_request(:get, "#{ManageForemanSpecHelpers::URL}/api/hostgroups/8").with(query: hash_including({}))
                                                                             .to_return(json('id' => 8, 'name' => 'Web', 'title' => 'Web', 'description' => 'x'))
      update = stub_request(:put, "#{ManageForemanSpecHelpers::URL}/api/hostgroups/8").to_return(json('id' => 8))
      name = { name: 'Web', connection: 'default' }
      secret = Puppet::Pops::Types::PSensitiveType::Sensitive.new('pw')
      provider.update(context, name, name.merge(ensure: 'present', description: 'x', root_pass: secret))
      expect(update).not_to have_been_requested
      provider.update(context, name, name.merge(ensure: 'present', description: 'y', root_pass: secret))
      expect(update.with(body: { 'hostgroup' => { 'description' => 'y', 'root_pass' => 'pw' } })).to have_been_requested
    end
  end

  describe 'foremanapi_operatingsystem' do
    let(:provider) { load_provider('foremanapi_operatingsystem').new }

    it 'stores the title as description' do
      stub_index('architectures', [{ 'id' => 1, 'name' => 'x86_64' }], search: 'name = "x86_64"')
      create = stub_request(:post, "#{ManageForemanSpecHelpers::URL}/api/operatingsystems")
               .with(body: { 'operatingsystem' => { 'description' => 'Debian 13', 'name' => 'Debian', 'major' => '13', 'family' => 'Debian', 'architecture_ids' => [1] } })
               .to_return(json('id' => 3))
      stub_request(:get, "#{ManageForemanSpecHelpers::URL}/api/operatingsystems/3").to_return(json('id' => 3, 'architectures' => [{ 'id' => 1 }]))
      name = { name: 'Debian 13', connection: 'default' }
      provider.create(context, name, name.merge(ensure: 'present', os_name: 'Debian', major: '13', family: 'Debian', architectures: ['x86_64']))
      expect(create).to have_been_requested
    end

    it 'removes associations that Foreman adds to new objects' do
      stub_index('provisioning_templates', [{ 'id' => 4, 'name' => 'Mine' }], search: 'name = "Mine"')
      stub_request(:post, "#{ManageForemanSpecHelpers::URL}/api/operatingsystems").to_return(json('id' => 3))
      stub_request(:get, "#{ManageForemanSpecHelpers::URL}/api/operatingsystems/3")
        .to_return(json('id' => 3, 'provisioning_templates' => [{ 'id' => 4 }, { 'id' => 9 }]))
      fix = stub_request(:put, "#{ManageForemanSpecHelpers::URL}/api/operatingsystems/3")
            .with(body: { 'operatingsystem' => { 'provisioning_template_ids' => [4] } }).to_return(json('id' => 3))
      name = { name: 'Debian 13', connection: 'default' }
      provider.create(context, name, name.merge(ensure: 'present', provisioning_templates: ['Mine']))
      expect(fix).to have_been_requested
    end

    it 'skips associated objects that do not exist yet' do
      stub_index('provisioning_templates', [], search: 'name = "Later"')
      create = stub_request(:post, "#{ManageForemanSpecHelpers::URL}/api/operatingsystems").to_return(json('id' => 3))
      stub_request(:get, "#{ManageForemanSpecHelpers::URL}/api/operatingsystems/3").to_return(json('id' => 3, 'provisioning_templates' => []))
      name = { name: 'Debian 13', connection: 'default' }
      allow(context).to receive(:warning)
      provider.create(context, name, name.merge(ensure: 'present', provisioning_templates: ['Later']))
      expect(create.with(body: { 'operatingsystem' => { 'description' => 'Debian 13', 'provisioning_template_ids' => [] } })).to have_been_requested
      expect(context).to have_received(:warning).with(%r{'Later' does not exist \(yet\)})
    end
  end

  describe 'foremanapi_auth_source_ldap' do
    let(:provider) { load_provider('foremanapi_auth_source_ldap').new }
    let(:name) { { name: 'ldap.example.com', connection: 'default' } }

    it 'does not compare attributes the Foreman version does not know' do
      # The apidoc of the tests is that of Foreman 3.19, which has no cacert (new in 5.0).
      expect(provider.insync?(context, name, :cacert, {}, name.merge(cacert: "-----BEGIN CERTIFICATE-----\n"))).to be(true)
      expect(provider.insync?(context, name, :host, { host: 'a' }, name.merge(host: 'b'))).to be_nil
    end
  end

  describe 'foremanapi_hostgroup references the server does not know' do
    let(:provider) { load_provider('foremanapi_hostgroup').new }
    let(:name) { { name: 'Base', connection: 'default' } }

    it 'does not compare them' do
      # The apidoc of the tests has no foreman_openscap.
      expect(provider.insync?(context, name, :openscap_proxy, {}, name.merge(openscap_proxy: 'proxy.example.com'))).to be(true)
      expect(provider.insync?(context, name, :domain, { domain: 'a.example.com' }, name.merge(domain: 'b.example.com'))).to be_nil
    end
  end

  describe 'foremanapi_provisioning_template' do
    let(:provider) { load_provider('foremanapi_provisioning_template').new }
    let(:name) { { name: 'Example', connection: 'default' } }
    let(:url) { "#{ManageForemanSpecHelpers::URL}/api/provisioning_templates" }

    before do
      stub_request(:get, "#{url}/9").to_return(json('id' => 9, 'name' => 'Example'))
    end

    it 'creates snippets without a template kind' do
      create = stub_request(:post, url).with(body: { 'provisioning_template' => { 'name' => 'Example', 'template' => 'x', 'snippet' => true } })
                                       .to_return(json('id' => 9))
      provider.create(context, name, name.merge(ensure: 'present', template: 'x', snippet: true))
      expect(create).to have_been_requested
    end

    it 'takes the kind of a new template from its metadata header' do
      stub_index('template_kinds', [{ 'id' => 4, 'name' => 'provision' }], search: 'name = "provision"')
      template = "<%#\nkind: provision\n%>\nx"
      create = stub_request(:post, url).with(body: { 'provisioning_template' => { 'name' => 'Example', 'template' => template, 'template_kind_id' => 4 } })
                                       .to_return(json('id' => 9))
      provider.create(context, name, name.merge(ensure: 'present', template: template))
      expect(create).to have_been_requested
    end

    it 'creates a snippet from a metadata header' do
      template = "<%#\nkind: snippet\n%>\nx"
      create = stub_request(:post, url).with(body: { 'provisioning_template' => { 'name' => 'Example', 'template' => template, 'snippet' => true } })
                                       .to_return(json('id' => 9))
      provider.create(context, name, name.merge(ensure: 'present', template: template))
      expect(create).to have_been_requested
    end
  end

  describe 'foremanapi_setting' do
    let(:provider) { load_provider('foremanapi_setting').new }
    let(:name) { { name: 'entries_per_page', connection: 'default' } }

    before do
      stub_index('settings', [{ 'id' => 'entries_per_page', 'name' => 'entries_per_page', 'value' => 20, 'settings_type' => 'integer' }],
                 search: 'name = "entries_per_page"')
      stub_request(:get, "#{ManageForemanSpecHelpers::URL}/api/settings/entries_per_page")
        .to_return(json('id' => 'entries_per_page', 'name' => 'entries_per_page', 'value' => 20, 'settings_type' => 'integer'))
    end

    it 'has no ensure' do
      expect(provider.get(context, [name])).to eq([{ connection: 'default', name: 'entries_per_page', title: '[default] entries_per_page', value: 20, settings_type: 'integer' }])
    end

    it 'compares values as text of the setting type' do
      expect(provider.insync?(context, name, :value, { value: 20, settings_type: 'integer' }, { value: '20' })).to be(true)
    end

    it 'sets an encrypted setting while it is empty and leaves it alone afterwards' do
      # Foreman shows encrypted settings like root_pass as *****.
      expect(provider.insync?(context, name, :value, { value: '*****', settings_type: 'string' }, { value: '$5$salt$hash' })).to be(true)
      expect(provider.insync?(context, name, :value, { value: '', settings_type: 'string' }, { value: '$5$salt$hash' })).to be(false)
    end

    it 'updates the value' do
      allow(context).to receive(:updating).with(name).and_yield
      update = stub_request(:put, "#{ManageForemanSpecHelpers::URL}/api/settings/entries_per_page")
               .with(body: { 'setting' => { 'value' => '50' } }).to_return(json('id' => 'entries_per_page'))
      provider.set(context, name => { is: name.merge(value: 20, settings_type: 'integer'), should: name.merge(value: 50) })
      expect(update).to have_been_requested
    end

    it 'names a missing setting instead of updating it' do
      stub_index('settings', [], search: 'name = "puppetdb_enabled"')
      missing = { name: 'puppetdb_enabled', connection: 'default' }
      allow(context).to receive(:updating).with(missing).and_yield
      expect { provider.set(context, missing => { is: missing, should: missing.merge(value: true) }) }
        .to raise_error(PuppetX::ManageForeman::NotFoundError, %r{'\[default\] puppetdb_enabled' does not exist.*plugin})
    end
  end

  describe 'foremanapi_build_pxe_default' do
    let(:provider) { load_provider('foremanapi_build_pxe_default').new }

    it 'builds the PXE menus when refreshed' do
      build = stub_request(:post, "#{ManageForemanSpecHelpers::URL}/api/provisioning_templates/build_pxe_default")
              .to_return(json('message' => 'PXE files built'))
      provider.refresh(context, { name: 'PXE menus', connection: 'default' }, {})
      expect(build).to have_been_requested
      expect(context).to have_received(:notice).with('PXE files built')
    end
  end
end
