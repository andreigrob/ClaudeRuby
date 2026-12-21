module ClaudeRuby
  # Text written by these helpers always uses LF newlines.
  module Lf
    #: (_ToS) -> String
    def self.lf(text)
      text.to_s.gsub(/\r\n?/, "\n")
    end
  end
end
