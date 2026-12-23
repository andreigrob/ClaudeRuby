require_relative "../secrets"

module ClaudeRuby
  class Sync
    # Refuses outgoing text that is shaped like a secret; a finding names its place, never the value.
    class SecretCheck
      # O(n) time in the size of the changes.
      #: (Repository repository) -> Array[String]
      def findings(repository)
        repository.outgoing_lines.flat_map do |place, line|
          Secrets.findings(line).map { |finding| "#{place} is shaped like a secret (#{finding.rule.to_s.tr('_', ' ')})" }
        end
      end
    end
  end
end
