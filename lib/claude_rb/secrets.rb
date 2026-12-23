module ClaudeRuby
  # Finds text shaped like a secret, code blocks included. It knows the shapes in RULES only, so an empty
  # result does not prove that the text holds no secret.
  module Secrets
    # Names the rule and the line, never the value.
    # @rbs skip
    Finding = Data.define(:rule, :line)

    # A password counts only as a literal value of 8 characters or more with a digit, so that prose
    # ("password: required") and placeholders (<password>, $PASSWORD, {password}) pass.
    RULES = {
      github_token: /\bgh[pousr]_[A-Za-z0-9]{30,}|\bgithub_pat_[A-Za-z0-9_]{30,}/,
      anthropic_key: /\bsk-ant-[A-Za-z0-9_-]{20,}/,
      aws_key: /\b(?:AKIA|ASIA)[0-9A-Z]{16}\b/,
      google_key: /\bAIza[0-9A-Za-z_-]{35}/,
      slack_token: /\bxox[abeoprs]-[0-9A-Za-z-]{10,}/,
      rubygems_key: /\brubygems_[a-f0-9]{40,}/,
      json_web_token: /\beyJ[\w-]{10,}\.eyJ[\w-]{10,}\.[\w-]{10,}/,
      private_key: /-----BEGIN [A-Z ]*PRIVATE KEY-----/,
      url_password: %r{://[^/\s:@]+:[^/\s:@<>{}$*]+@},
      password: /(?:password|passwd|passphrase|secret|api[_-]?key)["']?\s*[:=]\s*["']?(?=[^\s"'`]*\d)[^\s"'`<>{}$|,;()]{8,}/i
    }.freeze #: Hash[Symbol, Regexp]

    # The findings of every rule, in line order. O(n) time in the text length.
    #: (String text) -> Array[Finding]
    def self.findings(text)
      text.each_line.with_index(1).flat_map do |line, number|
        RULES.filter_map { |rule, pattern| Finding.new(rule, number) if pattern.match?(line) }
      end
    end
  end
end
