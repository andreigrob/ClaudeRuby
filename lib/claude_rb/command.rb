require "open3"
require_relative "errors"
require_relative "lf"

module ClaudeRuby
  # Runs a program and returns what it printed as LF text: the one place where the gem captures a program's
  # output, so no script redirects it into a file.
  class Command
    # Raised when the program cannot be started, fails, or prints text that is not UTF-8.
    class Error < StandardError; end

    # Raised when the program is not installed; the message says so.
    class Missing < Error; end

    # Raised when the program exits with a failure; the message names the command, its exit status and its
    # error output, `reason` is the error output alone, and `output` is what it printed before.
    class Failure < Error
      attr_reader :reason #: String
      attr_reader :status #: Integer?
      attr_reader :output #: String

      #: (String message, String reason, Integer? status, ?String output) -> void
      def initialize(message, reason, status, output = "")
        super(message)
        @reason = reason
        @status = status
        @output = output
      end
    end

    # The standard output of `command`, read as bytes, in UTF-8, with CRLF turned into LF; `input` goes to its
    # standard input, and `env` adds variables to its environment.
    #: (*String command, ?chdir: String, ?input: String, ?env: Hash[String, String]) -> String
    def self.capture(*command, chdir: Dir.pwd, input: "", env: {})
      text = bytes(*command, chdir:, input:, env:).force_encoding(Encoding::UTF_8)
      raise Error, "#{command.join(' ')}: the output is not valid UTF-8; use Command.bytes for another encoding." unless text.valid_encoding?

      Lf.lf(text)
    end

    # The standard output of `command` as it is, in binary: for output that can hold any encoding.
    #: (*String command, ?chdir: String, ?input: String, ?env: Hash[String, String]) -> String
    def self.bytes(*command, chdir: Dir.pwd, input: "", env: {})
      program = [env, *command] #: Array[untyped]
      output, error, status = start(command, chdir) { Open3.capture3(*program, chdir:, stdin_data: Lf.lf(input), binmode: true) }
      return output if status.success?

      raise failure(command, error, status, output)
    end

    # Yields the standard output of `command` in parts, each up to `separator` and without it, in binary, while `input`
    # goes as it is to its standard input from another thread, so that neither side waits for the other: for output too
    # large to hold at once. A last part without the separator is left out, because the program did not end it. Raises
    # Failure as `bytes` does, after the parts that came before. O(n) time in the output; it holds one part at a time.
    #: (*String command, separator: String, ?chdir: String, ?input: String) { (String part) -> void } -> void
    def self.each_part(*command, separator:, chdir: Dir.pwd, input: "")
      start(command, chdir) do
        Open3.popen3(*command, chdir:) do |stdin, stdout, stderr, process|
          [stdin, stdout, stderr].each(&:binmode)
          error = Thread.new { stderr.read }
          writer = Thread.new { feed(stdin, input) }
          stdout.each_line(separator) { |part| yield part.delete_suffix(separator) if part.end_with?(separator) }
          writer.join
          status = process.value
          raise failure(command, error.value, status) unless status.success?
        end
      end
    end

    # Writes the input and closes the pipe. A program that ends before it reads everything leaves the rest: its exit
    # status says why. Any error of the pipe goes there, because Windows can raise EINVAL where Linux raises EPIPE.
    #: (IO pipe, String input) -> void
    def self.feed(pipe, input)
      pipe.write(input)
    rescue SystemCallError, IOError
      nil
    ensure
      pipe.close unless pipe.closed?
    end

    #: (Array[String] command, String error, Process::Status status, ?String output) -> Failure
    def self.failure(command, error, status, output = "")
      reason = error.force_encoding(Encoding::UTF_8).scrub.strip
      Failure.new("#{command.join(' ')} exited with status #{status.exitstatus}: #{reason}", reason, status.exitstatus, output)
    end

    # The standard output and error output of `command` in one text, in the order it printed them, in UTF-8 and
    # LF, and its exit status: for programs whose failure is a result.
    #: (*String command) -> [String, Integer?]
    def self.combined(*command)
      output, status = start(command, Dir.pwd) { Open3.capture2e(*command, binmode: true) }
      [Lf.lf(output.force_encoding(Encoding::UTF_8).scrub), status.exitstatus]
    end

    # Turns the two reasons why a program does not start into errors with a way to fix them.
    #: [T] (Array[String] command, String chdir) { () -> T } -> T
    def self.start(command, chdir)
      raise Error, "#{command.first} cannot run in #{chdir}: the folder does not exist." unless File.directory?(chdir)

      yield
    rescue Errno::ENOENT
      raise Missing, "#{command.first} was not found; install it, or add its folder to PATH."
    end
    private_class_method :start, :feed, :failure
  end
end
