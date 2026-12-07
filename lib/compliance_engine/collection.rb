# frozen_string_literal: true

require_relative '../compliance_engine'

# A generic compliance engine data collection
class ComplianceEngine::Collection
  # Collections define #each (yielding [name, component] pairs), so mixing in
  # Enumerable gives them the full collection interface: #each_with_object,
  # #map, #reduce, #find, #count, etc. The #select/#reject defined explicitly on
  # this class shadow Enumerable's, so they keep returning Collections rather
  # than Arrays. See #37.
  include Enumerable

  # A generic compliance engine data collection
  #
  # @param data [ComplianceEngine::Data] the data to initialize the object with
  def initialize(data)
    context_variables.each { |var| instance_variable_set(var, data.instance_variable_get(var)) }
    @collection ||= {}
    hash_key = key
    data.files.each do |file|
      file_data = data.get(file)
      unless file_data.is_a?(Hash)
        ComplianceEngine.log.debug "Skipping #{file}: expected Hash content, got #{file_data.class}"
        next
      end

      entries = file_data[hash_key]
      next if entries.nil?

      unless entries.is_a?(Hash)
        ComplianceEngine.log.error "Expected '#{hash_key}' in #{file} to be a Hash, got #{entries.class}"
        next
      end

      entries.each do |k, v|
        @collection[k] ||= collected.new(k, data: self)
        @collection[k].add(file, v)
      end
    end
  end

  attr_reader :collection, :facts, :enforcement_tolerance, :environment_data

  # Set the context and invalidate the cache of computed data
  #
  # This is the supported way to give context to a collection that was not
  # built from the ComplianceEngine::Data object now in use.  All three
  # context values (facts, enforcement_tolerance, and environment_data) are
  # replaced with those of the object passed, here and on every component
  # in the collection, so a value that object does not carry is reset to
  # nil.  Calling it with no argument clears all three.
  #
  # @param data [ComplianceEngine::Data, NilClass] the object to take the context from
  # @return [NilClass]
  def invalidate_cache(data = nil)
    context_variables.each { |var| instance_variable_set(var, data&.instance_variable_get(var)) }
    collection.each_value { |obj| obj.invalidate_cache(data) }
    (instance_variables - (context_variables + [:@collection])).each { |var| instance_variable_set(var, nil) }
    nil
  end

  # Ensure that cloned/duped objects get independent component instances.
  #
  # Ruby's default clone/dup is a shallow copy, so @collection would be
  # shared between the source and the copy, and every Component inside it
  # would be the same object.  Calling invalidate_cache on one copy would
  # then propagate its facts into those shared components, silently
  # affecting the other copy's view of the data.
  #
  # Duping each Component (which triggers Component#initialize_copy) gives
  # every copy of the Collection its own independent components.  Any
  # derived caches on the Collection itself (e.g. @by_oval_id in Ces) are
  # cleared so each copy rebuilds them from its own component set.
  #
  # @return [NilClass]
  def initialize_copy(_source)
    super
    @collection = @collection.transform_values(&:dup)
    (instance_variables - (context_variables + [:@collection])).each { |var| instance_variable_set(var, nil) }
    nil
  end

  # Converts the object to a hash representation
  #
  # @return [Hash] the hash representation of the object
  def to_h
    collection.reject { |k, _| k.is_a?(Symbol) }
  end

  # Returns the keys of the collection
  #
  # @return [Array] the keys of the collection
  def keys
    to_h.keys
  end

  # Returns the values of the collection
  #
  # @return [Array] the values of the collection
  def values
    to_h.values
  end

  # Return a single value from the collection
  #
  # @param key [String] the key of the value to return
  # @return [Object] the value of the key
  def [](key)
    collection[key]
  end

  # Iterates over the collection
  #
  # @param block [Proc] the block to execute
  # @return [self, Enumerator]
  def each(&block)
    return to_enum(:each) unless block

    to_h.each(&block)
    self
  end

  # Iterates over values in the collection
  #
  # @param block [Proc] the block to execute
  # @return [self, Enumerator]
  def each_value(&block)
    return to_enum(:each_value) unless block

    to_h.each_value(&block)
    self
  end

  # Iterates over keys in the collection
  #
  # @param block [Proc] the block to execute
  # @return [self, Enumerator]
  def each_key(&block)
    return to_enum(:each_key) unless block

    to_h.each_key(&block)
    self
  end

  # Return true if any of the values in the collection match the block
  #
  # @param block [Proc] the block to execute
  # @return [TrueClass, FalseClass] true if any of the values in the collection match the block
  def any?(&block)
    to_h.any?(&block)
  end

  # Return true if all of the values in the collection match the block
  #
  # @param block [Proc] the block to execute
  # @return [TrueClass, FalseClass] true if all of the values in the collection match the block
  def all?(&block)
    to_h.all?(&block)
  end

  # Select values in the collection
  #
  # The block is called with the components of this collection.  The
  # collection returned holds independent copies of those it selects.
  #
  # @param block [Proc] the block to execute
  # @return [ComplianceEngine::Collection, Enumerator] the filtered collection or an Enumerator when no block is given
  def select(&block)
    return to_enum(:select) unless block_given?

    filtered(to_h.select(&block))
  end

  alias filter select

  # Filter out values in the collection
  #
  # The block is called with the components of this collection.  The
  # collection returned holds independent copies of those it keeps.
  #
  # @param block [Proc] the block to execute
  # @return [ComplianceEngine::Collection, Enumerator] the filtered collection or an Enumerator when no block is given
  def reject(&block)
    return to_enum(:reject) unless block_given?

    filtered(to_h.reject(&block))
  end

  # Transform values in the collection
  #
  # @param block [Proc] the block to execute
  # @return [Hash, Enumerator] a hash with transformed values, or an Enumerator when no block is given
  def transform_values(&block)
    to_h.transform_values(&block)
  end

  protected

  # Replace the collection's contents
  #
  # Protected because it does not discard data computed from the previous
  # contents.  #select and #reject use it on a fresh copy, which has none.
  attr_writer :collection

  private

  # Build a collection of the same class and context holding copies of the
  # given components
  #
  # Only the components given are copied, so filtering a large collection
  # down to a few members does not copy the ones left out.
  #
  # @param members [Hash] the components to copy, by name
  # @return [ComplianceEngine::Collection]
  def filtered(members)
    result = self.class.allocate
    context_variables.each { |var| result.instance_variable_set(var, instance_variable_get(var)) }
    result.collection = members.transform_values(&:dup)
    result
  end

  # Get the context variables
  #
  # @return [Array<Symbol>]
  def context_variables
    [:@enforcement_tolerance, :@environment_data, :@facts]
  end

  # Returns the key of the object
  #
  # @return [NotImplementedError] This method is not implemented and should be overridden by subclasses.
  def key
    raise NotImplementedError
  end

  # Returns the class to use for the collection
  #
  # @return [NotImplementedError] This method is not implemented and should be overridden by subclasses.
  def collected
    raise NotImplementedError
  end
end
