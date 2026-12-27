require "json"
require_relative "command"

module ClaudeRuby
  # The one boundary to the GitHub CLI (`gh`). Tests pass an object with the same `run` method.
  class Gh
    # status is gh's exit status, or nil when the error did not come from a gh exit.
    class Error < StandardError
      attr_reader :status #: Integer?

      #: (?String? message, ?status: Integer?) -> void
      def initialize(message = nil, status: nil)
        super(message)
        @status = status
      end
    end

    # command is the program and its fixed arguments; tests pass a stand-in.
    #: (?Array[String] command) -> void
    def initialize(command = ["gh"])
      @command = command
    end

    # Runs gh and returns its standard output; `input` goes to its standard input with LF newlines.
    # Raises Error with the command and gh's message when gh fails.
    #: (*String args, ?input: String?) -> String
    def run(*args, input: nil)
      Command.bytes(*@command, *args, input: input.to_s).force_encoding(Encoding::UTF_8)
    rescue Command::Failure => error
      raise Error.new("gh #{args.join(' ')} failed: #{error.reason}", status: error.status)
    rescue Command::Missing
      raise Error, "gh was not found; install the GitHub CLI from https://cli.github.com, and run gh auth login."
    end

    # Runs gh and parses its output. Raises Error also for an output that is not JSON, such as the page of another server.
    #: (*String args, ?input: String?) -> untyped
    def json(*args, input: nil)
      JSON.parse(run(*args, input:))
    rescue JSON::ParserError
      raise Error, "gh #{args.join(' ')} did not answer in JSON."
    end
  end
end
