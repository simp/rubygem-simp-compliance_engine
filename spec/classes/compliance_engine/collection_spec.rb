# frozen_string_literal: true

require 'spec_helper'
require 'compliance_engine'

RSpec.describe ComplianceEngine::Collection do
  subject(:collection) { described_class.new(ComplianceEngine::Data.new) }

  it 'does not initialize' do
    expect { collection }.to raise_error(NotImplementedError)
  end

  # Writers that replace state without discarding data computed from the
  # previous state must not be public on any collection or component class.
  [
    described_class,
    ComplianceEngine::Ces,
    ComplianceEngine::Checks,
    ComplianceEngine::Controls,
    ComplianceEngine::Profiles,
    ComplianceEngine::Component,
    ComplianceEngine::Ce,
    ComplianceEngine::Check,
    ComplianceEngine::Control,
    ComplianceEngine::Profile,
  ].each do |klass|
    [:facts=, :enforcement_tolerance=, :environment_data=, :collection=, :component=].each do |writer|
      it "does not expose a public #{writer} on #{klass}" do
        expect(klass.public_method_defined?(writer)).to be(false)
      end
    end
  end
end
