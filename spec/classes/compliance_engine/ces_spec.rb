# frozen_string_literal: true

require 'spec_helper'
require 'compliance_engine'
require 'compliance_engine/data_loader'

RSpec.describe ComplianceEngine::Ces do
  subject(:ces) { described_class.new(ComplianceEngine::Data.new) }

  it 'initializes' do
    expect(ces).not_to be_nil
    expect(ces).to be_instance_of(described_class)
  end

  # ---------------------------------------------------------------------------
  # Hash-like methods returning Collections (issue #37)
  # ---------------------------------------------------------------------------
  describe 'Hash-like methods that return Collections' do
    subject(:ces) { described_class.new(ComplianceEngine::Data.new(ComplianceEngine::DataLoader.new(compliance_data))) }

    let(:compliance_data) do
      {
        'version' => '2.0.0',
        'ce' => {
          'ce_one' => { 'title' => 'CE One' },
          'ce_two' => { 'title' => 'CE Two' },
          'ce_three' => { 'title' => 'CE Three' },
        },
      }
    end

    describe '#select' do
      it 'returns a Collection of the same type' do
        result = ces.select { |k, _| k == 'ce_one' } # rubocop:disable Style/HashSlice
        expect(result).to be_instance_of(described_class)
      end

      it 'contains only the selected keys' do
        result = ces.select { |k, _| k == 'ce_one' } # rubocop:disable Style/HashSlice
        expect(result.keys).to eq(['ce_one'])
      end

      it 'does not modify the original collection' do
        ces.select { |k, _| k == 'ce_one' } # rubocop:disable Style/HashSlice
        expect(ces.keys).to contain_exactly('ce_one', 'ce_two', 'ce_three')
      end

      it 'calls the block with the components of the original collection' do
        seen = {}
        ces.select { |k, v| seen[k] = v }
        expect(seen.keys).to contain_exactly('ce_one', 'ce_two', 'ce_three')
        seen.each { |k, v| expect(v).to be(ces[k]) }
      end

      it 'returns independent copies of the selected components' do
        result = ces.select { |k, _| k == 'ce_one' } # rubocop:disable Style/HashSlice
        expect(result['ce_one']).not_to be(ces['ce_one'])
        expect(result['ce_one'].to_h).to eq(ces['ce_one'].to_h)
        result['ce_one'].add('new_file', { 'title' => 'Changed' })
        expect(ces['ce_one'].title).to eq('CE One')
      end

      it 'copies only the selected components' do
        ces.each_value { |ce| allow(ce).to receive(:dup).and_call_original }
        ces.select { |k, _| k == 'ce_one' } # rubocop:disable Style/HashSlice
        expect(ces['ce_one']).to have_received(:dup).once
        expect(ces['ce_two']).not_to have_received(:dup)
        expect(ces['ce_three']).not_to have_received(:dup)
      end

      it 'keeps the context of the original collection' do
        data = ComplianceEngine::Data.new(ComplianceEngine::DataLoader.new(compliance_data), facts: { 'kernel' => 'Linux' }, enforcement_tolerance: 30)
        result = data.ces.select { |k, _| k == 'ce_one' } # rubocop:disable Style/HashSlice
        expect(result.facts).to eq({ 'kernel' => 'Linux' })
        expect(result.enforcement_tolerance).to eq(30)
        expect(result['ce_one'].facts).to eq({ 'kernel' => 'Linux' })
      end
    end

    describe '#reject' do
      it 'returns a Collection of the same type' do
        result = ces.reject { |k, _| k == 'ce_one' }
        expect(result).to be_instance_of(described_class)
      end

      it 'excludes the rejected keys' do
        result = ces.reject { |k, _| k == 'ce_one' }
        expect(result.keys).to contain_exactly('ce_two', 'ce_three')
      end

      it 'calls the block with the components of the original collection' do
        seen = {}
        ces.reject do |k, v|
          seen[k] = v
          false
        end
        expect(seen.keys).to contain_exactly('ce_one', 'ce_two', 'ce_three')
        seen.each { |k, v| expect(v).to be(ces[k]) }
      end

      it 'returns independent copies of the components it keeps' do
        result = ces.reject { |k, _| k == 'ce_one' }
        expect(result['ce_two']).not_to be(ces['ce_two'])
        expect(result['ce_two'].to_h).to eq(ces['ce_two'].to_h)
      end

      it 'does not modify the original collection' do
        ces.reject { |k, _| k == 'ce_one' }
        expect(ces.keys).to contain_exactly('ce_one', 'ce_two', 'ce_three')
      end
    end

    describe '#transform_values' do
      it 'returns a Hash' do
        result = ces.transform_values(&:title)
        expect(result).to be_instance_of(Hash)
      end

      it 'maps each component to its transformed value' do
        result = ces.transform_values(&:title)
        expect(result).to eq('ce_one' => 'CE One', 'ce_two' => 'CE Two', 'ce_three' => 'CE Three')
      end
    end
  end

  # ---------------------------------------------------------------------------
  # Enumerable interface: Collection defines #each, so it mixes in Enumerable
  # ---------------------------------------------------------------------------
  describe 'Enumerable interface' do
    subject(:ces) { described_class.new(ComplianceEngine::Data.new(ComplianceEngine::DataLoader.new(compliance_data))) }

    let(:compliance_data) do
      {
        'version' => '2.0.0',
        'ce' => {
          'ce_one' => { 'title' => 'CE One' },
          'ce_two' => { 'title' => 'CE Two' },
        },
      }
    end

    it 'is Enumerable' do
      expect(ces).to be_a(Enumerable)
    end

    # Regression: Ces defined #each but did not include Enumerable, so
    # #each_with_object (and the rest of Enumerable) raised NoMethodError.
    it 'supports #each_with_object over [name, component] pairs' do
      index = ces.each_with_object({}) { |(name, ce), acc| acc[ce.title] = name }
      expect(index).to eq('CE One' => 'ce_one', 'CE Two' => 'ce_two')
    end

    it 'supports #map and #find' do
      expect(ces.map { |name, _ce| name }).to contain_exactly('ce_one', 'ce_two')
      _name, ce = ces.find { |name, _ce| name == 'ce_two' }
      expect(ce.title).to eq('CE Two')
    end

    # The explicit #select/#reject must keep shadowing Enumerable's, so they
    # still return Collections rather than Arrays of pairs.
    it 'keeps Collection-returning #select/#reject' do
      expect(ces.select { |k, _| k == 'ce_one' }).to be_instance_of(described_class) # rubocop:disable Style/HashSlice
      expect(ces.reject { |k, _| k == 'ce_one' }).to be_instance_of(described_class)
    end
  end

  # ---------------------------------------------------------------------------
  # clone/dup isolation (Collection behavior)
  #
  # Ces is used as the concrete Collection subclass.  Source has all Ce caches
  # pre-computed before copying -- the hardest case, because initialize_copy
  # must dup each Component in @collection to give copies independent objects
  # with independent invalidate_cache propagation.
  # ---------------------------------------------------------------------------
  describe 'clone/dup isolation (Collection behavior)' do
    let(:compliance_data) do
      {
        'version' => '2.0.0',
        'ce' => {
          'rhel_only_ce' => {
            'title' => 'RHEL Only CE',
            'confine' => { 'os.name' => ['RedHat', 'CentOS'] },
          },
          'debian_only_ce' => {
            'title' => 'Debian Only CE',
            'confine' => { 'os.name' => ['Debian', 'Ubuntu'] },
          },
        },
      }
    end

    let(:rhel_data) do
      d = ComplianceEngine::Data.new(ComplianceEngine::DataLoader.new(compliance_data))
      d.facts = { 'os' => { 'name' => 'RedHat', 'release' => { 'major' => '9' } } }
      d
    end

    let(:debian_data) do
      d = ComplianceEngine::Data.new(ComplianceEngine::DataLoader.new(compliance_data))
      d.facts = { 'os' => { 'name' => 'Debian', 'release' => { 'major' => '12' } } }
      d
    end

    # Source collection with all Ce caches pre-computed.
    let(:source) do
      c = described_class.new(ComplianceEngine::Data.new(ComplianceEngine::DataLoader.new(compliance_data)))
      c.each_value(&:to_h)
      c
    end

    shared_examples 'collection copy isolation' do |copy_method|
      # rubocop:disable RSpec/IndexedLet
      let(:copy1) { source.public_send(copy_method) }
      let(:copy2) { source.public_send(copy_method) }
      # rubocop:enable RSpec/IndexedLet

      # --- facts isolation ---

      it 'does not allow its context to be set directly' do
        expect(copy1).not_to respond_to(:facts=, :enforcement_tolerance=, :environment_data=)
      end

      it 'copies have independent facts' do
        copy1.invalidate_cache(rhel_data)
        copy2.invalidate_cache(debian_data)
        expect(copy1.facts).to eq(rhel_data.facts)
        expect(copy2.facts).to eq(debian_data.facts)
      end

      it 'applying RHEL facts to copy1 does not confine copy2 to RHEL' do
        # initialize_copy dups each Ce in @collection so copies have independent
        # component objects.  invalidate_cache on copy1 therefore updates only
        # copy1's Ces, leaving copy2's components unaffected.
        copy1.invalidate_cache(rhel_data)
        # copy2 components still have nil facts => both CEs unconfined
        expect(copy2['rhel_only_ce'].title).to eq('RHEL Only CE')
        expect(copy2['debian_only_ce'].title).to eq('Debian Only CE')
      end

      it 'each copy reflects its own facts independently' do
        copy1.invalidate_cache(rhel_data)
        copy2.invalidate_cache(debian_data)
        expect(copy1['rhel_only_ce'].title).to eq('RHEL Only CE')
        expect(copy1['debian_only_ce'].title).to be_nil
        expect(copy2['debian_only_ce'].title).to eq('Debian Only CE')
        expect(copy2['rhel_only_ce'].title).to be_nil
      end

      # --- source context inheritance ---

      it 'copy starts with source facts and can diverge independently' do
        # Build a Ces from a Data object that already has RHEL facts set,
        # then pre-compute the Ce caches with that context.
        d_rhel = ComplianceEngine::Data.new(ComplianceEngine::DataLoader.new(compliance_data))
        d_rhel.facts = { 'os' => { 'name' => 'RedHat', 'release' => { 'major' => '9' } } }
        src = described_class.new(d_rhel)
        src.each_value(&:to_h) # pre-compute Ce caches with RHEL facts

        copy = src.public_send(copy_method)

        # Copy inherits RHEL facts => RHEL-confined.
        expect(copy['rhel_only_ce'].title).to eq('RHEL Only CE')
        expect(copy['debian_only_ce'].title).to be_nil

        # Diverge: apply Debian facts to the copy only.
        copy.invalidate_cache(debian_data)
        expect(copy['debian_only_ce'].title).to eq('Debian Only CE')
        expect(copy['rhel_only_ce'].title).to be_nil

        # Source Ces is unchanged.
        expect(src['rhel_only_ce'].title).to eq('RHEL Only CE')
        expect(src['debian_only_ce'].title).to be_nil
      end
    end

    describe '#clone isolation' do
      it_behaves_like 'collection copy isolation', :clone
    end

    describe '#dup isolation' do
      it_behaves_like 'collection copy isolation', :dup
    end
  end

  # ---------------------------------------------------------------------------
  # by_oval_id cache isolation.
  #
  # Ces#by_oval_id is a derived cache built from the Ce objects in @collection.
  # initialize_copy clears it so each copy rebuilds from its own (independent)
  # Ce objects.  These tests confirm that applying different facts to two copies
  # produces independent by_oval_id maps, and that a pre-computed @by_oval_id
  # on the source does not leak into the copies.
  # ---------------------------------------------------------------------------
  describe 'by_oval_id cache isolation' do
    let(:oval_data) do
      {
        'version' => '2.0.0',
        'ce' => {
          'rhel_only_ce' => {
            'title' => 'RHEL Only CE',
            'oval-ids' => ['oval:com.example:def:1'],
            'confine' => { 'os.name' => ['RedHat', 'CentOS'] },
          },
          'debian_only_ce' => {
            'title' => 'Debian Only CE',
            'oval-ids' => ['oval:com.example:def:2'],
            'confine' => { 'os.name' => ['Debian', 'Ubuntu'] },
          },
        },
      }
    end

    let(:rhel_data) do
      d = ComplianceEngine::Data.new(ComplianceEngine::DataLoader.new(oval_data))
      d.facts = { 'os' => { 'name' => 'RedHat', 'release' => { 'major' => '9' } } }
      d
    end

    let(:debian_data) do
      d = ComplianceEngine::Data.new(ComplianceEngine::DataLoader.new(oval_data))
      d.facts = { 'os' => { 'name' => 'Debian', 'release' => { 'major' => '12' } } }
      d
    end

    # Source with by_oval_id pre-computed (nil facts => both OVALs present).
    let(:source) do
      c = described_class.new(ComplianceEngine::Data.new(ComplianceEngine::DataLoader.new(oval_data)))
      c.by_oval_id # pre-compute
      c
    end

    shared_examples 'by_oval_id copy isolation' do |copy_method|
      # rubocop:disable RSpec/IndexedLet
      let(:copy1) { source.public_send(copy_method) }
      let(:copy2) { source.public_send(copy_method) }
      # rubocop:enable RSpec/IndexedLet

      it 'each copy rebuilds by_oval_id independently from its own component set' do
        copy1.invalidate_cache(rhel_data)
        copy2.invalidate_cache(debian_data)

        # copy1 (RHEL facts): only the RHEL oval id is visible.
        expect(copy1.by_oval_id.keys).to include('oval:com.example:def:1')
        expect(copy1.by_oval_id.keys).not_to include('oval:com.example:def:2')

        # copy2 (Debian facts): only the Debian oval id is visible.
        expect(copy2.by_oval_id.keys).to include('oval:com.example:def:2')
        expect(copy2.by_oval_id.keys).not_to include('oval:com.example:def:1')
      end

      it 'pre-computed source by_oval_id is not shared with copies' do
        # Source (nil facts) sees both OVALs.
        expect(source.by_oval_id.keys).to include('oval:com.example:def:1', 'oval:com.example:def:2')

        # Copies have @by_oval_id cleared by initialize_copy; after applying
        # RHEL facts only the RHEL oval id should appear.
        copy1.invalidate_cache(rhel_data)
        expect(copy1.by_oval_id.keys).to include('oval:com.example:def:1')
        expect(copy1.by_oval_id.keys).not_to include('oval:com.example:def:2')

        # Source is unaffected.
        expect(source.by_oval_id.keys).to include('oval:com.example:def:1', 'oval:com.example:def:2')
      end
    end

    describe '#clone isolation' do
      it_behaves_like 'by_oval_id copy isolation', :clone
    end

    describe '#dup isolation' do
      it_behaves_like 'by_oval_id copy isolation', :dup
    end
  end
end
