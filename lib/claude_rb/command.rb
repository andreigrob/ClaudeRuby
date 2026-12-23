require "open3"
require_relative "errors"
require_relative "lf"

module ClaudeRuby
  # Runs a program and returns what it printed as LF text: the one place where the gem captures a program's
  # output, so no script redirects it into a file.
  class Command
    # Raised when the program cannot be started, fails, or prints text that is not UTF-8.
    class Error < StandardError; end

    # Raised when the program exits with a failure; the message names the command, its exit status and its
    # error output, and `reason` is the error output alone.
    class Failure < Error
      attr_reader :reason #: String

      #: (String message, String reason) -> void
      def initialize(message, reason)
        super(message)
        @reason = reason
      end
    end

    # The standard output of `command`, read as bytes, in UTF-8, with CRLF turned into LF; `input` goes to its
    # standard input.
    #: (*String command, ?chdir: String, ?input: String) -> String
    def self.capture(*command, chdir: Dir.pwd, input: "")
      text = bytes(*command, chdir:, input:).force_encoding(Encoding::UTF_8)
      raise Error, "#{command.join(' ')}: the output is not valid UTF-8." unless text.valid_encoding?

      Lf.lf(text)
    end

    # The standard output of `command` as it is, in binary: for output that can hold any encoding.
    #: (*String command, ?chdir: String, ?input: String) -> String
    def self.bytes(*command, chdir: Dir.pwd, input: "")
      raise Error, "#{command.first} cannot run in #{chdir}: the folder does not exist." unless File.directory?(chdir)

      output, error, status = Open3.capture3(*command, chdir:, stdin_data: Lf.lf(input), binmode: true)
      return output if status.success?

      reason = error.force_encoding(Encoding::UTF_8).scrub.strip
      raise Failure.new("#{command.join(' ')} exited with status #{status.exitstatus}: #{reason}", reason)
    rescue Errno::ENOENT
      raise Error, "#{command.first} was not found; install it, or add its folder to PATH."
    end
  end
end
