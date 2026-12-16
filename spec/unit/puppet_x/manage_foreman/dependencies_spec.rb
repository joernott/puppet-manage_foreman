# frozen_string_literal: true

require 'spec_helper'
require 'puppet/resource_api'

describe PuppetX::ManageForeman::Dependencies do
  let(:catalog) { Puppet::Resource::Catalog.new('test', Puppet::Node::Environment.create(:testing, [])) }

  def add(type, title, params = {})
    resource = Puppet::Type.type(type).new(params.merge(title: title))
    catalog.add_resource(resource)
    resource
  end

  # [source, target] titles of the autorequire and autobefore edges
  def edges(resource)
    (resource.autorequire(catalog) + resource.autobefore(catalog)).map { |e| [e.source.ref, e.target.ref] }
  end

  it 'orders host groups after their references and their parent' do
    add(:foremanapi_location, 'Europe')
    add(:foremanapi_location, 'Europe/Berlin')
    add(:foremanapi_operatingsystem, 'Debian 13')
    add(:foremanapi_hostgroup, 'Base')
    child = add(:foremanapi_hostgroup, 'Base/Web', operatingsystem: 'Debian 13', locations: ['Europe/Berlin'])
    expect(edges(child)).to contain_exactly(
      ['Foremanapi_location[Europe/Berlin]', 'Foremanapi_hostgroup[Base/Web]'],
      ['Foremanapi_operatingsystem[Debian 13]', 'Foremanapi_hostgroup[Base/Web]'],
      ['Foremanapi_hostgroup[Base]', 'Foremanapi_hostgroup[Base/Web]'],
    )
  end

  it 'deletes dependent objects first when both are absent' do
    add(:foremanapi_hostgroup, 'Base', ensure: 'absent')
    child = add(:foremanapi_hostgroup, 'Base/Web', ensure: 'absent')
    expect(edges(child)).to eq([['Foremanapi_hostgroup[Base/Web]', 'Foremanapi_hostgroup[Base]']])
  end

  it 'deletes objects before the types they can use when they are absent' do
    proxy = add(:foremanapi_smart_proxy, 'proxy', ensure: 'absent')
    domain = add(:foremanapi_domain, 'example.com', ensure: 'absent')
    subnet = add(:foremanapi_subnet, 'servers', ensure: 'absent')
    expect(edges(subnet)).to contain_exactly(
      ['Foremanapi_subnet[servers]', 'Foremanapi_domain[example.com]'],
      ['Foremanapi_subnet[servers]', 'Foremanapi_smart_proxy[proxy]'],
    )
    expect(edges(domain)).to eq([['Foremanapi_domain[example.com]', 'Foremanapi_smart_proxy[proxy]']])
    expect(edges(proxy)).to eq([])
  end

  it 'has no cycles between the types of absent resources' do
    graph = PuppetX::ManageForeman::Specs.all.keys.to_h { |name| [name, described_class.deletion_targets(name)] }
    visit = lambda do |node, path|
      raise "cycle: #{(path + [node]).join(' -> ')}" if path.include?(node)

      graph.fetch(node, []).each { |next_node| visit.call(next_node, path + [node]) }
    end
    expect { graph.each_key { |node| visit.call(node, []) } }.not_to raise_error
  end

  it 'only links resources of the same connection' do
    add(:foremanapi_operatingsystem, '[other] Debian 13')
    hostgroup = add(:foremanapi_hostgroup, 'Base', operatingsystem: 'Debian 13')
    expect(edges(hostgroup)).to eq([])
  end

  it 'orders external user groups after their LDAP authentication source' do
    add(:foremanapi_auth_source_ldap, 'ldap.example.com')
    group = add(:foremanapi_external_usergroup, 'Admins/foreman-admins', auth_source: 'ldap.example.com')
    expect(edges(group)).to include(['Foremanapi_auth_source_ldap[ldap.example.com]', 'Foremanapi_external_usergroup[Admins/foreman-admins]'])
  end

  it 'rebuilds the PXE menus when templates or settings of its connection change' do
    template = add(:foremanapi_provisioning_template, 'Preseed')
    setting = add(:foremanapi_setting, 'global_PXEGrub2')
    add(:foremanapi_provisioning_template, '[other] Preseed')
    build = add(:foremanapi_build_pxe_default, 'PXE menus')
    # Puppet adds the refresh callback to these edges when it builds the graph.
    edges = build.autosubscribe(catalog).map { |e| [e.source, e.target] }
    expect(edges).to contain_exactly([template, build], [setting, build])
  end

  describe 'associations declared on both sides' do
    it 'follows the side that declares the association' do
      add(:foremanapi_provisioning_template, 'Preseed')
      os = add(:foremanapi_operatingsystem, 'Debian 13', provisioning_templates: ['Preseed'])
      expect(edges(os)).to eq([['Foremanapi_provisioning_template[Preseed]', 'Foremanapi_operatingsystem[Debian 13]']])
    end

    it 'puts the operating system first if both declare it' do
      template = add(:foremanapi_provisioning_template, 'Preseed', operatingsystems: ['Debian 13'])
      os = add(:foremanapi_operatingsystem, 'Debian 13', provisioning_templates: ['Preseed'])
      expect(edges(os)).to eq([])
      expect(edges(template)).to eq([['Foremanapi_operatingsystem[Debian 13]', 'Foremanapi_provisioning_template[Preseed]']])
    end
  end

  it 'orders settings after the objects they name' do
    add(:foremanapi_location, 'Europe/Berlin')
    setting = add(:foremanapi_setting, 'default_location', value: 'Europe/Berlin')
    expect(edges(setting)).to eq([['Foremanapi_location[Europe/Berlin]', 'Foremanapi_setting[default_location]']])
  end

  it 'runs the class import before users of Puppet classes' do
    add(:foremanapi_puppetclasses_import, 'proxy.example.com')
    with_classes = add(:foremanapi_hostgroup, 'A', puppetclasses: ['ntp'])
    without = add(:foremanapi_hostgroup, 'B')
    expect(edges(with_classes)).to eq([['Foremanapi_puppetclasses_import[proxy.example.com]', 'Foremanapi_hostgroup[A]']])
    expect(edges(without)).to eq([])
  end

  it 'orders override values after their smart class parameter' do
    add(:foremanapi_smart_class_parameter, 'ntp::servers', override: true)
    value = add(:foremanapi_override_value, 'ntp::servers fqdn=a.example.com', value: ['x'])
    expect(edges(value)).to eq([['Foremanapi_smart_class_parameter[ntp::servers]', 'Foremanapi_override_value[ntp::servers fqdn=a.example.com]']])
  end

  it 'requires the connection file' do
    file = Puppet::Type.type(:file).new(title: PuppetX::ManageForeman::Config.path, ensure: 'file')
    catalog.add_resource(file)
    domain = add(:foremanapi_domain, 'example.com')
    expect(edges(domain)).to eq([["File[#{PuppetX::ManageForeman::Config.path}]", 'Foremanapi_domain[example.com]']])
  end

  it 'has a target type for every referenced API resource that Puppet manages' do
    PuppetX::ManageForeman::Specs.all.each_key do |name|
      described_class.targets(name).each { |target| expect(PuppetX::ManageForeman::Specs.key?(target)).to be(true) }
    end
  end
end
