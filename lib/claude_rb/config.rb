require "yaml"
require_relative "path"

module ClaudeRuby
  # The settings in `.claude_rb.yml`: one section per feature, every one optional. The nearest file counts,
  # from the folder of the file that is worked on upwards, so a repository, a folder or a home folder can hold one.
  module Config
    FILE = ".claude_rb.yml" #: String

    CRLF_MODES = %i[refuse keep].freeze #: Array[Symbol]
    REMOTE_MODES = %i[refuse merge].freeze #: Array[Symbol]

    # The kind of a setting that has one of a few values.
    #: (Array[Symbol] modes) -> [String, ^(untyped) -> boolish]
    def self.one_of(modes) = [modes.join(" or "), ->(value) { modes.map(&:to_s).include?(value) }]
    private_class_method :one_of

    # The kinds of value: a description for the error message, and the test of a value.
    KINDS = {
      names: ["a list of names, such as [a, b]", ->(value) { value.is_a?(Array) && value.all?(String) }],
      text: ["text", ->(value) { value.is_a?(String) }],
      limit: ["a whole number above 0", ->(value) { value.is_a?(Integer) && value.positive? }],
      crlf: one_of(CRLF_MODES),
      remote: one_of(REMOTE_MODES)
    }.freeze #: Hash[Symbol, [String, ^(untyped) -> boolish]]

    # Every setting, by section, with the kind of its value.
    SETTINGS = {
      "commit" => { "rules" => :names, "types" => :names, "subject_limit" => :limit },
      "draft" => { "rules" => :names },
      "push" => { "base" => :text, "checks" => :names, "reviewers" => :names, "review_folder" => :text },
      "sync" => { "message" => :text, "checks" => :names, "remote" => :remote },
      "text" => { "crlf" => :crlf, "lock_timeout" => :limit },
      "uml" => { "members" => :limit, "dependencies" => :limit }
    }.freeze #: Hash[String, Hash[String, Symbol]]

    # The settings under `name` that apply to a file or folder; empty without a settings file.
    # O(d) time for d folders above it.
    #: (String path, String name) -> Hash[String, untyped]
    def self.for(path, name)
      full = File.expand_path(Path.from(path))
      folder = File.directory?(full) ? full : File.dirname(full)
      until File.file?(File.join(folder, FILE))
        parent = File.dirname(folder)
        return {} if parent == folder

        folder = parent
      end
      section(File.join(folder, FILE), name)
    end

    # The settings under `name` in one settings file; empty when the file or the section does not exist.
    # Raises ArgumentError for a setting that does not exist and for a value of another kind.
    #: (String path, String name) -> Hash[String, untyped]
    def self.section(path, name)
      return {} unless File.exist?(path)

      sections = YAML.safe_load(File.binread(path).force_encoding(Encoding::UTF_8)) || {}
      raise ArgumentError, "#{path}: write sections with settings, such as `sync:`." unless sections.is_a?(Hash)

      choice(sections.keys, SETTINGS.keys, "section", " in #{path}")
      settings = sections[name] || {}
      raise ArgumentError, "#{path}: `#{name}:` must hold settings, such as `name: value`." unless settings.is_a?(Hash)

      settings.each { |setting, value| validate(path, name, setting, value) }
    rescue Psych::Exception => error
      raise ArgumentError, "#{path} is not valid YAML: #{error.message}"
    end

    # The names as symbols; raises ArgumentError for one that is not known, and lists the known ones.
    #: (Array[untyped] names, Array[untyped] known, String what, ?String place) -> Array[Symbol]
    def self.choice(names, known, what, place = "")
      unknown = names.map(&:to_s) - known.map(&:to_s)
      raise ArgumentError, "Unknown #{what} #{unknown.join(', ')}#{place}; use one of #{known.join(', ')}." unless unknown.empty?

      names.map { |name| name.to_s.to_sym }
    end

    #: (String path, String name, untyped setting, untyped value) -> void
    def self.validate(path, name, setting, value)
      known = SETTINGS.fetch(name)
      choice([setting], known.keys, "setting", " under `#{name}:` in #{path}")
      description, test = KINDS.fetch(known.fetch(setting))
      raise ArgumentError, "#{path}: `#{name}: #{setting}` must be #{description}, not #{value.inspect}." unless test.call(value)
    end
    private_class_method :validate
  end
end
