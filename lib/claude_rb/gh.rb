require "json"
require "open3"

module ClaudeRuby
  # The one boundary to the GitHub CLI (`gh`). Tests pass an object with the same `run` method.
  class Gh
    class Error < StandardError; end

    # Runs gh and returns its standard output; `input` goes to its standard input.
    # Raises Error with the command and gh's message when gh fails.
    def run(*args, input: nil)
      output, error, status = Open3.capture3("gh", *args, stdin_data: input.to_s)
      raise Error, "gh #{args.join(' ')} failed: #{error.strip}" unless status.success?

      output
    end

    def json(*args) = JSON.parse(run(*args))
  end
end
