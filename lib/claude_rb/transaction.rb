require "fileutils"
require_relative "errors"
require_relative "busy"
require_relative "path"

module ClaudeRuby
  # Replaces a group of files only when every new text is in a copy and the copies pass a check, so a
  # failure changes no file. Each copy and backup is a sibling of its file, so a rename stays on one volume, and
  # one rename puts the new text in place: a reader finds the old text or the new one, never a missing file.
  # A file keeps its mode, and a link stays a link: the file it names is replaced.
  # O(n) time in the total size of the texts.
  class Transaction
    # texts maps each path to its new text; check gets {path => copy} and returns true when the copies
    # are correct; expected maps a path, also one without a new text, to the bytes it must
    # still hold, or to nil when it must not exist;
    # renamer moves a file (tests pass one that fails).
    #: (Hash[String, String] texts, ?check: _Check?, ?expected: Hash[String, String?], ?renamer: _Renamer) -> void
    def initialize(texts, check: nil, expected: {}, renamer: self.class.method(:move))
      @texts = texts
      @check = check
      @expected = expected
      @renamer = renamer
      @id = Random.rand(0xffffff).to_s(36) #: String
    end

    # Renames a file over another one. Windows refuses this as long as a program has that file open, such as a log
    # viewer; most of them let the file be renamed, so it is moved aside. The file is then missing for a moment.
    #: (String from, String to) -> void
    def self.move(from, to)
      mode = File.stat(to).mode if File.file?(to)
      Busy.retry { File.rename(from, to) }
    rescue Errno::EACCES
      raise unless mode

      begin
        move_aside(from, to)
      rescue SystemCallError
        File.chmod(mode, to) # a refused rename can clear the read-only mark on Windows
        raise
      end
    end

    #: (String from, String to) -> void
    def self.move_aside(from, to)
      aside = "#{from.delete_suffix(".tmp").delete_suffix(".bak")}.old"
      File.rename(to, aside)
      begin
        File.rename(from, to)
      rescue SystemCallError
        put_back(aside, to)
        raise
      end
      clean_up(aside)
    end

    #: (String aside, String to) -> void
    def self.put_back(aside, to)
      File.rename(aside, to)
    rescue SystemCallError
      raise EditError, "#{to}: could not be replaced, and its original could not be put back; it is in #{aside}."
    end

    # Deletes a file of this class. A copy that stays behind must not hide a result or another error.
    #: (String path) -> void
    def self.clean_up(path)
      File.delete(path) if File.exist?(path)
    rescue SystemCallError
      nil
    end
    private_class_method :move_aside, :put_back

    # Writes the copies, checks them, then moves every copy into place, or restores every original.
    # Thread#raise and Timeout wait while files are written and replaced, but not during the check.
    #: () -> void
    def commit
      copies = @texts.keys.to_h { |path| [path, sibling(path, "tmp")] }
      uninterrupted { copies.each { |path, copy| write_copy(path, copy) } }
      verify(copies)
      uninterrupted do
        compare
        replace(copies)
      end
    ensure
      uninterrupted { copies&.each_value { |copy| self.class.clean_up(copy) } }
    end

    private

    #: () { () -> void } -> void
    def uninterrupted = Thread.handle_interrupt(Object => :never) { yield }


    #: (String path, String copy) -> void
    def write_copy(path, copy)
      FileUtils.mkdir_p(File.dirname(path))
      File.binwrite(copy, @texts.fetch(path))
      File.chmod(File.stat(path).mode, copy) if File.exist?(path)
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

    # Copies each original, moves its new text into place, and on any failure puts the originals back. Ctrl-C can
    # arrive at any place, so a copy that is gone, and not a list, tells which files were moved. An original that
    # cannot be put back stays in its backup, and EditError names it.
    # The last file needs no backup: when it is moved, the whole group is changed.
    #: (Hash[String, String] copies) -> void
    def replace(copies)
      created = copies.keys.reject { |path| File.exist?(path) }
      begin
        copies.keys[0...-1].to_a.each { |path| back_up(path) unless created.include?(path) }
        copies.each { |path, copy| @renamer.call(copy, Path.target(path)) }
      rescue Exception # also an interrupt
        moved = copies.reject { |_, copy| File.exist?(copy) }.keys
        moved = moved.first(0) if moved.size == copies.size # the change is complete
        lost = moved.reverse.reject { |path| restored?(path, created) }
        remove_backups(copies.keys - lost)
        raise if lost.empty?

        raise EditError, "#{lost.join(', ')}: holds the new text, because the original could not be put back; it is in #{lost.map { |path| sibling(path, "bak") }.join(', ')}."
      end
      remove_backups(copies.keys)
    end

    #: (String path) -> void
    def back_up(path)
      FileUtils.cp(Path.target(path), sibling(path, "bak"), preserve: true)
    end

    #: (String path, Array[String] created) -> bool
    def restored?(path, created)
      backup = sibling(path, "bak")
      if created.include?(path)
        remove(path)
      else
        @renamer.call(backup, Path.target(path))
      end
      true
    rescue SystemCallError, EditError
      false
    end

    #: (Array[String] paths) -> void
    def remove_backups(paths) = paths.each { |path| self.class.clean_up(sibling(path, "bak")) }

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
