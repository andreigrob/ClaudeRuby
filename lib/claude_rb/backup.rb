require_relative "config"
require_relative "file_lock"
require_relative "sync"
require_relative "backup/copies"

module ClaudeRuby
  # Copies the unfinished work of a Git repository to a remote, when the checks of `sync:` pass: every local branch,
  # the own commits of detached worktrees, and the uncommitted changes of every worktree. It changes no branch, no
  # index and no file.
  class Backup
    # Raised when a check refuses the work, or the remote a branch; the message names every one.
    class Error < StandardError; end

    # `remote` is the name or the address of a remote. `base`, or `push: base:` in the settings, is a branch of a remote
    # whose commits count as published.
    #: (String folder, String remote, ?base: String?, ?checks: Array[Symbol]?, ?gh: Gh) -> void
    def initialize(folder, remote, base: nil, checks: nil, gh: Gh.new)
      @folder = Path.from(folder) #: String
      @remote = remote
      @base = base || Config.for(folder, "push")["base"] #: String?
      @checks = Sync.checks(checks || Config.for(folder, "sync")["checks"], gh) #: Array[_SyncCheck]
    end

    # Pushes the copies, never forced, and returns the names of their branches on the remote. When a check refuses,
    # nothing is pushed. Raises Error that names the branches that the remote refused; the others are there.
    #: () -> Array[String]
    def run
      FileLock.hold([@folder]) do
        copies = Copies.new(@folder, @remote, @base)
        findings = @checks.flat_map { |check| check.findings(copies) }
        raise Error, "Nothing was pushed: #{findings.join('; ')}." unless findings.empty?

        copies.push
      end
    end
  end
end
