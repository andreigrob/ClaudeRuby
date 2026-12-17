module ClaudeRuby
  # The text of one file while Text.edit runs. Each change checks how often its anchor occurs,
  # so an edit never lands in the wrong place or silently does nothing.
  class Buffer
    PREVIEW_LENGTH = 80

    attr_reader :text

    def initialize(path, text)
      @path = path
      @text = text.dup
    end

    # Replaces each match of anchor (String or Regexp) with replacement, used literally,
    # or with the block's result; the block gets the MatchData.
    def replace(anchor, replacement = nil, count: 1, &block)
      replacer = replacer_for(replacement, block)
      require_count(anchor, count)
      @text = @text.gsub(anchor) { Lf.lf(replacer.call(Regexp.last_match)) }
    end

    # Replaces each whole line whose text, without leading and trailing blanks, equals line.
    # Each non-empty line of replacement gets the matched line's indentation, so neither the
    # anchor nor the replacement needs counted spaces.
    def replace_line(line, replacement, count: 1)
      raise ArgumentError, "Give one line without a newline; use replace for several lines." if line.include?("\n")
      raise ArgumentError, "The line is empty; give text that occurs in the file." if line.strip.empty?

      pattern = /^([ \t]*)#{Regexp.escape(line.strip)}[ \t]*$/
      replace(pattern, count: count) { |match| indent(replacement, match[1]) }
    end

    def insert_after(anchor, addition, count: 1)
      replace(anchor, count: count) { |match| match[0] + addition }
    end

    def insert_before(anchor, addition, count: 1)
      replace(anchor, count: count) { |match| addition + match[0] }
    end

    def delete(anchor, count: 1)
      replace(anchor, "", count: count)
    end

    private

    def indent(text, prefix)
      text.chomp.split("\n", -1).map { |row| row.empty? ? row : prefix + row }.join("\n")
    end

    def replacer_for(replacement, block)
      raise ArgumentError, "Give a replacement or a block, not both." if replacement && block
      raise ArgumentError, "Give a replacement or a block." unless replacement || block

      block || ->(_match) { replacement }
    end

    def require_count(anchor, expected)
      unless anchor.is_a?(String) || anchor.is_a?(Regexp)
        raise ArgumentError, "#{@path}: the anchor is #{anchor.inspect}, not a String or Regexp. " \
                             "A lookup such as text[/pattern/] returns nil when nothing matches; check the pattern."
      end
      raise ArgumentError, "The anchor is empty; give text that occurs in the file." if anchor == ""

      found = @text.scan(anchor).size
      return if found == expected

      raise EditError, "#{@path}: expected #{expected} match(es) of #{preview(anchor)}, found #{found}. " \
                       "Give a longer anchor or the right count:."
    end

    def preview(anchor)
      anchor.is_a?(Regexp) ? anchor.inspect : anchor[0, PREVIEW_LENGTH].inspect
    end
  end
end
