require_relative "path"

module ClaudeRuby
  # What this process has read of each file, so that a whole new text is not written over a change that the
  # process has not seen. An edit does not count as a read, because its text can hold the change of another program.
  # O(f) space for f files read.
  module ReadLog
    READS = {} #: Hash[String, Hash[String, Integer]]

    # O(n) time in the size of the bytes.
    #: (String path, String bytes) -> void
    def self.read(path, bytes)
      (READS[name(path)] ||= {})[File.absolute_path(path)] = digest(bytes)
    end

    # Records a read of some lines, which does not make an older read of the whole file current.
    #: (String path, String bytes) -> void
    def self.read_part(path, bytes)
      read(path, bytes) unless seen(path)
    end

    # The digest of what was read of the file, through this path or another one; nil when it was not read.
    # Another thread can read a file meanwhile, so it searches a copy of the table.
    # O(1) time for the path that was read, else O(s) for the s files read that have the same name.
    #: (String path) -> Integer?
    def self.seen(path)
      reads = READS[name(path)]
      return if reads.nil?

      reads.fetch(File.absolute_path(path)) { reads.to_a.find { |other, _| File.identical?(other, path) }&.last }
    end

    #: (String bytes) -> Integer
    def self.digest(bytes) = bytes.b.hash

    #: (String path) -> String
    def self.name(path) = File.basename(File.absolute_path(Path.target(path))).downcase
    private_class_method :name
  end
end
