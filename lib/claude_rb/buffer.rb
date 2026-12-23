module ClaudeRuby
  # The text of one file while Text.edit runs. Each change checks how often its anchor occurs,
  # so an edit never lands in the wrong place or silently does nothing.
  class Buffer
    PREVIEW_LENGTH = 80 #: Integer

    attr_reader :text #: String

    # `text` has LF newlines; `newline` is the one of the file.
    #: (String path, String text, ?newline: String) -> void
    def initialize(path, text, newline: "\n")
      @path = path
      @text = text.dup
      @newline = newline
    end

    # The text with the newlines of the file.
    #: () -> String
    def content = @newline == "\n" ? text : text.gsub("\n", @newline)

    # Replaces each match of anchor (String or Regexp) with replacement, used literally,
    # or with the block's result; the block gets the MatchData.
    #: (String | Regexp anchor, ?String? replacement, ?count: Integer) ?{ (MatchData) -> _ToS } -> String
    def replace(anchor, replacement = nil, count: 1, &block)
      replacer = replacer_for(replacement, block)
      require_count(anchor, count)
      @text = @text.gsub(anchor) { Lf.lf(replacer.call(_ = Regexp.last_match)) }
    end

    # Replaces each whole line whose text, without leading and trailing blanks, equals line.
    # Each non-empty line of replacement gets the matched line's indentation, so neither the
    # anchor nor the replacement needs counted spaces.
    #: (String line, String replacement, ?count: Integer) -> String
    def replace_line(line, replacement, count: 1)
      replace(line_pattern(line), count: count) { |match| indent(replacement, match[1].to_s) }
    end

    # Inserts addition as whole lines before each line that matches as in replace_line, with that line's
    # indentation.
    #: (String line, String addition, ?count: Integer) -> String
    def insert_before_line(line, addition, count: 1)
      replace(line_pattern(line), count: count) { |match| "#{indent(addition, match[1].to_s)}\n#{match[0]}" }
    end

    # Inserts addition as whole lines after each line that matches as in replace_line, with that line's
    # indentation.
    #: (String line, String addition, ?count: Integer) -> String
    def insert_after_line(line, addition, count: 1)
      replace(line_pattern(line), count: count) { |match| "#{match[0]}\n#{indent(addition, match[1].to_s)}" }
    end

    #: (String | Regexp anchor, String addition, ?count: Integer) -> String
    def insert_after(anchor, addition, count: 1)
      replace(anchor, count: count) { |match| "#{match[0]}#{addition}" }
    end

    #: (String | Regexp anchor, String addition, ?count: Integer) -> String
    def insert_before(anchor, addition, count: 1)
      replace(anchor, count: count) { |match| "#{addition}#{match[0]}" }
    end

    #: (String | Regexp anchor, ?count: Integer) -> String
    def delete(anchor, count: 1)
      replace(anchor, "", count: count)
    end

    private

    # The pattern of a whole line whose text, without leading and trailing blanks, equals line; group 1 is
    # its indentation.
    #: (String line) -> Regexp
    def line_pattern(line)
      raise ArgumentError, "Give one line without a newline; use replace for several lines." if line.include?("\n")
      raise ArgumentError, "The line is empty; give text that occurs in the file." if line.strip.empty?

      /^([ \t]*)#{Regexp.escape(line.strip)}[ \t]*$/
    end

    #: (String text, String prefix) -> String
    def indent(text, prefix)
      text.chomp.split("\n", -1).map { |row| row.empty? ? row : prefix + row }.join("\n")
    end

    #: (String? replacement, (^(MatchData) -> _ToS)? block) -> ^(MatchData) -> _ToS
    def replacer_for(replacement, block)
      raise ArgumentError, "Give a replacement or a block, not both." if replacement && block
      raise ArgumentError, "Give a replacement or a block." unless replacement || block

      block || ->(_match) { replacement }
    end

    #: (String | Regexp anchor, Integer expected) -> void
    def require_count(anchor, expected)
      unless anchor.is_a?(String) || anchor.is_a?(Regexp)
        raise ArgumentError, "#{@path}: the anchor is #{anchor.inspect}, not a String or Regexp. " \
                             "A lookup such as text[/pattern/] returns nil when nothing matches; check the pattern."
      end
      raise ArgumentError, "The anchor is empty; give text that occurs in the file." if anchor == ""

      found = @text.scan(_ = anchor).size # String#scan has one overload per anchor type
      return if found == expected

      raise EditError, "#{@path}: expected #{expected} match(es) of #{preview(anchor)}, found #{found}. " \
                       "Give a longer anchor or the right count:."
    end

    #: (String | Regexp anchor) -> String
    def preview(anchor)
      anchor.is_a?(Regexp) ? anchor.inspect : anchor[0, PREVIEW_LENGTH].inspect
    end
  end
end
