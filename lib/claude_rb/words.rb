module ClaudeRuby
  # Rules for text that other people read: issues, pull requests, comments and commit messages.
  # Fenced blocks and code spans are not checked, because code may contain any word.
  module Words
    Finding = Data.define(:rule, :line, :excerpt) do
      def to_s = "line #{line}: #{rule.to_s.tr('_', ' ')} (#{excerpt})"
    end

    # Trailer names that credit a co-author or a tool. Signed-off-by is a sign-off, not attribution.
    ATTRIBUTION_TRAILERS = %w[Co-Authored-By Assisted-By Generated-By AI-Assisted].freeze

    RULES = {
      first_person: %r{\bI\b(?!/)|\b(?:[Mm]e|[Mm]y|[Mm]ine|[Ww]e|[Uu]s|[Oo]urs?)\b},
      attribution: /^\s*(?:#{ATTRIBUTION_TRAILERS.join("|")}):|(?:Generated|Made|Written|Created) (?:with|by|using) \[?Claude|noreply@anthropic\.com/i,
      placeholder: /#FOLLOWUP\b|\bTODO\b|\bTBD\b|\bXXX\b|\{\{[\w-]+\}\}/
    }.freeze
    FENCE = /\A\s*(?:```|~~~)/
    CODE_SPAN = /`[^`\n]*`/

    # The findings of the named rules, in line order. O(n) time in the text length.
    def self.findings(text, rules: RULES.keys)
      checks = rules.map { |rule| [rule, RULES.fetch(rule)] }
      prose_lines(text).flat_map do |number, line|
        checks.filter_map { |rule, pattern| (match = pattern.match(line)) && Finding.new(rule, number, match[0]) }
      end
    end

    # The lines outside fenced blocks, numbered from 1, with code spans removed.
    def self.prose_lines(text)
      fenced = false
      text.each_line(chomp: true).with_index(1).each_with_object([]) do |(line, number), lines|
        next fenced = !fenced if FENCE.match?(line)

        lines << [number, line.gsub(CODE_SPAN, "")] unless fenced
      end
    end
    private_class_method :prose_lines
  end
end
