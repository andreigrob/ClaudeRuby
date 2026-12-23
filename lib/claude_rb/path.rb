require_relative "busy"

module ClaudeRuby
  # Ruby on Windows does not understand Git Bash paths such as /c/work; scripts often get them from $PWD.
  module Path
    DRIVE_PREFIX = %r{\A/([a-zA-Z])(?=/|\z)} #: Regexp

    #: (_ToS) -> String
    def self.from(path)
      path.to_s.sub(DRIVE_PREFIX) { "#{Regexp.last_match(1).to_s.upcase}:" }
    end

    # The file that a path names, through every link and by its full name; the path itself when there is no such file.
    #: (String path) -> String
    def self.target(path)
      File.absolute_path(File.realpath(path))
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

    # A name that every path to a file gives: the number of its folder on the disk, and its name there in lower case.
    # Paths to one folder can differ by links, letter case, a share or a short name; its number does not. Two files
    # can have the same name, on two disks or in other case; File.identical? tells them apart.
    # A file in a folder that does not exist yet has its full path as its name.
    #: (String path) -> String
    def self.identity(path)
      file = File.absolute_path(target(path))
      "#{File.stat(File.dirname(file)).ino}/#{File.basename(file).downcase}"
    rescue Errno::ENOENT, Errno::ENOTDIR
      file.to_s.downcase
    end

    # Whether two paths name one file; two paths without a file are the same only when they are equal.
    #: (String path, String other) -> bool
    def self.same?(path, other) = path == other || File.identical?(path, other)
  end
end
