require_relative "config"
require_relative "lf"
require_relative "text"
require_relative "words"

module ClaudeRuby
  # The text of an issue, a pull request body or a comment, checked before it is sent.
  # A draft always holds LF newlines, whatever the newlines of its source.
  class Draft
    class Error < StandardError; end

    TITLE_LABEL = /\A(?:#+[ \t]*|Title:[ \t]*)/ #: Regexp

    # A title and a body, as an issue or a pull request needs them.
    # @rbs skip
    Post = Data.define(:title, :body)

    # A title and a body, read from a draft file.
    class Post
      # Reads a file whose first line is the title (a leading "# " or "Title: " is dropped)
      # and whose next non-blank line starts the body. O(n) in the file length.
      #: (String path, ?rules: Array[Symbol]) -> Post
      def self.read(path, rules: Draft.rules_for(path))
        first, rest = Lf.lf(Text.read(path)).split("\n", 2)
        new(title: first.to_s.sub(TITLE_LABEL, "").strip, body: Draft.new(rest.to_s.sub(/\A(?:[ \t]*\n)+/, ""), rules:))
      end
    end

    attr_reader :text #: String
    attr_reader :rules #: Array[Symbol]

    #: (String path, ?rules: Array[Symbol]) -> Draft
    def self.read(path, rules: rules_for(path)) = new(Text.read(path), rules:)

    # The Words rules that `draft: rules:` in `.claude_rb.yml` names for the file, or all of them.
    #: (String path) -> Array[Symbol]
    def self.rules_for(path) = Config.choice(Config.for(path, "draft")["rules"] || Words::RULES.keys, Words::RULES.keys, "draft rule")

    # `rules` names the Words rules that apply; a repository that allows attribution lines leaves that rule out.
    #: (String text, ?rules: Array[Symbol]) -> void
    def initialize(text, rules: Words::RULES.keys)
      @text = Lf.lf(text)
      @rules = rules
    end

    #: () -> Array[Words::Finding]
    def findings = Words.findings(text, rules:)

    # Returns self when the draft has no finding; raises Error with every finding otherwise.
    #: () -> self
    def clean!
      found = findings
      raise Error, found.join("\n") unless found.empty?

      self
    end

    # A new draft with each placeholder replaced by value, used literally. Raises Error unless the
    # placeholder occurs exactly count times, so a typo cannot leave a placeholder in a post. O(n).
    #: (String placeholder, String value, ?count: Integer) -> Draft
    def fill(placeholder, value, count: 1)
      found = text.scan(placeholder).size
      raise Error, "expected #{count} of #{placeholder.inspect} in the draft, found #{found}; correct the placeholder or count:." unless found == count

      Draft.new(text.gsub(placeholder) { value }, rules:)
    end

    # Whether GitHub stored this draft: the same bytes, apart from one trailing "\n" (chomp would also hide a CR).
    #: (String? posted) -> bool
    def stored_as?(posted) = posted.to_s.delete_suffix("\n") == text.delete_suffix("\n")
  end
end
