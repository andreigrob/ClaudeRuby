require "open3"
require "tmpdir"
require_relative "../text"

module ClaudeRuby
  module Uml
    # Boundary to the Mermaid CLI (mmdc): renders one diagram, or raises with the CLI's error.
    module Mmdc
      COMMAND = Gem.win_platform? ? "mmdc.cmd" : "mmdc"
      ERROR_LINES = 4

      def self.render(source)
        Dir.mktmpdir do |dir|
          input = File.join(dir, "diagram.mmd")
          ClaudeRuby::Text.write(input, source)
          output, status = Open3.capture2e(COMMAND, "-q", "-i", input, "-o", File.join(dir, "diagram.svg"))
          raise RenderError, error_text(output) unless status.success?
        end
      end

      def self.error_text(output)
        lines = output.lines
        start = lines.index { |line| line.start_with?("Error") } || 0
        lines[start, ERROR_LINES].join.strip
      end
    end
  end
end
