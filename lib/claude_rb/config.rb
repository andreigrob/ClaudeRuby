require "yaml"
require_relative "text"

module ClaudeRuby
  # The settings of a repository, in its `.claude_rb.yml`: one section per feature, every one optional.
  module Config
    FILE = ".claude_rb.yml" #: String

    # The settings under `name`; empty when the file or the section does not exist.
    #: (String path, String name) -> Hash[String, untyped]
    def self.section(path, name)
      return {} unless File.exist?(path)

      settings = (YAML.safe_load(Text.read(path)) || {})[name] || {}
      raise ArgumentError, "#{path}: `#{name}:` must hold settings, such as `name: value`." unless settings.is_a?(Hash)

      settings
    rescue Psych::SyntaxError => error
      raise ArgumentError, "#{path} is not valid YAML: #{error.message}"
    end
  end
end
