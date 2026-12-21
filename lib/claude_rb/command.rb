require "open3"
require_relative "errors"
require_relative "lf"

module ClaudeRuby
  # Runs a program and returns what it printed as LF text: the one place where the gem captures a program's
  # output, so no script redirects it into a file.
  class Command
    # Raised when the program fails; the message names the command, its exit status and its error output.
    class Error < StandardError; end

    # The standard output of `command`, read as bytes, in UTF-8, with CRLF turned into LF.
    #: (*String command, ?chdir: String) -> String
    def self.capture(*command, chdir: Dir.pwd)
      output, error, status = Open3.capture3(*command, chdir:, binmode: true)
      unless status.success?
        raise Error, "#{command.join(' ')} exited with status #{status.exitstatus}: #{error.strip}"
      end

      text = output.force_encoding(Encoding::UTF_8)
      raise Error, "#{command.join(' ')}: the output is not valid UTF-8." unless text.valid_encoding?

      Lf.lf(text)
    end
  end
end
