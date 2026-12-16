module ClaudeRuby
  # Ruby on Windows does not understand Git Bash paths such as /c/work; scripts often get them from $PWD.
  module Path
    DRIVE_PREFIX = %r{\A/([a-zA-Z])(?=/|\z)}

    def self.from(path)
      path.to_s.sub(DRIVE_PREFIX) { "#{Regexp.last_match(1).upcase}:" }
    end
  end
end
