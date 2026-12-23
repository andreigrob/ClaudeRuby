require "tmpdir"
require_relative "../command"
require_relative "../text"

module ClaudeRuby
  module Uml
    # Boundary to the Mermaid CLI (mmdc): renders one diagram, or raises with the CLI's error.
    module Mmdc
      NAMES = Gem.win_platform? ? %w[mmdc.cmd mmdc.exe] : %w[mmdc] #: Array[String]
      PUPPETEER_CONFIG = "CLAUDE_RB_MMDC_PUPPETEER_CONFIG" #: String
      INSTALL = "npm install -g @mermaid-js/mermaid-cli" #: String
      ERROR_LINES = 4 #: Integer

      #: (String source) -> void
      def self.render(source)
        Dir.mktmpdir do |dir|
          input = File.join(dir, "diagram.mmd")
          ClaudeRuby::Text.write(input, source)
          output, status = Command.combined(command!, *arguments(input, File.join(dir, "diagram.svg")))
          raise RenderError, error_text(output) unless status == 0
        end
      end

      # The first Mermaid CLI on the search path, or nil. O(p * n) time for p path entries and n names.
      #: (?String search_path) -> String?
      def self.command(search_path = ENV.fetch("PATH", ""))
        search_path.split(File::PATH_SEPARATOR).product(NAMES)
                   .map { |dir, name| File.join(dir, name) }
                   .find { |file| File.file?(file) && File.executable?(file) }
      end

      #: () -> String
      def self.command!
        command or raise RenderError, "mmdc is not on PATH; install it with #{INSTALL}"
      end

      # The mmdc arguments; a puppeteer config file (for example one that turns off the Chrome sandbox) is passed with -p.
      #: (String input, String output, ?String? config) -> Array[String]
      def self.arguments(input, output, config = ENV[PUPPETEER_CONFIG])
        ["-q", "-i", input, "-o", output] + (config ? ["-p", config] : [])
      end

      #: (String output) -> String
      def self.error_text(output)
        lines = output.lines
        start = lines.index { |line| line.start_with?("Error") } || 0
        lines.drop(start).first(ERROR_LINES).join.strip
      end
    end
  end
end
