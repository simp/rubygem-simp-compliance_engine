# frozen_string_literal: true

require_relative '../compliance_engine'
require 'deep_merge'

# A generic compliance engine data component
class ComplianceEngine::Component
  # A generic compliance engine data component
  #
  # @param component [String] The component key
  # @param data [ComplianceEngine::Data, ComplianceEngine::Collection, NilClass] The data to initialize the object with
  def initialize(name, data: nil)
    context_variables.each { |var| instance_variable_set(var, data&.instance_variable_get(var)) }
    @component ||= { key: name, fragments: {} }
  end

  attr_reader :component, :facts, :enforcement_tolerance, :environment_data

  # Set the context and invalidate the cache of computed data
  #
  # This is the supported way to give context to a component that was not
  # built from a ComplianceEngine::Data object.  All three context values
  # (facts, enforcement_tolerance, and environment_data) are replaced with
  # those of the object passed, so a value that object does not carry is
  # reset to nil.  Calling it with no argument clears all three.
  #
  # @param data [ComplianceEngine::Data, ComplianceEngine::Collection, NilClass] the object to take the context from
  # @return [NilClass]
  def invalidate_cache(data = nil)
    context_variables.each { |var| instance_variable_set(var, data&.instance_variable_get(var)) }
    cache_variables.each { |var| instance_variable_set(var, nil) }
    nil
  end

  # Ensure that cloned/duped objects get independent fragment stores.
  #
  # Ruby's default clone/dup is a shallow copy, so @component (and the
  # fragments hash nested within it) would be shared between the source
  # and the copy.  Calling add on either would write into the same
  # fragments hash, making new fragments visible on both objects.
  # Pre-computed @element and @fragments caches would also be shared,
  # returning stale fact-filtered results on the copy even after facts
  # are changed.
  #
  # Duping @component and its inner fragments hash ensures each copy has
  # an independent fragment store.  Cache variables are cleared so each
  # copy rebuilds them lazily from its own fragments on first access.
  #
  # A fragment that is deeply frozen (as everything loaded through a
  # ComplianceEngine::DataLoader is) cannot be mutated through either
  # object, so the copy references it instead of deep-copying it.  Any
  # other fragment is deep-copied so nested values stay independent.
  #
  # @return [NilClass]
  def initialize_copy(_source)
    super
    @component = @component.dup
    @component[:fragments] = @component[:fragments].transform_values do |fragment|
      deep_frozen?(fragment) ? fragment : Marshal.load(Marshal.dump(fragment))
    end
    cache_variables.each { |var| instance_variable_set(var, nil) }
    nil
  end

  # Adds a value to the fragments array of the component.
  #
  # Data already computed from the previous fragments is discarded.
  #
  # @param value [Object] The value to be added to the fragments array.
  # @return [Object]
  def add(filename, value)
    component[:fragments][filename] = value
    cache_variables.each { |var| instance_variable_set(var, nil) }
    value
  end

  # Returns an array of fragments from the component
  #
  # @return [Array] an array of fragments
  def to_a
    component[:fragments].values
  end

  # Returns the merged data from the component
  #
  # @return [Hash] merged data
  def to_h
    element
  end

  # Returns the key of the component
  #
  # @return [String] the key of the component
  def key
    component[:key]
  end

  # Returns the title of the component
  #
  # @return [String] the title of the component
  def title
    element['title']
  end

  # Returns the description of the component
  #
  # @return [String] the description of the component
  def description
    element['description']
  end

  # Returns the oval ids of the component
  #
  # @return [Array] the oval ids of the component
  def oval_ids
    element['oval-ids']
  end

  # Returns the controls of the component
  #
  # @return [Hash] the controls of the component
  def controls
    element['controls']
  end

  # Returns the identifiers of the component
  #
  # @return [Hash] the identifiers of the component
  def identifiers
    element['identifiers']
  end

  # Returns the ces of the component
  #
  # @return [Array, Hash] the ces of the component
  # @note This returns an Array for checks and a Hash for other components
  def ces
    element['ces']
  end

  # Return a single key from the component
  #
  # @param key [String] the key of the value to return
  # @return [Object] the value of the key
  def [](key)
    element[key]
  end

  private

  # Get the context variables
  #
  # @return [Array<Symbol>]
  def context_variables
    [:@enforcement_tolerance, :@environment_data, :@facts]
  end

  # Get the cache variables
  #
  # @return [Array<Symbol>]
  def cache_variables
    instance_variables - (context_variables + [:@component])
  end

  # Check whether an object and everything nested within it is frozen
  #
  # Only plain Hashes, Arrays, and Strings and immutable scalars are
  # recognized.  Any other object (a Set, a Struct, or a subclass of Hash,
  # Array, or String, for example) may hold mutable state even when it is
  # frozen itself, so it is never considered deeply frozen.  Neither is a
  # Hash with a default value or default proc, which a copy would share.
  #
  # @param obj [Object] The object to check
  # @param seen [Hash] The containers already visited, compared by identity,
  #   so that data referring back to itself does not recurse forever
  # @return [TrueClass, FalseClass] true if no part of the object can be mutated
  def deep_frozen?(obj, seen = {}.compare_by_identity)
    return false unless obj.frozen?

    case obj
    when Symbol, Numeric, NilClass, TrueClass, FalseClass
      true
    when String
      obj.instance_of?(String)
    when Hash
      return false unless obj.instance_of?(Hash) && obj.default.nil? && obj.default_proc.nil?
      return true if seen.key?(obj)

      seen[obj] = true
      obj.all? { |k, v| deep_frozen?(k, seen) && deep_frozen?(v, seen) }
    when Array
      return false unless obj.instance_of?(Array)
      return true if seen.key?(obj)

      seen[obj] = true
      obj.all? { |v| deep_frozen?(v, seen) }
    else
      false
    end
  end

  # Compare a fact value against a confine value
  #
  # @param fact [Object] The fact value
  # @param confine [Object] The confine value
  # @param depth [Integer] The depth of the recursion
  # @return [TrueClass, FalseClass] true if the fact value matches the confine value
  def fact_match?(fact, confine, depth = 0)
    if confine.is_a?(String)
      return fact != confine.delete_prefix('!') if confine.start_with?('!')

      fact == confine
    elsif confine.is_a?(Array)
      if depth.zero?
        confine.any? { |value| fact_match?(fact, value, depth + 1) }
      else
        fact == confine
      end
    else
      fact == confine
    end
  end

  # Check if a fragment is confined
  #
  # @param fragment [Hash] The fragment to check
  # @return [TrueClass, FalseClass] true if the fragment should be dropped
  def confine_away?(fragment)
    return false unless fragment.key?('confine')

    fragment['confine'].each do |k, v|
      if k == 'module_name'
        unless environment_data.nil?
          return true unless environment_data.key?(v)

          module_version = fragment['confine']['module_version']
          unless module_version.nil?
            require 'semantic_puppet'
            begin
              return true unless SemanticPuppet::VersionRange.parse(module_version).include?(SemanticPuppet::Version.parse(environment_data[v]))
            rescue StandardError => e
              ComplianceEngine.log.error "Failed to compare #{v} #{environment_data[v]} with version confinement #{module_version}: #{e.message}"
              return true
            end
          end
        end
      elsif k == 'module_version'
        ComplianceEngine.log.error "Missing module name for #{fragment}" unless fragment['confine'].key?('module_name')
      else
        # Confinement based on Puppet facts
        unless facts.nil?
          fact = facts.dig(*k.split('.'))
          return true if fact.nil?
          return true unless fact_match?(fact, v)
        end
      end
    end

    false
  end

  # Check if a fragment is has remediation risk too high or if remediation is disabled
  #
  # @param fragment [Hash] The fragment to check
  # @return [TrueClass, FalseClass] true if the fragment should be dropped
  def risk_too_high?(fragment)
    return false unless is_a?(ComplianceEngine::Check)
    return false unless fragment.key?('remediation')
    return false unless enforcement_tolerance.is_a?(Integer) && enforcement_tolerance.positive?

    if fragment['remediation'].key?('disabled')
      message = "Remediation disabled for #{fragment}"
      reason = fragment['remediation']['disabled']&.map { |value| value['reason'] }&.compact&.join("\n")
      message += "\n#{reason}" unless reason.nil?
      ComplianceEngine.log.info message
      return true
    end

    if fragment['remediation'].key?('risk')
      risk_level = fragment['remediation']['risk']&.map { |value| value['level'] }&.grep(Integer)&.max
      if risk_level.is_a?(Integer) && risk_level >= enforcement_tolerance
        ComplianceEngine.log.info "Remediation risk #{risk_level} exceeds enforcement enforcement_tolerance #{enforcement_tolerance} for #{fragment}"
        return true
      end
    end

    false
  end

  # Returns the fragments of the component after confinement
  #
  # @return [Hash] the fragments of the component
  def fragments
    return @fragments unless @fragments.nil?

    @fragments ||= {}

    component[:fragments].each do |filename, fragment|
      # If none of the confinable data is present in the object,
      # ignore confinement data entirely.
      if facts.nil? && enforcement_tolerance.nil? && environment_data.nil?
        @fragments[filename] = fragment
        next
      end

      # If no confine data is present in the fragment, include it.
      if !fragment.key?('confine') && !fragment.key?('remediation')
        @fragments[filename] = fragment
        next
      end

      next if confine_away?(fragment)
      next if risk_too_high?(fragment)

      @fragments[filename] = fragment
    end

    @fragments
  end

  # Returns a merged view of the component fragments
  #
  # @return [Object] the element of the component
  def element
    return @element unless @element.nil?

    @element = {}

    fragments.each_value do |fragment|
      @element = DeepMerge.deep_merge!(Marshal.load(Marshal.dump(fragment)), @element)
    end

    @element
  end
end
