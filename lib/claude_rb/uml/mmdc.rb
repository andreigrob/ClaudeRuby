require "open3"
require "tmpdir"
require_relative "../text"

module ClaudeRuby
  module Uml
    # Boundary to the Mermaid CLI (mmdc): renders one diagram, or raises with the CLI's error.
    module Mmdc
      NAMES = Gem.win_platform? ? %w[mmdc.cmd mmdc.exe] : %w[mmdc]
      PUPPETEER_CONFIG = "CLAUDE_RB_MMDC_PUPPETEER_CONFIG"
      INSTALL = "npm install -g @mermaid-js/mermaid-cli"
      ERROR_LINES = 4

      def self.render(source)
        Dir.mktmpdir do |dir|
          input = File.join(dir, "diagram.mmd")
          ClaudeRuby::Text.write(input, source)
          output, status = Open3.capture2e(command!, *arguments(input, File.join(dir, "diagram.svg")))
          raise RenderError, error_text(output) unless status.success?
        end
      end

      # The first Mermaid CLI on the search path, or nil. O(p * n) time for p path entries and n names.
      def self.command(search_path = ENV.fetch("PATH", ""))
        search_path.split(File::PATH_SEPARATOR).product(NAMES)
                   .map { |dir, name| File.join(dir, name) }
                   .find { |file| File.file?(file) && File.executable?(file) }
      end

      def self.command!
        command or raise RenderError, "mmdc is not on PATH; install it with #{INSTALL}"
      end

      # The mmdc arguments; a puppeteer config file (for example one that turns off the Chrome sandbox) is passed with -p.
      def self.arguments(input, output, config = ENV[PUPPETEER_CONFIG])
        ["-q", "-i", input, "-o", output, *(["-p", config] if config)]
      end

      def self.error_text(output)
        lines = output.lines
        start = lines.index { |line| line.start_with?("Error") } || 0
        lines[start, ERROR_LINES].join.strip
      end
    end
  end
end
