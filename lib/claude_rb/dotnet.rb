require "open3"
require_relative "text"

module ClaudeRuby
  # The one boundary to the `dotnet` CLI: Release builds and test runs that keep their whole log.
  module Dotnet
    # status is dotnet's exit status, summary the line that reports the outcome, log the whole output in LF.
    Result = Data.define(:status, :summary, :log) do
      def success? = status.zero?
    end

    SUMMARY = /^(?:\s*(?:Passed!|Failed!)\s+-.*|Build succeeded\.|Build FAILED\.|.*\d+ Error\(s\))$/

    # Builds the project in Release and saves the log; a failed build is a Result, not an exception.
    def self.build(project, log:, command: ["dotnet"])
      run(command, ["build", project, "-c", "Release"], log)
    end

    # Runs the built tests of the project that match the filter, with a trx logger, and saves the log.
    def self.test(project, filter:, trx:, log:, command: ["dotnet"])
      run(command, ["test", project, "-c", "Release", "--no-build", "--filter", filter,
                    "--logger", "trx;LogFileName=#{File.expand_path(trx)}"], log)
    end

    # O(size of the output).
    def self.run(command, args, log)
      output, status = Open3.capture2e(*command, *args, binmode: true)
      text = Lf.lf(output.force_encoding(Encoding::UTF_8))
      Text.write(log, text)
      summary = text.lines(chomp: true).reverse_each.find { |line| line.match?(SUMMARY) } || text.lines(chomp: true).last.to_s
      Result.new(status: status.exitstatus, summary: summary.strip, log: text)
    end
    private_class_method :run
  end
end
