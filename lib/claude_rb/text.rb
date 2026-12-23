require "fileutils"
require_relative "errors"
require_relative "lf"
require_relative "busy"
require_relative "path"
require_relative "config"
require_relative "buffer"
require_relative "file_lock"
require_relative "read_log"
require_relative "transaction"

module ClaudeRuby
  # Reads and writes UTF-8 text files byte for byte. New text has LF newlines; an edit of a CRLF file is refused,
  # or keeps its newlines, as the setting `text: crlf` or the argument `crlf:` says.
  class Text
    KEEP_HINT = "To edit it and keep its CRLF newlines, set `text: crlf: keep` in #{Config::FILE}, or pass crlf: :keep." #: String

    # The text of the file. A later Text.write of the file is refused if it has changed since the last read, also by an edit of this process.
    #: (String path) -> String
    def self.read(path)
      path = Path.from(path)
      load(path).tap { |text| ReadLog.read(path, text) }
    end

    # Yields a Buffer for one file; see edit_all.
    #: (String path, ?check: _Check?, ?crlf: Symbol?) { (Buffer) -> void } -> void
    def self.edit(path, check: nil, crlf: nil)
      edit_all(path, check:, crlf:) { |files| yield files.fetch(path) }
    end

    # Yields {path => Buffer} for a group of files. After the block, each changed text is written to a
    # copy, check gets {path => copy}, and only when every copy passes do the copies replace the
    # originals. A failed change, a failed check or a failed rename leaves every file as it was.
    # The files are locked from the read to the replace, so another edit through this gem waits; a change made by
    # a program that does not use the lock raises EditError, and is kept, also in a file of the group that the block did not change.
    # crlf: is :refuse or :keep; without it, the setting `text: crlf` of each file counts, else :refuse.
    # O(n) time in the total size of the files.
    #: (*String | Array[String] paths, ?check: _Check?, ?crlf: Symbol?) { (Hash[String, Buffer]) -> void } -> void
    def self.edit_all(*paths, check: nil, crlf: nil)
      paths = paths.flatten
      twice = paths.map { |path| Path.from(path) }.group_by { |path| Path.identity(path) }.values
                   .flat_map { |same| same.combination(2).select { |pair| Path.same?(pair.fetch(0), pair.fetch(1)) } }
      raise ArgumentError, "Give each path once: #{twice.flatten.uniq.join(', ')}." unless twice.empty?

      FileLock.hold(paths.map { |path| Path.from(path) }) do
        files = paths.to_h { |path| [path, buffer_for(Path.from(path), crlf)] }
        originals = files.transform_values(&:content)
        yield files
        changed = files.reject { |path, buffer| buffer.content == originals[path] }.keys
        next if changed.empty?

        Transaction.new(changed.to_h { |path| [Path.from(path), files.fetch(path).content] }, check:,
                        expected: originals.transform_keys { |path| Path.from(path) }).commit
      end
    end

    # Creates a file; of several programs that create it at once, one succeeds.
    #: (String path, String text) -> void
    def self.create(path, text)
      path = Path.from(path)
      FileUtils.mkdir_p(File.dirname(path)) # the lock of a file needs its folder
      FileLock.hold([path]) do
        raise EditError, "#{path}: already exists; use Text.edit or Text.write." if File.exist?(path)

        Transaction.new({ path => Lf.lf(text) }, expected: { path => nil }).commit
      end
    end

    # Creates or replaces the whole file, in LF; crlf: :keep writes the newlines of the text as they are.
    # Raises EditError when this process read the file and it has changed since, also by an edit of this process.
    #: (String path, String text, ?crlf: Symbol?) -> void
    def self.write(path, text, crlf: nil)
      path = Path.from(path)
      Config.choice([crlf], [:keep], "crlf mode of a write") if crlf
      text = Lf.lf(text) unless crlf
      FileUtils.mkdir_p(File.dirname(path))
      FileLock.hold([path]) do
        seen = ReadLog.seen(path)
        current = Path.bytes(path) if seen
        raise EditError, "#{path}: changed since this process read it; nothing was written. Read it again, or change it with Text.edit." if current && ReadLog.digest(current) != seen

        Transaction.new({ path => text }, expected: seen ? { path => current } : {}).commit
        ReadLog.read(path, text) if seen
      end
    end

    #: (*String | Array[String] paths) -> void
    def self.lf!(*paths)
      with_cr = paths.flatten.select { |path| load(Path.from(path)).include?("\r") }
      raise EditError, "These files contain CR: #{with_cr.join(', ')}; convert them to LF." unless with_cr.empty?
    end

    # The text sent to standard input, read as bytes, in UTF-8, with CRLF turned into LF, so a heredoc can
    # carry text into a script without a temporary file. O(n) in the input's size.
    #: (?IO | StringIO input) -> String
    def self.stdin(input = $stdin)
      input.binmode
      text = input.read.to_s.force_encoding(Encoding::UTF_8)
      raise EditError, "standard input: not valid UTF-8; send UTF-8 text." unless text.valid_encoding?

      Lf.lf(text)
    end

    # Lines `range` of the file, counted from 1, with their newlines; an endless range reads to the end.
    # O(n) in the file's size.
    #: (String path, Range[Integer] range) -> String
    def self.lines(path, range)
      all = load(Path.from(path)).tap { |text| ReadLog.read_part(Path.from(path), text) }.lines
      last = range.end || all.size
      unless range.begin.between?(1, all.size) && last.between?(range.begin, all.size)
        raise ArgumentError, "#{Path.from(path)}: lines #{range} are outside 1..#{all.size}."
      end

      all.drop(range.begin - 1).first(last - range.begin + 1).join
    end

    #: (String path) -> String
    def self.load(path)
      text = Busy.retry { File.binread(path) }.force_encoding(Encoding::UTF_8)
      raise EditError, "#{path}: not valid UTF-8; edit it with a tool that knows its encoding." unless text.valid_encoding?

      text
    end

    #: (String path, Symbol? crlf) -> Buffer
    def self.buffer_for(path, crlf)
      text = load(path)
      return Buffer.new(path, text) unless text.include?("\r")

      mode, = Config.choice([crlf || Config.for(path, "text")["crlf"] || :refuse], Config::CRLF_MODES, "crlf mode")
      raise EditError, "#{path}: contains CR (see `git ls-files --eol`). #{KEEP_HINT}" if mode == :refuse
      raise EditError, "#{path}: mixes LF and CRLF newlines; convert it to one kind first." unless text.gsub("\r\n", "").count("\r\n").zero?

      Buffer.new(path, Lf.lf(text), newline: "\r\n")
    end
    private_class_method :load, :buffer_for
  end
end
