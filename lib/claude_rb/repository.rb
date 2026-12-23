require_relative "command"

module ClaudeRuby
  # The one boundary around `git` for a repository that is committed and pushed: a work tree on a branch with
  # an upstream.
  class Repository
    # Raised for a folder that cannot be committed and pushed; the message says how to fix it.
    class Error < StandardError; end

    # The file or folder in the Git folder that shows an unfinished operation.
    OPERATIONS = {
      "MERGE_HEAD" => "merge", "rebase-merge" => "rebase", "rebase-apply" => "rebase",
      "CHERRY_PICK_HEAD" => "cherry-pick", "REVERT_HEAD" => "revert"
    }.freeze #: Hash[String, String]
    HUNK = /\A@@ -\S+ \+(\d+)(?:,(\d+))? @@/ #: Regexp
    CREDENTIALS = %r{(?<=://)[^/]*@} #: Regexp
    PATCH = %w[-p -U0 --inter-hunk-context=0 --no-color --no-ext-diff --no-textconv --no-renames --src-prefix= --dst-prefix=].freeze #: Array[String]

    # Raises Error, and changes nothing, when the folder is not ready to be committed and pushed.
    #: (String folder) -> void
    def initialize(folder)
      @folder = folder
      check_folder
      check_operation
      @branch = ask("symbolic-ref", "--short", "HEAD", problem: "no branch is checked out; run git switch BRANCH") #: String
      ask("rev-parse", "--verify", "@{upstream}", problem: "the branch #{@branch} has no upstream; run git push -u REMOTE #{@branch}")
      ask("var", "GIT_COMMITTER_IDENT", problem: "Git does not know the author; set user.name and user.email with git config")
    end

    # Stages every change that .gitignore allows, and returns the changed paths.
    #: () -> Array[String]
    def stage
      git("add", "-A")
      git("diff", "--cached", "--no-renames", "--name-only", "-z").split("\0")
    end

    #: () -> void
    def unstage = git("reset", "-q")

    #: (String message) -> void
    def commit(message) = git("commit", "-q", "-F", "-", input: message)

    # Pushes the branch to its upstream, never forced.
    #: () -> void
    def push = git("push", "-q", remote, "HEAD:#{git('config', "branch.#{@branch}.merge").strip}")

    # Whether a commit waits to be pushed.
    #: () -> bool
    def unsent? = git("rev-list", "--count", "@{upstream}..HEAD").to_i.positive?

    # Every line that a push of the staged changes would send, with its place: the staged lines, and those of
    # each commit that waits, also when a later one removed them. Merge commits and binary files are left out.
    # O(n) time in the size of the changes.
    #: () -> Array[[String, String]]
    def outgoing_lines
      waiting = git("rev-list", "--no-merges", "@{upstream}..HEAD").split
      added_lines(patch("diff", "--cached")) + waiting.flat_map do |commit|
        added_lines(patch("show", "--format=", commit)).map do |place, line|
          ["#{place} of commit #{commit[0, 10]}", line] #: [String, String]
        end
      end
    end

    # The addresses that a push goes to, without the user name and password that an address can hold.
    #: () -> Array[String]
    def remote_urls = git("remote", "get-url", "--push", "--all", remote).split("\n").map { |url| url.sub(CREDENTIALS, "") }

    private

    #: () -> void
    def check_folder
      raise Error, "#{@folder} is not a folder." unless File.directory?(@folder)

      prefix = ask("rev-parse", "--show-prefix", problem: "this is not a Git repository; run git init, or name another folder")
      raise Error, "#{@folder} is inside a larger repository; name its top folder." unless prefix.empty?

      ask("rev-parse", "--show-toplevel", problem: "this repository has no work tree; name a clone")
    end

    #: () -> void
    def check_operation
      git_folder = git("rev-parse", "--absolute-git-dir").strip
      _, operation = OPERATIONS.find { |name, _| File.exist?(File.join(git_folder, name)) }
      raise Error, "#{@folder}: a #{operation} is not finished; continue or abort it first." if operation
    end

    #: () -> String
    def remote = git("config", "branch.#{@branch}.remote").strip

    # Binary, because a changed file can have any encoding.
    #: (*String arguments) -> String
    def patch(*arguments) = Command.bytes(*command(arguments), *PATCH, chdir: @folder)

    # The added lines of a patch without context lines, each with "path:line". The hunk header gives the number
    # of added lines, so a line that looks like a header is still read as text.
    #: (String patch) -> Array[[String, String]]
    def added_lines(patch)
      path = ""
      number = left = 0
      patch.each_line(chomp: true).filter_map do |line|
        if left.positive? && line.start_with?("+")
          left -= 1
          next ["#{path}:#{number += 1}", line.byteslice(1..).to_s]
        end
        if (hunk = HUNK.match(line))
          number = hunk[1].to_i - 1
          left = (hunk[2] || 1).to_i
        elsif line.start_with?("+++ ")
          path = line.delete_prefix("+++ ").strip.force_encoding(Encoding::UTF_8).scrub
        end
        nil
      end
    end

    # The answer of git, or an Error with the problem when git has none.
    #: (*String arguments, problem: String) -> String
    def ask(*arguments, problem:)
      git(*arguments).strip
    rescue Command::Failure => error
      reason = error.reason.empty? ? "" : " (git: #{error.reason})"
      raise Error, "#{@folder}: #{problem}#{reason}."
    end

    #: (*String arguments, ?input: String) -> String
    def git(*arguments, input: "") = Command.capture(*command(arguments), chdir: @folder, input:)

    # credential.interactive=false makes a missing sign-in an error, not a window that waits.
    #: (Array[String] arguments) -> Array[String]
    def command(arguments) = ["git", "-c", "credential.interactive=false", "-c", "core.quotePath=false", *arguments]
  end
end
