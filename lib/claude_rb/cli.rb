require_relative "text"
require_relative "commit"

module ClaudeRuby
  # The `claude_rb` command: each subcommand is one row of COMMANDS, which also writes the usage.
  module Cli
    Subcommand = Data.define(:argument, :help, :action)

    COMMANDS = {
      "commit-msg" => Subcommand.new("FILE", "checks a commit message, for use as a git commit-msg hook", lambda do |path, err|
        findings = Commit.new(Text.read(path)).findings(Commit.rules_from(".claude_rb.yml"))
        findings.each { |finding| err.puts "commit message, #{finding}" }
        findings.empty? ? 0 : 1
      end),
      "create" => Subcommand.new("PATH", "writes standard input to a new file, in LF; fails if it exists",
                                 ->(path, _err) { Text.create(path, Text.stdin).then { 0 } }),
      "write" => Subcommand.new("PATH", "writes standard input to a file, in LF, replacing it",
                                ->(path, _err) { Text.write(path, Text.stdin).then { 0 } })
    }.freeze

    # Runs one subcommand and returns its exit status; a wrong call prints the usage and returns 2.
    def self.run(argv, err: $stderr)
      name, argument, *rest = argv
      subcommand = COMMANDS[name]
      return usage(err) unless subcommand && argument && rest.empty?

      subcommand.action.call(argument, err)
    end

    def self.usage(err)
      err.puts "usage:"
      COMMANDS.each { |name, subcommand| err.puts "  claude_rb #{name} #{subcommand.argument}  #{subcommand.help}" }
      2
    end

    private_class_method :usage
  end
end
