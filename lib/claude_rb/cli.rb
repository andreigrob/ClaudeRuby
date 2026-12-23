require_relative "text"
require_relative "commit"
require_relative "scripts"
require_relative "sync"

module ClaudeRuby
  # The `claude_rb` command: each subcommand is one row of COMMANDS, which also writes the usage.
  module Cli
    # @rbs skip
    Subcommand = Data.define(:argument, :help, :action)

    COMMANDS = {
      "commit-msg" => Subcommand.new("FILE", "checks a commit message, for use as a git commit-msg hook", lambda do |path, err|
        findings = Commit.read(path).findings
        findings.each { |finding| err.puts "commit message, #{finding}" }
        findings.empty? ? 0 : 1
      end),
      "create" => Subcommand.new("PATH", "writes standard input to a new file, in LF; fails if it exists",
                                 ->(path, _err) { Text.create(path, Text.stdin) && 0 }),
      "script" => Subcommand.new("PROJECT/PURPOSE", "saves standard input as a new time-stamped script under $CLAUDE_RB_SCRIPTS, or scripts/ without it, and prints its path",
                                 lambda do |target, _err|
                                   path = Scripts.save(target, Text.stdin)
                                   $stdout.binmode
                                   $stdout.write("#{path}\n")
                                   0
                                 end),
      "sync" => Subcommand.new("FOLDER", "commits what changed in a Git repository and pushes it, when its checks pass",
                               ->(folder, _err) { Sync.new(folder).run && 0 }),
      "write" => Subcommand.new("PATH", "writes standard input to a file, in LF, replacing it",
                                ->(path, _err) { Text.write(path, Text.stdin) && 0 })
    }.freeze #: Hash[String, Subcommand]

    # The refusals that a user can act on; any other error is a defect and keeps its backtrace.
    REFUSALS = [ArgumentError, EditError, Command::Error, Gh::Error, Repository::Error, Sync::Error, SystemCallError].freeze #: Array[singleton(StandardError)]

    # Runs one subcommand and returns its exit status; a wrong call prints the usage and returns 2, and a
    # refused one prints its reason on one line and returns 1.
    #: (Array[String] argv, ?err: _Output) -> Integer
    def self.run(argv, err: $stderr)
      name, argument, *rest = argv
      subcommand = COMMANDS[name]
      return usage(err) unless subcommand && argument && rest.empty?

      subcommand.action.call(argument, err)
    rescue *REFUSALS => error
      err.puts "claude_rb #{name}: #{one_line(error.message)}"
      1
    end

    # Drops the name of the system function that Ruby adds to a file error (" @ rb_sysopen - ").
    #: (String message) -> String
    def self.one_line(message) = message.sub(/ @ \w+ - /, ": ").split("\n").map(&:strip).join(" ")

    #: (_Output err) -> Integer
    def self.usage(err)
      err.puts "usage:"
      COMMANDS.each { |name, subcommand| err.puts "  claude_rb #{name} #{subcommand.argument}  #{subcommand.help}" }
      2
    end

    private_class_method :usage, :one_line
  end
end
