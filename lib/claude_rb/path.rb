require_relative "busy"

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
    def self.target(path)
      File.realpath(path)
    rescue Errno::ENOENT, Errno::ENOTDIR
      path
    end

    # The bytes of the file, or nil when there is no such file.
    #: (String path) -> String?
    def self.bytes(path)
      Busy.retry { File.binread(path) }
    rescue Errno::ENOENT, Errno::ENOTDIR
      nil
    end

    # One name for a file, however a path spells it: absolute, through every link, also for a file that does not
    # exist yet. In lower case, so on a case-sensitive system two files can share a name. O(d) for d folders.
    #: (String path) -> String
    def self.identity(path)
      File.realpath(path).downcase
    rescue Errno::ENOENT, Errno::ENOTDIR, Errno::EACCES
      full = File.expand_path(path)
      parent = File.dirname(full)
      parent == full ? full.downcase : File.join(identity(parent), File.basename(full).downcase)
    end
  end
end
