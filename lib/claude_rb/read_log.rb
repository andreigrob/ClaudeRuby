require_relative "path"

module ClaudeRuby
  # What this process has read of each file, so that a whole new text is not written over a change that the
  # process has not seen. O(1) time per call after hashing the bytes, and O(f) space for f files read.
  module ReadLog
    HASHES = {} #: Hash[String, Integer]

    #: (String path, String bytes) -> void
    def self.read(path, bytes)
      HASHES[Path.identity(path)] = bytes.b.hash
    end

    # Whether the file was read by this process and now holds other bytes; a file that is gone has nothing to lose.
    #: (String path, String? bytes) -> bool
    def self.stale?(path, bytes)
      seen = HASHES[Path.identity(path)]
      !seen.nil? && !bytes.nil? && seen != bytes.b.hash
    end

    # Records a change that this process made; a read that was already old stays old.
    #: (String path, String? before, String after) -> void
    def self.replaced(path, before, after)
      read(path, after) if HASHES.key?(Path.identity(path)) && !stale?(path, before)
    end
  end
end
