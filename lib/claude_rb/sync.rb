require_relative "config"
require_relative "commit"
require_relative "file_lock"
require_relative "incoming"
require_relative "repository"
require_relative "sync/private_check"
require_relative "sync/secret_check"

module ClaudeRuby
  # Commits what changed in a Git repository and pushes it, when every chosen check passes. The settings
  # `message`, `checks` and `remote` come from the call, from `sync:` in `.claude_rb.yml`, or from the
  # defaults, in this order.
  class Sync
    # Raised when a check refuses the changes; the message lists every finding.
    class Error < StandardError; end

    # The checks a repository can choose: how to build each one.
    CHECKS = {
      secrets: ->(_gh) { SecretCheck.new },
      private: ->(gh) { PrivateCheck.new(gh) }
    }.freeze #: Hash[Symbol, ^(Gh) -> _SyncCheck]
    DEFAULT_CHECKS = %i[secrets].freeze #: Array[Symbol]
    DEFAULT_MESSAGE = "Update {files}" #: String

    # The named checks, or the default ones for nil.
    #: (Array[untyped]? names, Gh gh) -> Array[_SyncCheck]
    def self.checks(names, gh)
      Config.choice(Array(names || DEFAULT_CHECKS), CHECKS.keys, "sync check").map { |name| CHECKS.fetch(name).call(gh) }
    end

    # In the message, {files} stands for the path of the changed file, or for their number. `remote` says what happens
    # when others have pushed: refuse, or merge their commits. With `incoming`, a merge may bring only what Incoming
    # allows. No setting of the file holds it, because the others could change the file, and get it in their clones too.
    #: (String folder, ?message: String?, ?checks: Array[Symbol]?, ?remote: Symbol?, ?incoming: Array[String]?, ?gh: Gh) -> void
    def initialize(folder, message: nil, checks: nil, remote: nil, incoming: nil, gh: Gh.new)
      settings = Config.for(folder, "sync")
      @folder = Path.from(folder) #: String
      @message = (message || settings["message"] || DEFAULT_MESSAGE).to_s #: String
      @checks = Sync.checks(checks || settings["checks"], gh) #: Array[_SyncCheck]
      @remote = Config.choice([remote || settings["remote"] || :refuse], Config::REMOTE_MODES, "remote mode").first #: Symbol?
      @incoming = incoming && Incoming.new(incoming) #: Incoming?
      @subject_limit = Config.for(folder, "commit")["subject_limit"] || Commit::SUBJECT_LIMIT #: Integer
    end

    # Commits and pushes, and returns the committed paths. A commit that an earlier run could not push is sent
    # too; without either, nothing uses the network, unless the commits of others are merged. When a check refuses,
    # nothing is pushed, and a change that it read is not committed. Two runs in one folder wait for each other.
    #: () -> Array[String]
    def run = FileLock.hold([@folder]) { sync(Repository.new(@folder)) }

    private

    # The changes are checked before the commit, together with the commits that wait. After a fetch, what is sent is checked
    # again: a merge can add lines, and an upstream that was set back no longer has what counted as published.
    #: (Repository repository) -> Array[String]
    def sync(repository)
      paths = repository.stage
      unless paths.empty?
        check(repository, "committed or pushed")
        repository.commit(commit_message(paths))
      end
      repository.merge_upstream(incoming: @incoming) if @remote == :merge
      if repository.unsent?
        check(repository, "pushed") if paths.empty? || @remote == :merge
        repository.push
      end
      paths
    end

    #: (Repository repository, String stopped) -> void
    def check(repository, stopped)
      findings = @checks.flat_map { |check| check.findings(repository) }
      raise Error, "Nothing was #{stopped}: #{findings.join('; ')}." unless findings.empty?
    rescue StandardError
      repository.unstage
      raise
    end

    # The message, then the paths as the body.
    #: (Array[String] paths) -> String
    def commit_message(paths)
      count = "#{paths.size} #{paths.one? ? 'file' : 'files'}"
      named = fill(paths.first.to_s)
      subject = paths.one? && named.lines.first.to_s.chomp.size <= @subject_limit ? named : fill(count)
      "#{subject}\n\n#{paths.join("\n")}\n"
    end

    #: (String files) -> String
    def fill(files) = @message.gsub("{files}") { files }
  end
end
