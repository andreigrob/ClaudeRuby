require "fileutils"
require_relative "errors"
require_relative "busy"
require_relative "path"
require_relative "read_log"

module ClaudeRuby
  # Replaces a group of files only when every new text is in a copy and the copies pass a check, so a
  # failure changes no file. Each copy and backup is a sibling of its file, so a rename stays on one volume, and
  # one rename puts the new text in place: a reader finds the old text or the new one, never a missing file.
  # A file keeps its mode, and a link stays a link: the file it names is replaced.
  # O(n) time in the total size of the texts.
  class Transaction
    # texts maps each path to its new text; check gets {path => copy} and returns true when the copies
    # are correct; expected maps a path to the bytes it must still hold, or to nil when it must not exist;
    # renamer moves a file (tests pass one that fails).
    #: (Hash[String, String] texts, ?check: _Check?, ?expected: Hash[String, String?], ?renamer: _Renamer) -> void
    def initialize(texts, check: nil, expected: {}, renamer: self.class.method(:move))
      @texts = texts
      @check = check
      @expected = expected
      @renamer = renamer
      @id = "#{Process.pid}-#{Random.bytes(4).unpack1("H*")}" #: String
    end

    # Renames a file over another one.
    #: (String from, String to) -> void
    def self.move(from, to) = Busy.retry { File.rename(from, to) }

    # Writes the copies, checks them, then moves every copy into place, or restores every original.
    #: () -> void
    def commit
      copies = @texts.to_h { |path, text| [path, write_copy(path, text)] }
      verify(copies)
      compare
      replace(copies)
      @expected.each { |path, bytes| ReadLog.replaced(path, bytes, @texts.fetch(path)) }
    ensure
      copies&.each_value { |copy| remove(copy) }
    end

    private

    #: (String path, String text) -> String
    def write_copy(path, text)
      FileUtils.mkdir_p(File.dirname(path))
      sibling(path, "tmp").tap do |copy|
        File.binwrite(copy, text)
        File.chmod(File.stat(path).mode, copy) if File.exist?(path)
      end
    end

    #: (Hash[String, String] copies) -> void
    def verify(copies)
      return if @check.nil?

      passed = begin
        @check.call(copies)
      rescue StandardError => e
        raise EditError, "The check of #{copies.keys.join(', ')} raised #{e.class}: #{e.message}; no file was changed."
      end
      raise EditError, "The check refused the edited copies of #{copies.keys.join(', ')}; no file was changed." unless passed
    end

    #: () -> void
    def compare
      changed = @expected.reject { |path, bytes| Path.bytes(path) == bytes&.b }.keys
      raise EditError, "#{changed.join(', ')}: changed by another program since it was read; no file was changed. Run the edit again." unless changed.empty?
    end

    # Copies each original, moves its new text into place, and on any failure restores the files already moved.
    # The last file needs no copy, because nothing can fail after its move.
    #: (Hash[String, String] copies) -> void
    def replace(copies)
      backups = copies.keys[0...-1].to_a.to_h { |path| [path, back_up(path)] }
      moved = [] #: Array[String]
      begin
        copies.each do |path, copy|
          @renamer.call(copy, Path.target(path))
          moved << path
        end
      rescue StandardError
        moved.reverse_each { |path| restore(path, backups[path]) }
        raise
      end
    ensure
      backups&.each_value { |backup| remove(backup) if backup }
    end

    #: (String path) -> String?
    def back_up(path)
      return unless File.exist?(path)

      sibling(path, "bak").tap { |backup| FileUtils.cp(Path.target(path), backup, preserve: true) }
    end

    #: (String path, String? backup) -> void
    def restore(path, backup)
      backup ? self.class.move(backup, Path.target(path)) : remove(path)
    end

    #: (String path, String kind) -> String
    def sibling(path, kind)
      folder, name = File.split(Path.target(path))
      File.join(folder, ".#{name}.claude_rb-#{@id}.#{kind}")
    end

    #: (String path) -> void
    def remove(path)
      File.delete(path) if File.exist?(path)
    end
  end
end
