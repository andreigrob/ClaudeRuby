require_relative "config"
require_relative "commit"
require_relative "repository"
require_relative "sync/private_check"
require_relative "sync/secret_check"

module ClaudeRuby
  # Commits what changed in a Git repository and pushes it, when every chosen check passes. The settings
  # `message` and `checks` come from the call, from `sync:` in the repository's `.claude_rb.yml`, or from the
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

    # In the message, {files} stands for the path of the changed file, or for their number.
    #: (String folder, ?message: String?, ?checks: Array[Symbol]?, ?gh: Gh) -> void
    def initialize(folder, message: nil, checks: nil, gh: Gh.new)
      settings = Config.section(File.join(folder, Config::FILE), "sync")
      @folder = folder
      @message = (message || settings["message"] || DEFAULT_MESSAGE).to_s #: String
      @checks = build(Array(checks || settings["checks"] || DEFAULT_CHECKS), gh) #: Array[_SyncCheck]
    end

    # Commits and pushes, and returns the committed paths. A commit that an earlier run could not push is sent
    # too; without either, nothing uses the network. When a check refuses, nothing is committed or pushed.
    #: () -> Array[String]
    def run
      repository = Repository.new(@folder)
      paths = repository.stage
      return paths if paths.empty? && !repository.unsent?

      check(repository)
      repository.commit(commit_message(paths)) unless paths.empty?
      repository.push
      paths
    end

    private

    #: (Array[untyped] names, Gh gh) -> Array[_SyncCheck]
    def build(names, gh)
      names.map do |name|
        CHECKS.fetch(name.to_sym) { raise ArgumentError, "Unknown sync check #{name}; use one of #{CHECKS.keys.join(', ')}." }.call(gh)
      end
    end

    #: (Repository repository) -> void
    def check(repository)
      findings = @checks.flat_map { |check| check.findings(repository) }
      raise Error, "Nothing was committed or pushed: #{findings.join('; ')}." unless findings.empty?
    rescue StandardError
      repository.unstage
      raise
    end

    # The message, then the paths as the body.
    #: (Array[String] paths) -> String
    def commit_message(paths)
      count = "#{paths.size} #{paths.one? ? 'file' : 'files'}"
      named = fill(paths.first.to_s)
      subject = paths.one? && named.lines.first.to_s.chomp.size <= Commit::SUBJECT_LIMIT ? named : fill(count)
      "#{subject}\n\n#{paths.join("\n")}\n"
    end

    #: (String files) -> String
    def fill(files) = @message.gsub("{files}") { files }
  end
end
