require_relative "text"
require_relative "words"

module ClaudeRuby
  # The text of an issue, a pull request body or a comment, checked before it is sent.
  class Draft
    class Error < StandardError; end

    attr_reader :text, :rules

    def self.read(path, rules: Words::RULES.keys) = new(Text.read(path), rules:)

    # `rules` names the Words rules that apply; a repository that allows attribution lines leaves that rule out.
    def initialize(text, rules: Words::RULES.keys)
      @text = text
      @rules = rules
    end

    def findings = Words.findings(text, rules:)

    # Returns self when the draft has no finding; raises Error with every finding otherwise.
    def clean!
      found = findings
      raise Error, found.join("\n") unless found.empty?

      self
    end
  end
end
