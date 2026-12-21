require "yaml"
require_relative "text"
require_relative "words"

module ClaudeRuby
  # A commit message, checked against the rules that a repository chooses in `.claude_rb.yml`.
  class Commit
    TYPES = %w[feat fix docs style refactor perf test build ci chore revert].freeze #: Array[String]
    SUBJECT = /\A(?:#{TYPES.join('|')})(?:\([\w.\/-]+\))?!?: \S/ #: Regexp
    SUBJECT_LIMIT = 72 #: Integer
    # Every rule a repository can choose; DEFAULT_RULES apply when the repository chooses none.
    RULES = %i[conventional length blank_line first_person attribution].freeze #: Array[Symbol]
    DEFAULT_RULES = %i[conventional length blank_line first_person].freeze #: Array[Symbol]

    attr_reader :lines #: Array[String]

    # The rules named under `commit: rules:` in a `.claude_rb.yml` file, or DEFAULT_RULES without one.
    #: (String path) -> Array[Symbol]
    def self.rules_from(path)
      return DEFAULT_RULES unless File.exist?(path)

      names = YAML.safe_load(Text.read(path)).dig("commit", "rules") || DEFAULT_RULES
      names.map(&:to_sym).each { |rule| raise ArgumentError, "Unknown commit rule #{rule}; use one of #{RULES.join(', ')}." unless RULES.include?(rule) }
    end

    # Git's comment lines (starting with #) are not part of the message.
    #: (String text) -> void
    def initialize(text)
      @lines = text.each_line(chomp: true).reject { |line| line.start_with?("#") }
    end

    #: () -> String
    def subject = lines.first.to_s

    # The findings of the rules, as Words::Finding. O(n) time in the message length.
    #: (?Array[Symbol] rules) -> Array[Words::Finding]
    def findings(rules = DEFAULT_RULES)
      rules.flat_map { |rule| send(:"#{rule}_findings") }
    end

    private

    #: () -> Array[Words::Finding]
    def conventional_findings
      SUBJECT.match?(subject) ? [] : [Words::Finding.new(:conventional, 1, subject)]
    end

    #: () -> Array[Words::Finding]
    def length_findings
      subject.size <= SUBJECT_LIMIT ? [] : [Words::Finding.new(:length, 1, "#{subject.size} characters, limit #{SUBJECT_LIMIT}")]
    end

    #: () -> Array[Words::Finding]
    def blank_line_findings
      lines.size < 2 || lines[1].strip.empty? ? [] : [Words::Finding.new(:blank_line, 2, lines[1])]
    end

    #: () -> Array[Words::Finding]
    def first_person_findings = Words.findings(lines.join("\n"), rules: [:first_person])

    #: () -> Array[Words::Finding]
    def attribution_findings = Words.findings(lines.join("\n"), rules: [:attribution])
  end
end
