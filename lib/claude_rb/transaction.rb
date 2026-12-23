require "fileutils"
require_relative "errors"
require_relative "path"

module ClaudeRuby
  # Replaces a group of files only when every new text is in a copy and the copies pass a check, so a
  # failure changes no file. Each copy and backup is a sibling of its file, so a rename stays on one volume.
  # A file keeps its mode, and a link stays a link: the file it names is replaced.
  # O(n) time in the total size of the texts.
  class Transaction
    # texts maps each path to its new text; check gets {path => copy} and returns true when the copies
    # are correct; renamer moves a file (tests pass one that fails).
    #: (Hash[String, String] texts, ?check: _Check?, ?renamer: _Renamer) -> void
    def initialize(texts, check: nil, renamer: File.method(:rename))
      @texts = texts
      @check = check
      @renamer = renamer
    end

    # Writes the copies, checks them, then moves every copy into place, or restores every original.
    #: () -> void
    def commit
      copies = @texts.to_h { |path, text| [path, write_copy(path, text)] }
      verify(copies)
      replace(copies)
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

    # Backs up each original, moves its copy into place, and on any failure restores the files already moved.
    #: (Hash[String, String] copies) -> void
    def replace(copies)
      moved = [] #: Array[[String, String?]]
      begin
        copies.each do |name, copy|
          path = Path.target(name)
          backup = File.exist?(path) ? sibling(path, "bak") : nil
          @renamer.call(path, backup) if backup
          moved << [path, backup]
          @renamer.call(copy, path)
        end
      rescue StandardError
        restore(moved)
        raise
      end
      moved.each { |_, backup| remove(backup) if backup }
    end

    #: (Array[[String, String?]] moved) -> void
    def restore(moved)
      moved.reverse_each do |path, backup|
        backup ? File.rename(backup, path) : remove(path)
      end
    end

    #: (String path, String kind) -> String
    def sibling(path, kind)
      folder, name = File.split(Path.target(path))
      File.join(folder, ".#{name}.claude_rb-#{Process.pid}.#{kind}")
    end

    #: (String path) -> void
    def remove(path)
      File.delete(path) if File.exist?(path)
    end
  end
end
