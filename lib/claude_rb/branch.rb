require_relative "difference"
require_relative "outgoing"

module ClaudeRuby
  # The checked-out branch as it is pushed for a review by others: to the branch of the same name on its remote,
  # compared with a base branch.
  class Branch < Outgoing
    # The options that give one change one text, whatever the settings of the user are. The commands that take them,
    # diff-tree and diff-index, do not read the settings for the display of a difference. Every file is read as text,
    # so that no attributes file decides what counts. The variable GIT_DIFF_OPTS can still change the text: the ID is
    # then another one, and has no review.
    DIFFERENCE = %w[-p --text -U3 --inter-hunk-context=0 --full-index --no-color --no-ext-diff --no-textconv --no-renames
                    --diff-algorithm=myers --no-indent-heuristic --src-prefix=a/ --dst-prefix=b/ --submodule=short
                    --ignore-submodules=none].freeze #: Array[String]

    attr_reader :commit_id #: String

    # `base` is the branch of a remote that the change is compared with; without it, the default branch of the remote.
    # A local branch is refused: it can hold commits that no remote has, which no check would then see.
    #: (String folder, ?base: String?) -> void
    def initialize(folder, base: nil)
      super(folder)
      @commit_id = ask("rev-parse", "HEAD", problem: "the branch #{@branch} has no commit") #: String
      @base = base || default_base #: String?
      @base_commit = @base && base_commit(@base) #: String?
    end

    # The ID of what the commits of the branch change since the base: the same after a new commit message, a rebase
    # or a merge of the base that leaves the changed lines and their surroundings alone. nil when nothing changes.
    # O(n) time in the size of the change.
    #: () -> String?
    def change_id = difference("diff-tree", merge_base, @commit_id).id

    # The ID that change_id gives after a commit of the staged changes.
    #: () -> String?
    def staged_change_id
      raise Error, "#{@folder}: a conflict is not resolved; resolve it and stage the files first." unless git("ls-files", "--unmerged", "-z").empty?

      difference("diff-index", "--cached", "--ita-invisible-in-index", merge_base).id
    end

    # Every line of the commits that a push would send, with its place, without the commits of the base, which counts
    # as published.
    #: () -> Array[[String, String]]
    def outgoing_lines = commit_lines(new_commits(@commit_id, published_heads, published: [*@base_commit]))

    #: () -> bool
    def learn_published = fetch_unknown(published_heads)

    # Pushes the commit, never forced, and returns its ID, which the remote then has. Raises Error when the remote has
    # another one. The remote branch becomes the upstream, unless the branch pulls from elsewhere.
    #: () -> String
    def push
      send_ref(@commit_id, "refs/heads/#{@branch}")
      record_upstream unless pulls_from_elsewhere?
      @commit_id
    end

    private

    # The remote has the commits of its branches and of its tags.
    #: () -> Hash[String, Array[String]]
    def published_heads = remote_heads(["--heads", "--tags"])

    # Whether the branch pulls from one remote and pushes to another, or has a push remote next to an upstream.
    #: () -> bool
    def pulls_from_elsewhere?
      return false unless setting("branch.#{@branch}.merge")

      !configured_remote.nil? || setting("branch.#{@branch}.remote") != @remote
    end

    #: () -> void
    def record_upstream
      git("config", "--replace-all", "branch.#{@branch}.remote", @remote)
      git("config", "--replace-all", "branch.#{@branch}.merge", "refs/heads/#{@branch}")
    end

    #: () -> String?
    def default_base
      reference = "refs/remotes/#{@remote}/HEAD"
      name = git("for-each-ref", "--format=%(symref)", reference).strip
      name unless name.empty?
    end

    #: (String base) -> String
    def base_commit(base)
      name = ask("rev-parse", "--symbolic-full-name", "--verify", base, problem: "the base branch #{base} is not known; run git fetch")
      raise Error, "#{@folder}: the base #{base} is not a branch of a remote#{"; name one such as #{@remote}/#{File.basename(base)}" if named_remote?}." unless name.start_with?("refs/remotes/")

      ask("rev-parse", "--verify", "#{name}^{commit}", problem: "the base branch #{base} has no commit")
    end

    #: () -> String
    def merge_base
      raise Error, "#{@folder}: the base branch is not known; name it under `push: base:`#{", or run git remote set-head #{@remote} -a" if named_remote?}." unless @base_commit

      ask("merge-base", @base_commit, @commit_id, problem: "the branch #{@branch} shares no commit with #{@base}")
    end

    #: (String kind, *String range) -> Difference
    def difference(kind, *range)
      Difference.new(git_bytes("-c", "diff.suppressBlankEmpty=false", kind, *DIFFERENCE, *range))
    end
  end
end
