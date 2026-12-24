require_relative "../secrets"

module ClaudeRuby
  class Sync
    # Refuses outgoing text that is shaped like a secret; a finding names its place, never the value.
    class SecretCheck
      # Text with two bytes per character, a zero byte beside each letter, as UTF-16 writes it.
      WIDE = /(?:[\t -~]\0){2,}[\t -~]?/n #: Regexp
      # Text between zero bytes; a shorter one holds no secret of any shape.
      NARROW = /[^\0]{7,}/n #: Regexp

      # Commits of others are not sent again. To know all of them can take a download, so it waits for a finding.
      # O(n) time in the size of the changes.
      #: (Repository repository) -> Array[String]
      def findings(repository)
        found = scan(repository)
        found.any? && repository.learn_published ? scan(repository) : found
      end

      private

      #: (Repository repository) -> Array[String]
      def scan(repository)
        repository.outgoing_lines.flat_map do |place, line|
          rules = Secrets.findings(readings(line)).map(&:rule).uniq
          rules.map { |rule| "#{shown(place)} is shaped like a secret (#{rule.to_s.tr('_', ' ')})" }
        end
      end

      # The texts of a line: a zero byte ends one, except between the letters of a text with two bytes per character.
      #: (String line) -> String
      def readings(line)
        return line unless line.include?("\0")

        bytes = line.b
        [*bytes.scan(NARROW), *bytes.scan(WIDE).map { |text| text.to_s.delete("\0") }].join("\n")
      end

      # A place can hold the name of a file, and that name a secret.
      #: (String place) -> String
      def shown(place) = Secrets.findings(place).empty? ? place : "a file with such a name"
    end
  end
end
