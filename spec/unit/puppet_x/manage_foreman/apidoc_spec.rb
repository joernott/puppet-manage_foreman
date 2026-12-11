# frozen_string_literal: true

require 'spec_helper'

describe PuppetX::ManageForeman::Apidoc do
  subject(:apidoc) { described_class.new(JSON.parse(ManageForemanSpecHelpers.apidoc)) }

  it 'wraps entity attributes into the nested hash of the action' do
    expect(apidoc.prepare_params('hostgroups', 'create', 'name' => 'web', 'parent_id' => 1)).to eq(
      'hostgroup' => { 'name' => 'web', 'parent_id' => 1 },
    )
  end

  it 'fills nested hashes of plugins like apypie does' do
    # foreman_puppet accepts both, as the Ansible collection sends them
    expect(apidoc.prepare_params('hostgroups', 'create', 'name' => 'web', 'puppetclass_ids' => [2])).to eq(
      'hostgroup' => { 'name' => 'web', 'puppetclass_ids' => [2], 'puppet_attributes' => { 'puppetclass_ids' => [2] } },
    )
  end

  it 'keeps path parameters at the top level' do
    expect(apidoc.prepare_params('os_default_templates', 'create', 'operatingsystem_id' => 3, 'template_kind_id' => 1)).to eq(
      'operatingsystem_id' => 3, 'os_default_template' => { 'template_kind_id' => 1 },
    )
  end

  it 'reports parameters the server does not know' do
    _prepared, unsupported = apidoc.validate_payload('domains', 'create', 'name' => 'x', 'bogus' => 1)
    expect(unsupported.to_a).to eq(['bogus'])
  end

  it 'prefers the most specific route' do
    route = apidoc.find_route('smart_proxies', 'import_puppetclasses', 'id' => 1, 'environment_id' => 2)
    expect(route['path']).to eq('/api/environments/:environment_id/smart_proxies/:id/import_puppetclasses')
    expect(apidoc.find_route('smart_proxies', 'import_puppetclasses', 'id' => 1)['path']).to eq('/api/smart_proxies/:id/import_puppetclasses')
  end

  it 'knows the plugin resources of the test image' do
    expect(%w[environments puppetclasses smart_class_parameters discovery_rules templates webhooks job_templates ansible_roles].reject { |r| apidoc.resource?(r) }).to eq([])
  end

  it 'raises for unknown actions' do
    expect { apidoc.action('domains', 'explode') }.to raise_error(PuppetX::ManageForeman::UnsupportedError)
  end
end
