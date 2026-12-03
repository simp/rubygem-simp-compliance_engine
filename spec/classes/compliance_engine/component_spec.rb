# frozen_string_literal: true

require 'spec_helper'
require 'compliance_engine'

RSpec.describe ComplianceEngine::Component do
  subject(:component) { described_class.new('key') }

  it 'initializes' do
    expect(component).not_to be_nil
    expect(component).to be_instance_of(described_class)
  end

  it 'does not allow its context to be set directly' do
    expect(component).not_to respond_to(:facts=, :enforcement_tolerance=, :environment_data=)
  end

  it 'reflects a fragment added after the merged data has been read' do
    component.add('file0', { 'a' => [1] })
    expect(component.to_h['a']).to eq([1])
    component.add('file1', { 'a' => [2] })
    expect(component.to_h['a']).to eq([1, 2])
    expect(component.to_a.length).to eq(2)
  end

  it 'replaces all of its context when the cache is invalidated' do
    component.invalidate_cache(ComplianceEngine::Data.new(facts: { 'kernel' => 'Linux' }, enforcement_tolerance: 30))
    component.invalidate_cache(ComplianceEngine::Data.new(facts: { 'kernel' => 'Darwin' }))
    expect(component.facts).to eq({ 'kernel' => 'Darwin' })
    expect(component.enforcement_tolerance).to be_nil
  end

  context 'with data' do
    let(:test_data) do
      {
        'file0' => { 'merge_key' => ['value0'] },
        'file1' => { 'merge_key' => ['value1'], 'confine' => { 'kernel' => ['Linux'] } },
        'file2' => { 'merge_key' => ['value2'], 'confine' => { 'kernel' => ['windows'] } },
        'file3' => { 'merge_key' => ['value3'], 'confine' => { 'module_name' => 'author-module' } },
        'file4' => { 'merge_key' => ['value4'], 'confine' => { 'module_name' => 'author-module', 'module_version' => '>= 1.0.0 < 2.0.0' } },
      }
    end

    before(:each) do
      test_data.each do |key, value|
        component.add(key, value)
      end
    end

    it 'accepts data' do
      expect(component.to_a).to be_a(Array)
      expect(component.to_a.size).to eq test_data.keys.size
    end

    context 'without confinement' do
      it 'returns merged data' do
        expect(component.to_h).to be_a(Hash)
        expect(component.to_h['merge_key']).to eq(test_data.values.map { |v| v['merge_key'] }.flatten)
      end
    end

    context 'with facts' do
      before(:each) do
        component.invalidate_cache
      end

      it 'includes expected values' do
        component.invalidate_cache(ComplianceEngine::Data.new(facts: { 'kernel' => 'Linux' }))
        expect(component.to_h).to be_a(Hash)
        expect(component.to_h['merge_key']).to include('value0')
        expect(component.to_h['merge_key']).to include('value1')
        expect(component.to_h['merge_key']).not_to include('value2')
      end

      it 'excludes expected values' do
        component.invalidate_cache(ComplianceEngine::Data.new(facts: { 'kernel' => 'Darwin' }))
        expect(component.to_h).to be_a(Hash)
        expect(component.to_h['merge_key']).to include('value0')
        expect(component.to_h['merge_key']).not_to include('value1')
        expect(component.to_h['merge_key']).not_to include('value2')
      end
    end

    context 'with environment data' do
      before(:each) do
        component.invalidate_cache
      end

      it 'excludes values based on module name' do
        component.invalidate_cache(ComplianceEngine::Data.new.tap { |data| data.environment_data = { 'unknown_author-other_module' => '1.0.0' } })
        expect(component.to_h).to be_a(Hash)
        expect(component.to_h['merge_key']).to include('value0')
        expect(component.to_h['merge_key']).not_to include('value3')
        expect(component.to_h['merge_key']).not_to include('value4')
      end

      it 'includes a value based on module name' do
        component.invalidate_cache(ComplianceEngine::Data.new.tap { |data| data.environment_data = { 'author-module' => '0.1.0' } })
        expect(component.to_h).to be_a(Hash)
        expect(component.to_h['merge_key']).to include('value0')
        expect(component.to_h['merge_key']).to include('value3')
        expect(component.to_h['merge_key']).not_to include('value4')
      end

      it 'includes a value based on module name and version' do
        component.invalidate_cache(ComplianceEngine::Data.new.tap { |data| data.environment_data = { 'author-module' => '1.1.0' } })
        expect(component.to_h).to be_a(Hash)
        expect(component.to_h['merge_key']).to include('value0')
        expect(component.to_h['merge_key']).to include('value3')
        expect(component.to_h['merge_key']).to include('value4')
      end
    end
  end

  # ---------------------------------------------------------------------------
  # Frozen fragment merging
  #
  # DataLoader deep-freezes all parsed data so that source compliance data is
  # treated as read-only once loaded.  Without the fix, even a single
  # deeply-frozen fragment could trigger a FrozenError in DeepMerge.deep_merge!:
  # when a fragment has a hash-valued setting (e.g. settings => { value => { ... } }),
  # deep_merge! shallow-dups the outer settings hash before merging but leaves the
  # inner value hash as a frozen reference.  Recursing into that frozen inner hash
  # and trying to assign into it raised FrozenError.
  #
  # Component#element deep-copies each fragment via Marshal before passing it to
  # deep_merge! so that all nested hash references are mutable copies.
  # ---------------------------------------------------------------------------
  describe 'merging frozen fragments' do
    let(:deeply_frozen_fragment) do
      # DataLoader.new deep-freezes the entire structure, including the nested
      # 'value' hash inside 'settings'.  This replicates the exact runtime
      # shape of a check fragment loaded from a YAML file.
      data = {
        'settings' => {
          'parameter' => 'some::param',
          'value'     => { 'hash key 1' => 'hash value 1' },
        },
      }
      ComplianceEngine::DataLoader.new(data).data
    end

    it 'merges a deeply-frozen fragment with a nested hash value without raising FrozenError' do
      component.add('file1', deeply_frozen_fragment)
      expect { component.to_h }.not_to raise_error
      expect(component.to_h['settings']['value']).to eq('hash key 1' => 'hash value 1')
    end
  end

  # ---------------------------------------------------------------------------
  # clone/dup isolation
  #
  # Source has all caches pre-computed before copying -- the hardest case,
  # since the cached @element and @fragments objects are included in the
  # shallow copy and must be cleared by initialize_copy.
  # ---------------------------------------------------------------------------
  describe 'clone/dup isolation' do
    let(:source) do
      c = described_class.new('test_key')
      c.add('file_linux', { 'merge_key' => ['value_linux'], 'confine' => { 'kernel' => ['Linux'] } })
      c.add('file_darwin', { 'merge_key' => ['value_darwin'], 'confine' => { 'kernel' => ['Darwin'] } })
      c.add('file_any', { 'merge_key' => ['value_any'] })
      c.to_h # pre-compute @element and @fragments before copying
      c
    end

    shared_examples 'component copy isolation' do |copy_method|
      # rubocop:disable RSpec/IndexedLet
      let(:copy1) { source.public_send(copy_method) }
      let(:copy2) { source.public_send(copy_method) }
      # rubocop:enable RSpec/IndexedLet

      # --- facts isolation ---

      it 'copies have independent facts' do
        copy1.invalidate_cache(ComplianceEngine::Data.new(facts: { 'kernel' => 'Linux' }))
        copy2.invalidate_cache(ComplianceEngine::Data.new(facts: { 'kernel' => 'Darwin' }))
        expect(copy1.facts).to eq({ 'kernel' => 'Linux' })
        expect(copy2.facts).to eq({ 'kernel' => 'Darwin' })
      end

      it 'each copy reflects its own facts independently' do
        # initialize_copy clears the pre-computed @element cache so each copy
        # rebuilds it from its own fragments using its own facts, rather than
        # returning a stale cached element computed with the source's facts.
        copy1.invalidate_cache(ComplianceEngine::Data.new(facts: { 'kernel' => 'Linux' }))
        copy2.invalidate_cache(ComplianceEngine::Data.new(facts: { 'kernel' => 'Darwin' }))
        expect(copy1.to_h['merge_key']).to include('value_linux', 'value_any')
        expect(copy1.to_h['merge_key']).not_to include('value_darwin')
        expect(copy2.to_h['merge_key']).to include('value_darwin', 'value_any')
        expect(copy2.to_h['merge_key']).not_to include('value_linux')
      end

      # --- data isolation ---

      it 'a fragment added to copy1 does not appear in copy2' do
        # initialize_copy dups the inner fragments hash so each copy has an
        # independent store; writes on one copy stay local to that copy.
        copy1.add('file_new', { 'merge_key' => ['value_new'] })
        expect(copy1.to_a.map { |f| f['merge_key'] }.flatten).to include('value_new')
        expect(copy2.to_a.map { |f| f['merge_key'] }.flatten).not_to include('value_new')
      end

      it 'a fragment added to copy1 does not appear in the source' do
        copy1.add('file_new', { 'merge_key' => ['value_new'] })
        expect(copy1.to_a.map { |f| f['merge_key'] }.flatten).to include('value_new')
        expect(source.to_a.map { |f| f['merge_key'] }.flatten).not_to include('value_new')
      end

      it 'shares deeply-frozen fragments with the source instead of copying them' do
        fragment = { 'x' => { 'y' => ['z'].freeze }.freeze }.freeze
        src = described_class.new('frozen_key')
        src.add('file_frozen', fragment)
        copy = src.public_send(copy_method)
        expect(copy.to_a.first).to be(fragment)
        expect(copy.to_h).to eq({ 'x' => { 'y' => ['z'] } })
      end

      it 'deep-copies a frozen fragment that still has a mutable nested value' do
        src = described_class.new('shallow_frozen_key')
        src.add('file_shallow', { 'x' => { 'y' => 1 } }.freeze)
        copy = src.public_send(copy_method)
        copy.to_a.first['x']['y'] = 2
        expect(src.to_a.first['x']['y']).to eq(1)
      end

      it 'does not allow a shared fragment to be mutated through a copy' do
        src = described_class.new('frozen_key')
        src.add('file_frozen', { 'x' => { 'y' => ['z'].freeze }.freeze }.freeze)
        copy = src.public_send(copy_method)
        expect { copy.to_a.first['x']['y'] << 'new' }.to raise_error(FrozenError)
        expect { copy.to_a.first['new'] = 1 }.to raise_error(FrozenError)
      end

      it 'deep-copies a frozen fragment holding a frozen Set with a mutable member' do
        require 'set'
        src = described_class.new('set_key')
        src.add('file_set', { 'x' => Set[['a']].freeze }.freeze)
        copy = src.public_send(copy_method)
        copy.to_a.first['x'].first << 'b'
        expect(src.to_a.first['x'].first).to eq(['a'])
      end

      it 'deep-copies a frozen fragment holding a frozen Struct with a mutable member' do
        src = described_class.new('struct_key')
        stub_const('FragmentStruct', Struct.new(:list))
        src.add('file_struct', { 'x' => FragmentStruct.new(['a']).freeze }.freeze)
        copy = src.public_send(copy_method)
        copy.to_a.first['x'].list << 'b'
        expect(src.to_a.first['x'].list).to eq(['a'])
      end

      it 'deep-copies a frozen fragment that has a mutable default value' do
        src = described_class.new('default_key')
        # The shared mutable default is the hazard under test.
        src.add('file_default', Hash.new([]).freeze) # rubocop:disable Lint/SharedMutableDefault
        copy = src.public_send(copy_method)
        copy.to_a.first['missing'] << 'x'
        expect(src.to_a.first['missing']).to eq([])
      end

      it 'deep-copies a frozen fragment holding a Hash subclass with mutable state' do
        stub_const('FragmentHash', Class.new(Hash) { attr_accessor :extra })
        nested = FragmentHash.new
        nested.extra = ['a']
        src = described_class.new('subclass_key')
        src.add('file_subclass', { 'x' => nested.freeze }.freeze)
        copy = src.public_send(copy_method)
        copy.to_a.first['x'].extra << 'b'
        expect(src.to_a.first['x'].extra).to eq(['a'])
      end

      it 'shares a deeply-frozen fragment that refers back to itself' do
        inner = []
        fragment = { 'x' => inner }
        inner << fragment
        inner.freeze
        fragment.freeze
        src = described_class.new('cyclic_key')
        src.add('file_cyclic', fragment)
        copy = src.public_send(copy_method)
        expect(copy.to_a.first).to be(fragment)
      end

      it 'mutating a nested value in a copy fragment does not affect the source' do
        # initialize_copy must deep-copy each fragment payload so that nested
        # mutable structures in the copy are independent from those in the source.
        src = described_class.new('nested_key')
        src.add('file_nested', { 'x' => { 'y' => 1 } })
        copy = src.public_send(copy_method)
        copy.to_a.first['x']['y'] = 2
        expect(src.to_a.first['x']['y']).to eq(1)
      end

      # --- source context inheritance ---

      it 'copy starts with source facts and can diverge independently' do
        # Build a component that has Linux facts already set and cached,
        # simulating the case where the source has pre-existing context.
        src = described_class.new('inherit_key')
        src.add('file_linux', { 'merge_key' => ['value_linux'], 'confine' => { 'kernel' => ['Linux'] } })
        src.add('file_darwin', { 'merge_key' => ['value_darwin'], 'confine' => { 'kernel' => ['Darwin'] } })
        src.add('file_any', { 'merge_key' => ['value_any'] })
        src.invalidate_cache(ComplianceEngine::Data.new(facts: { 'kernel' => 'Linux' }))
        src.to_h # pre-compute with Linux facts

        copy = src.public_send(copy_method)

        # Copy inherits Linux facts and renders them correctly.
        expect(copy.facts).to eq({ 'kernel' => 'Linux' })
        expect(copy.to_h['merge_key']).to include('value_linux', 'value_any')
        expect(copy.to_h['merge_key']).not_to include('value_darwin')

        # Diverge: Component#invalidate_cache with no argument clears context
        # variables (setting them to nil) as well as caches.
        copy.invalidate_cache
        expect(copy.to_h['merge_key']).to include('value_linux', 'value_darwin', 'value_any')

        # Source is unchanged.
        expect(src.facts).to eq({ 'kernel' => 'Linux' })
        expect(src.to_h['merge_key']).not_to include('value_darwin')
      end
    end

    describe '#clone isolation' do
      it_behaves_like 'component copy isolation', :clone
    end

    describe '#dup isolation' do
      it_behaves_like 'component copy isolation', :dup
    end
  end
end
