module ClaudeRuby
  # The lines that differ between two texts, such as a program's help before and after a change.
  class Diff
    # One differing line: "-" for a line only in the first text, "+" for one only in the second, and "~" when
    # the texts differ only in their final newline. Line numbers count from 1 in the text the line belongs to.
    # @rbs skip
    Change = Data.define(:sign, :line, :text)

    # One line that differs.
    class Change
      #: () -> String
      def to_s = "#{sign}#{line}: #{text}"
    end

    # The changes that turn before into after, in order; empty when the texts are equal byte for byte.
    # O(n·m) time and space, n and m lines: the longest common subsequence (dynamic programming).
    #: (String before, String after) -> Array[Change]
    def self.lines(before, after)
      return [] if before == after

      changes = walk(before.lines(chomp: true), after.lines(chomp: true))
      changes.empty? ? [Change.new("~", before.lines.size, "the final newline differs")] : changes
    end

    #: (Array[String] old, Array[String] new) -> Array[Change]
    def self.walk(old, new)
      kept = common_lengths(old, new)
      changes = [] #: Array[Change]
      i = j = 0
      while i < old.size || j < new.size
        if i < old.size && j < new.size && old[i] == new[j]
          i += 1
          j += 1
        elsif j == new.size || (i < old.size && kept[i + 1][j] >= kept[i][j + 1])
          changes << Change.new("-", i + 1, old[i])
          i += 1
        else
          changes << Change.new("+", j + 1, new[j])
          j += 1
        end
      end
      changes
    end

    # kept[i][j] is the length of the longest common subsequence of old[i..] and new[j..].
    #: (Array[String] old, Array[String] new) -> Array[Array[Integer]]
    def self.common_lengths(old, new)
      kept = Array.new(old.size + 1) { Array.new(new.size + 1, 0) }
      (old.size - 1).downto(0) do |i|
        (new.size - 1).downto(0) do |j|
          kept[i][j] = old[i] == new[j] ? kept[i + 1][j + 1] + 1 : [kept[i + 1][j], kept[i][j + 1]].max
        end
      end
      kept
    end

    private_class_method :walk, :common_lengths
  end
end
