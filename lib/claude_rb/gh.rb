require "json"
require "open3"
require_relative "lf"

module ClaudeRuby
  # The one boundary to the GitHub CLI (`gh`). Tests pass an object with the same `run` method.
  class Gh
    class Error < StandardError; end

    # command is the program and its fixed arguments; tests pass a stand-in.
    def initialize(command = ["gh"])
      @command = command
    end

    # Runs gh and returns its standard output; `input` goes to its standard input with LF newlines
    # (Open3 writes it in binary mode, so Windows adds no CR).
    # Raises Error with the command and gh's message when gh fails.
    def run(*args, input: nil)
      output, error, status = Open3.capture3(*@command, *args, stdin_data: Lf.lf(input.to_s))
      raise Error, "gh #{args.join(' ')} failed: #{error.strip}" unless status.success?

      output
    end

    def json(*args) = JSON.parse(run(*args))
  end
end
