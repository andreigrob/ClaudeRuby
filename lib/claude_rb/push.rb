require_relative "config"
require_relative "branch"
require_relative "tag"
require_relative "sync"
require_relative "push/review_check"

module ClaudeRuby
  # Pushes the commits of the checked-out branch to the branch of the same name, when every chosen check passes, and
  # confirms them on the remote. The settings come from the call, from `push:` in `.claude_rb.yml`, or from the
  # defaults, in this order.
  class Push
    # Raised when a check refuses the commits; the message lists every finding.
    class Error < StandardError; end

    CHECKS = [*Sync::CHECKS.keys, :reviews].freeze #: Array[Symbol]
    DEFAULT_CHECKS = %i[secrets].freeze #: Array[Symbol]

    # `reviewers` and `review_folder` belong to the check `reviews`; the folder can be relative to the repository.
    #: (String folder, ?base: String?, ?checks: Array[Symbol]?, ?reviewers: Array[String]?, ?review_folder: String?, ?gh: Gh) -> void
    def initialize(folder, base: nil, checks: nil, reviewers: nil, review_folder: nil, gh: Gh.new)
      settings = Config.for(folder, "push")
      @folder = Path.from(folder) #: String
      @base = base || settings["base"] #: String?
      @reviewers = (reviewers || settings["reviewers"] || []).map(&:to_s) #: Array[String]
      @review_folder = review_folder || settings["review_folder"] #: String?
      @checks = build(Array(checks || settings["checks"] || DEFAULT_CHECKS), gh) #: Array[untyped]
    end

    # Pushes the branch, and returns the commit ID that the remote then has. When a check refuses, nothing is pushed.
    #: () -> String
    def run = deliver(branch)

    # Pushes an annotated tag, when every check passes and a branch of the remote has its commit, and returns its ID.
    #: (String name) -> String
    def tag(name) = deliver(Tag.new(@folder, name))

    # The ID that a review of the committed and staged changes names; raises Error when nothing changes.
    #: () -> String
    def change = branch.staged_change_id || raise(Error, "#{@folder}: the branch changes nothing.")

    private

    #: (Branch | Tag outgoing) -> String
    def deliver(outgoing)
      findings = @checks.flat_map { |check| check.findings(outgoing) }
      raise Error, "Nothing was pushed: #{findings.join('; ')}." unless findings.empty?

      outgoing.push
    end

    #: () -> Branch
    def branch = Branch.new(@folder, base: @base)

    #: (Array[untyped] names, Gh gh) -> Array[untyped]
    def build(names, gh)
      Config.choice(names, CHECKS, "push check").map do |name|
        name == :reviews ? ReviewCheck.new(@reviewers, review_path) : Sync::CHECKS.fetch(name).call(gh)
      end
    end

    #: () -> String?
    def review_path
      folder = @review_folder
      File.expand_path(Path.from(folder), @folder) if folder
    end
  end
end
