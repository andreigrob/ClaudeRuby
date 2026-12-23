require_relative "config"
require_relative "text"
require_relative "words"

module ClaudeRuby
  # A commit message, checked against the rules, types and subject length of the section `commit:` in
  # `.claude_rb.yml`, or the defaults.
  class Commit
    TYPES = %w[feat fix docs style refactor perf test build ci chore revert].freeze #: Array[String]
    SUBJECT_LIMIT = 72 #: Integer
    # The subjects that Git and GitHub write; the rules for the form of a subject do not apply to them.
    GENERATED = /\A(?:Merge (?:branch(?:es)?|remote-tracking branch(?:es)?|tags?|commits?|pull request) |(?:Revert|Reapply) "|(?:fixup|squash|amend)! )/ #: Regexp
    # The line that `git commit --verbose` writes above the diff.
    SCISSORS = /\A\S+ -+ >8 -+\z/ #: Regexp
    # Every rule a repository can choose; DEFAULT_RULES apply when the repository chooses none.
    RULES = %i[conventional length blank_line first_person attribution].freeze #: Array[Symbol]
    DEFAULT_RULES = %i[conventional length blank_line first_person].freeze #: Array[Symbol]

    attr_reader :lines #: Array[String]

    # The rules named under `commit: rules:` in a settings file, or DEFAULT_RULES without one.
    #: (String path) -> Array[Symbol]
    def self.rules_from(path) = known_rules(Config.section(path, "commit")["rules"])

    # Reads a message file, with the settings that apply to `folder`: git runs its hooks in the work tree, while
    # the message can be in another folder.
    #: (String path, ?folder: String) -> Commit
    def self.read(path, folder: Dir.pwd)
      settings = Config.for(folder, "commit")
      new(Text.read(path), rules: known_rules(settings["rules"]), types: settings["types"] || [],
                           subject_limit: settings["subject_limit"] || SUBJECT_LIMIT)
    end

    #: (Array[String]? names) -> Array[Symbol]
    def self.known_rules(names) = Config.choice(names || DEFAULT_RULES, RULES, "commit rule")
    private_class_method :known_rules

    # Git's comment lines (starting with #) and the diff of a verbose commit are not part of the message. `types` are allowed next to TYPES.
    #: (String text, ?rules: Array[Symbol], ?types: Array[String], ?subject_limit: Integer) -> void
    def initialize(text, rules: DEFAULT_RULES, types: [], subject_limit: SUBJECT_LIMIT)
      @lines = text.each_line(chomp: true).take_while { |line| !SCISSORS.match?(line) }.reject { |line| line.start_with?("#") }
      @rules = rules
      @types = TYPES | types
      @subject_limit = subject_limit
    end

    #: () -> String
    def subject = lines.first.to_s

    # The findings of the rules, as Words::Finding. O(n) time in the message length.
    #: (?Array[Symbol] rules) -> Array[Words::Finding]
    def findings(rules = @rules)
      rules.flat_map { |rule| send(:"#{rule}_findings") }
    end

    private

    #: () -> bool
    def generated? = GENERATED.match?(subject)

    #: () -> Array[Words::Finding]
    def conventional_findings
      generated? || subject.match?(/\A#{Regexp.union(@types)}(?:\([\w.\/-]+\))?!?: \S/) ? [] : [Words::Finding.new(:conventional, 1, subject)]
    end

    #: () -> Array[Words::Finding]
    def length_findings
      generated? || subject.size <= @subject_limit ? [] : [Words::Finding.new(:length, 1, "#{subject.size} characters, limit #{@subject_limit}")]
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
