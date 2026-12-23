module ClaudeRuby
  # Ruby on Windows does not understand Git Bash paths such as /c/work; scripts often get them from $PWD.
  module Path
    DRIVE_PREFIX = %r{\A/([a-zA-Z])(?=/|\z)} #: Regexp

    #: (_ToS) -> String
    def self.from(path)
      path.to_s.sub(DRIVE_PREFIX) { "#{Regexp.last_match(1).to_s.upcase}:" }
    end

    # The file that a path names, through every link; the path itself when there is no such file.
    #: (String path) -> String
    def self.target(path) = File.exist?(path) ? File.realpath(path) : path
  end
end
