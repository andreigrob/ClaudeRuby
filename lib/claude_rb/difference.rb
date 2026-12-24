require "digest"

module ClaudeRuby
  # The text of a Git patch, and the ID of what it changes. The ID covers every byte of the changed lines and of the
  # lines around them, the paths and the modes. It leaves out what another base commit changes: the line numbers and
  # the blob IDs.
  class Difference
    # `patch` is the output of Git with every file as text, unchanged and in binary.
    #: (String patch) -> void
    def initialize(patch)
      @patch = patch
    end

    # The ID, or nil when nothing changes. O(n) time in the size of the patch.
    #: () -> String?
    def id
      return if @patch.empty?

      digest = Digest::SHA256.new
      each_part { |part| digest << part }
      digest.hexdigest
    end

    private

    # The lines that count. A line of a file starts with a blank, + or - in a patch, so it cannot stand for a header.
    #: () { (String) -> void } -> void
    def each_part
      @patch.each_line("\n") do |line|
        if line.start_with?("@@ ") then yield "@@\n"
        elsif line.start_with?("index ") then yield "mode#{line[/ \d+\n\z/n]}"
        else yield line
        end
      end
    end
  end
end
