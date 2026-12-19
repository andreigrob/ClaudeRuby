require "fileutils"
require_relative "errors"
require_relative "lf"
require_relative "path"
require_relative "buffer"

module ClaudeRuby
  # Reads and writes UTF-8 text files byte for byte, writing LF newlines only.
  class Text
    class << self
      def read(path)
        path = Path.from(path)
        text = File.binread(path).force_encoding(Encoding::UTF_8)
        raise EditError, "#{path}: not valid UTF-8; edit it with a tool that knows its encoding." unless text.valid_encoding?

        text
      end

      # Yields a Buffer and writes the file once, after the block returns, only if the text changed.
      # When any change fails, the file stays as it was.
      def edit(path)
        path = Path.from(path)
        original = read(path)
        require_lf(path, original)
        buffer = Buffer.new(path, original)
        yield buffer
        File.binwrite(path, buffer.text) unless buffer.text == original
      end

      def create(path, text)
        path = Path.from(path)
        raise EditError, "#{path}: already exists; use Text.edit or Text.write." if File.exist?(path)

        write(path, text)
      end

      def write(path, text)
        path = Path.from(path)
        FileUtils.mkdir_p(File.dirname(path))
        File.binwrite(path, Lf.lf(text))
      end

      def lf!(*paths)
        with_cr = paths.flatten.select { |path| read(path).include?("\r") }
        raise EditError, "These files contain CR: #{with_cr.join(', ')}" unless with_cr.empty?
      end

      # The text sent to standard input, read as bytes, in UTF-8, with CRLF turned into LF, so a heredoc can
      # carry text into a script without a temporary file. O(n) in the input's size.
      def stdin(input = $stdin)
        input.binmode
        text = input.read.force_encoding(Encoding::UTF_8)
        raise EditError, "standard input: not valid UTF-8; send UTF-8 text." unless text.valid_encoding?

        Lf.lf(text)
      end

      # Lines `range` of the file, counted from 1, with their newlines; an endless range reads to the end.
      # O(n) in the file's size.
      def lines(path, range)
        all = read(path).lines
        last = range.end || all.size
        unless range.begin.between?(1, all.size) && last.between?(range.begin, all.size)
          raise ArgumentError, "#{Path.from(path)}: lines #{range} are outside 1..#{all.size}."
        end

        all[(range.begin - 1)..(last - 1)].join
      end

      private

      def require_lf(path, text)
        return unless text.include?("\r")

        raise EditError, "#{path}: contains CR. Check `git ls-files --eol` first: " \
                         "writing CRLF and converting committed line endings are both forbidden."
      end
    end
  end
end
