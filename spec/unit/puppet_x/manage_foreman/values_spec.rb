# frozen_string_literal: true

require 'spec_helper'

describe PuppetX::ManageForeman::Values do
  describe '.parameter_value_to_s' do
    it 'stores arrays and hashes as JSON with sorted keys' do
      expect(described_class.parameter_value_to_s({ 'b' => 1, 'a' => [2] }, 'hash')).to eq('{"a":[2],"b":1}')
      expect(described_class.parameter_value_to_s('["x", "y"]', 'array')).to eq('["x","y"]')
    end

    it 'keeps YAML text and converts scalars to strings' do
      expect(described_class.parameter_value_to_s("a: 1\n", 'yaml')).to eq("a: 1\n")
      expect(described_class.parameter_value_to_s(true, 'boolean')).to eq('true')
      expect(described_class.parameter_value_to_s(5, 'integer')).to eq('5')
      expect(described_class.parameter_value_to_s(nil, 'string')).to eq('')
    end
  end

  describe '.parameters' do
    it 'normalizes and sorts parameter lists' do
      list = [{ name: 'b', value: [1], parameter_type: 'array' }, { 'name' => 'a', 'value' => 1, 'hidden_value?' => false }]
      expect(described_class.parameters(list)).to eq(
        [
          { 'name' => 'a', 'value' => '1', 'parameter_type' => 'string', 'hidden_value' => false },
          { 'name' => 'b', 'value' => '[1]', 'parameter_type' => 'array' },
        ],
      )
    end
  end

  describe '.parameters_insync?' do
    let(:current) { [{ 'name' => 'a', 'value' => 'x', 'parameter_type' => 'string', 'hidden_value?' => false }] }

    it 'compares only the keys given' do
      expect(described_class.parameters_insync?([{ 'name' => 'a', 'value' => 'x' }], current)).to be(true)
      expect(described_class.parameters_insync?([{ 'name' => 'a', 'value' => 'y' }], current)).to be(false)
    end

    it 'treats the list as complete' do
      expect(described_class.parameters_insync?([], current)).to be(false)
    end
  end

  describe '.template_metadata' do
    it 'reads the metadata header' do
      template = "<%#\nkind: provision\nname: Test\noses:\n- Debian\n%>\nbody"
      expect(described_class.template_metadata(template)).to eq('kind' => 'provision', 'name' => 'Test', 'oses' => ['Debian'])
    end

    it 'returns an empty hash without a header' do
      expect(described_class.template_metadata('plain')).to eq({})
    end
  end

  it 'normalizes template text' do
    expect(described_class.text("a\r\nb  \n\n")).to eq("a\nb")
  end

  it 'singularizes API resource names' do
    expect(%w[media ptables auth_sources smart_proxies addresses].map { |w| described_class.singular(w) }).to eq(%w[medium ptable auth_source smart_proxy address])
  end

  it 'sorts keys and keeps false values' do
    expect(described_class.sort_keys({ b: false, a: { 'd' => nil, 'c' => 1 } }).to_a).to eq([['a', { 'c' => 1, 'd' => nil }], ['b', false]])
  end
end
