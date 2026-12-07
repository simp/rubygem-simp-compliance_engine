# frozen_string_literal: true

require_relative 'compliance_engine/version'
require_relative 'compliance_engine/tolerance'
require_relative 'compliance_engine/data'
require 'logger'

# Work with compliance data
module ComplianceEngine
  class Error < StandardError; end

  # Open compliance data
  #
  # @param paths [Array<String>] The paths to the compliance data files
  # @return [ComplianceEngine::Data]
  def self.open(*paths)
    Data.new(*paths)
  end

  # Open compliance data
  #
  # @param paths [Array<String>] The paths to the compliance data files
  # @return [ComplianceEngine::Data]
  def self.new(*paths)
    Data.new(*paths)
  end

  # Get the logger
  #
  # @return [Logger, ComplianceEngine::PuppetLogger]
  def self.log
    return @log unless @log.nil?

    @log = Logger.new($stderr)
    @log.level = Logger::WARN
    @log
  end

  # Set the logger
  #
  # @param value [Logger, ComplianceEngine::PuppetLogger] The logger to use
  def self.log=(value)
    @log = value
  end

  # Return the path to the bundled JSON schema for SCE data files
  #
  # @return [String] absolute path to sce-schema.json
  def self.schema_path
    File.expand_path(File.join(__dir__, 'compliance_engine', 'sce-schema.json'))
  end

  # Return the parsed JSON schema for SCE data files
  #
  # @return [Hash] the parsed JSON schema
  def self.schema
    require 'json'
    @schema ||= begin
      path = schema_path
      deep_freeze(JSON.parse(File.read(path, encoding: 'UTF-8')))
    rescue Errno::ENOENT, JSON::ParserError => e
      raise Error, "Failed to load schema from #{path}: #{e.class}: #{e.message}"
    end
  end

  # Recursively freeze a Hash or Array and the values nested within it.
  #
  # Hash keys are not visited (String keys are always frozen), and an object
  # that is not a Hash, an Array, or a String is frozen without looking
  # inside it.
  #
  # String values are also interned (deduplicated), so that only one copy of
  # each distinct string is kept.  Compliance data repeats the same control,
  # CE, and parameter names many times, and parsing or copying it allocates a
  # new String for every occurrence that is not a Hash key.
  #
  # @api private
  # @param obj [Object] the object to freeze
  # @return [Object] the frozen object; a String that is not yet interned or
  #   a Hash or Array that is already frozen is returned as a different
  #   object, everything else is frozen in-place
  def self.deep_freeze(obj)
    case obj
    when Hash
      # A frozen container cannot have its values replaced with interned
      # strings, so it is replaced with a frozen copy instead.
      return obj.transform_values { |v| deep_freeze(v) }.freeze if obj.frozen?

      obj.transform_values! { |v| deep_freeze(v) }
    when Array
      return obj.map { |v| deep_freeze(v) }.freeze if obj.frozen?

      obj.map! { |v| deep_freeze(v) }
    when String
      return -obj
    end
    obj.freeze
  end

  # Install a PuppetLogger unless a logger has already been explicitly configured.
  # Extracted so the behaviour can be unit-tested without reloading enforcement.rb.
  #
  # @return [void]
  def self.install_puppet_logger
    return unless @log.nil?

    require_relative 'compliance_engine/puppet_logger'
    @log = PuppetLogger.new
  end
end
