require_relative "text"
require_relative "commit"
require_relative "scripts"
require_relative "sync"
require_relative "push"
require_relative "backup"

module ClaudeRuby
  # The `claude_rb` command: each subcommand is one row of COMMANDS, which also writes the usage.
  module Cli
    # @rbs skip
    Subcommand = Data.define(:argument, :help, :action)

    COMMANDS = {
      "backup" => Subcommand.new("FOLDER REMOTE", "pushes every branch and the uncommitted changes of every worktree to a remote, when the checks pass",
                                 ->(folder, remote, _err) { Backup.new(folder, remote).run; 0 }),
      "change" => Subcommand.new("FOLDER", "prints the ID of what a branch changes, with its staged changes, for a review of it",
                                 ->(folder, _err) { print_line(Push.new(folder).change) }),
      "commit-msg" => Subcommand.new("FILE", "checks a commit message, for use as a git commit-msg hook", lambda do |path, err|
        findings = Commit.read(path).findings
        findings.each { |finding| err.puts "commit message, #{finding}" }
        findings.empty? ? 0 : 1
      end),
      "create" => Subcommand.new("PATH", "writes standard input to a new file, in LF; fails if it exists",
                                 ->(path, _err) { Text.create(path, Text.stdin); 0 }),
      "push" => Subcommand.new("FOLDER", "pushes the commits of a branch to the branch of its name, when its checks pass, and prints the commit ID",
                               ->(folder, _err) { print_line(Push.new(folder).run) }),
      "script" => Subcommand.new("PROJECT/PURPOSE", "saves standard input as a new time-stamped script under $CLAUDE_RB_SCRIPTS, or scripts/ without it, and prints its path",
                                 ->(target, _err) { print_line(Scripts.save(target, Text.stdin)) }),
      "sync" => Subcommand.new("FOLDER [INCOMING...]", "commits what changed in a Git repository and pushes it, when its checks pass; merges only changes of others below the folders INCOMING, if named, without the names after !",
                               ->(folder, *incoming, _err) { Sync.new(folder, incoming: (incoming if incoming.any?)).run; 0 }),
      "write" => Subcommand.new("PATH", "writes standard input to a file, in LF, replacing it",
                                ->(path, _err) { Text.write(path, Text.stdin); 0 })
    }.freeze #: Hash[String, Subcommand]

    # The refusals that a user can act on; any other error is a defect and keeps its backtrace.
    REFUSALS = [ArgumentError, Backup::Error, EditError, Command::Error, Gh::Error, Repository::Error, Reviews::Error, Push::Error, Sync::Error, SystemCallError].freeze #: Array[singleton(StandardError)]

    # Runs one subcommand and returns its exit status; a wrong call prints the usage and returns 2, and a
    # refused one prints its reason on one line and returns 1.
    #: (Array[String] argv, ?err: _Output) -> Integer
    def self.run(argv, err: $stderr)
      name, *arguments = argv
      subcommand = COMMANDS[name]
      return usage(err) unless subcommand && takes?(subcommand.argument.split, arguments.size)

      subcommand.action.call(*arguments, err)
    rescue *REFUSALS => error
      err.puts "claude_rb #{name}: #{one_line(error.message)}"
      1
    end

    # Whether a command with these argument names can be called with so many; a last one in brackets can be left out or repeated.
    #: (Array[String] names, Integer count) -> bool
    def self.takes?(names, count) = names.last.to_s.start_with?("[") ? count >= names.size - 1 : count == names.size

    # Prints one line in LF, for a caller that reads it, and returns the exit status 0.
    #: (String text) -> Integer
    def self.print_line(text)
      $stdout.binmode
      $stdout.write("#{text}\n")
      0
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

    private_class_method :usage, :one_line, :print_line
  end
end
