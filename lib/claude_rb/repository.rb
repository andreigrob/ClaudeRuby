require_relative "command"

module ClaudeRuby
  # The one boundary around `git` for a repository that is committed and pushed: a work tree on a branch with
  # an upstream. Outgoing is the kind that Push sends.
  class Repository
    # Raised for a folder that cannot be committed and pushed; the message says how to fix it.
    class Error < StandardError; end

    # The file or folder in the Git folder that shows an unfinished operation.
    OPERATIONS = {
      "MERGE_HEAD" => "merge", "rebase-merge" => "rebase", "rebase-apply" => "rebase",
      "CHERRY_PICK_HEAD" => "cherry-pick", "REVERT_HEAD" => "revert"
    }.freeze #: Hash[String, String]
    HUNK = /\A@@ -\S+ \+(\d+)(?:,(\d+))? @@/ #: Regexp
    # The user name and password of an address, also when the password holds a "/", which Git refuses and prints.
    CREDENTIALS = %r{(?<=://)(?:[^/]*@|(?<!file://)[^/\s:]+:(?!\d+/)\S*@)} #: Regexp
    # A renamed file has only the lines that change, and a submodule only its commit ID, because a push sends no more.
    PATCH = %w[-p --text -U0 --inter-hunk-context=0 --no-color --no-ext-diff --no-textconv --find-renames -l1000 --submodule=short
               --src-prefix= --dst-prefix=].freeze #: Array[String]
    # What a push sends does not depend on the settings of the user: no tag and no submodule goes with the branch, because
    # no check has read them.
    PUSH = %w[push --no-follow-tags].freeze #: Array[String]
    # The values of push.recurseSubmodules with which Git looks for submodule commits that are on no remote.
    SUBMODULE_CHECKS = %w[check on-demand only].freeze #: Array[String]

    # Raises Error, and changes nothing, when the folder is not ready to be committed and pushed.
    #: (String folder) -> void
    def initialize(folder)
      @folder = folder
      check_folder
      check_operation
      @branch = current_branch #: String?
      check_commit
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
    def push = git(*PUSH, submodule_option, "-q", remote, "HEAD:#{git('config', "branch.#{@branch}.merge").strip}")

    # Whether a commit waits to be pushed.
    #: () -> bool
    def unsent? = git("rev-list", "--count", "@{upstream}..HEAD").to_i.positive?

    # Every line that a push of the staged changes would send, with its place: the staged lines, and those of
    # each commit that waits, also when a later one removed them, with the messages and the names of new files.
    # O(n) time in the size of the changes.
    #: () -> Array[[String, String]]
    def outgoing_lines
      waiting = git("rev-list", "--parents", "@{upstream}..HEAD").lines.map(&:split)
      added_lines(patch("diff", "--cached")) + commit_lines(waiting)
    end

    # Learns which commits others have pushed, so that outgoing_lines leaves them out. Returns whether anything was
    # learned; a push to an upstream counts from what the last fetch showed.
    #: () -> bool
    def learn_published = false

    # The addresses that a push goes to, without the user name and password that an address can hold.
    #: () -> Array[String]
    def remote_urls = push_addresses.map { |url| url.sub(CREDENTIALS, "") }

    private

    #: () -> String?
    def current_branch = ask("symbolic-ref", "HEAD", problem: "no branch is checked out; run git switch BRANCH").delete_prefix("refs/heads/")

    #: () -> void
    def check_folder
      raise Error, "#{@folder} is not a folder." unless File.directory?(@folder)

      prefix = ask("rev-parse", "--show-prefix", problem: "this is not a Git repository; run git init, or name another folder")
      raise Error, "#{@folder} is inside a larger repository; name its top folder." unless prefix.empty?

      ask("rev-parse", "--show-toplevel", problem: "this repository has no work tree; name a clone")
    end

    # What a commit and its push to the upstream need.
    #: () -> void
    def check_commit
      ask("rev-parse", "--verify", "@{upstream}", problem: "the branch #{@branch} has no upstream; run git push -u REMOTE #{@branch}")
      ask("var", "GIT_COMMITTER_IDENT", problem: "Git does not know the author; set user.name and user.email with git config")
    end

    #: () -> void
    def check_operation
      git_folder = git("rev-parse", "--absolute-git-dir").strip
      _, operation = OPERATIONS.find { |name, _| File.exist?(File.join(git_folder, name)) }
      raise Error, "#{@folder}: a #{operation} is not finished; continue or abort it first." if operation
    end

    #: () -> String
    def remote = git("config", "branch.#{@branch}.remote").strip

    # The addresses that a push goes to. Git also accepts an address in place of the name of a remote.
    #: () -> Array[String]
    def push_addresses
      return git("remote", "get-url", "--push", "--all", remote).split("\n") if named_remote?

      [push_alias || git("ls-remote", "--get-url", remote).strip]
    end

    # The address that the longest rule `url.BASE.pushInsteadOf` makes of an address without a name, or nil without
    # such a rule. Git has a command for the rules of `insteadOf` only. O(n) time in the number of settings.
    #: () -> String?
    def push_alias
      rules = git_bytes("config", "--null", "--list").split("\0").filter_map do |entry|
        key, prefix = entry.split("\n", 2)
        base = key.to_s[/\Aurl\.(.*)\.pushinsteadof\z/m, 1]
        next unless base && prefix && remote.b.start_with?(prefix)

        [base, prefix] #: [String, String]
      end
      base, prefix = rules.max_by { |_, start| start.size }
      "#{base}#{remote.b.delete_prefix(prefix)}".force_encoding(Encoding::UTF_8) if base && prefix
    end

    # Refuses a submodule commit that is on no remote, where the settings ask for that or for its push: others could not
    # check it out. The submodule itself is never sent.
    #: () -> String
    def submodule_option
      chosen = setting("push.recurseSubmodules") || (setting("submodule.recurse", "--type=bool") == "true" ? "on-demand" : "no")
      SUBMODULE_CHECKS.include?(chosen) ? "--recurse-submodules=check" : "--no-recurse-submodules"
    end

    # The value of a Git setting, or nil without one.
    #: (String name, *String options) -> String?
    def setting(name, *options)
      value = git("config", *options, "--default", "", "--get", name).strip
      value unless value.empty?
    end

    #: () -> bool
    def named_remote? = git("remote").split("\n").include?(remote)

    # The lines that each commit adds, and those of its message, with the commit in their place. A commit is its ID and
    # those of its parents.
    #: (Array[Array[String]] commits) -> Array[[String, String]]
    def commit_lines(commits)
      return [] if commits.empty?

      patches = patches_of(commits)
      messages(commits.map { |commit| commit.first.to_s }) + commits.flat_map do |commit, *parents|
        own_lines(patches.fetch(commit.to_s, []), parents).map do |place, line|
          ["#{place} of commit #{commit.to_s[0, 10]}", line] #: [String, String]
        end
      end
    end

    # The patches of each commit, one per parent that it differs from, read by one process. Git prints the ID of the
    # commit before each patch, and every line of a patch starts with a sign or a word, so no text looks like an ID.
    #: (Array[Array[String]] commits) -> Hash[String, Array[String]]
    def patches_of(commits)
      input = commits.map { |ids| "#{ids.join(' ')}\n" }.join
      text = git_bytes("diff-tree", "--stdin", "--root", "--diff-merges=separate", *PATCH, input:)
      text.split(/^(\h{40,64})\n/).drop(1).each_slice(2).group_by { |id, _| id.to_s }
          .transform_values { |pairs| pairs.map { |_, patch| patch.to_s } }
    end

    # A merge adds the lines that none of its parents has: the others came with the commits that it merges.
    #: (Array[String] patches, Array[String] parents) -> Array[[String, String]]
    def own_lines(patches, parents)
      return [] if patches.size < parents.size # equal to a parent

      patches.map { |patch| added_lines(patch) }.reduce(:&) || []
    end

    # The lines of the message and of the header of each commit. The header can hold a text too: that of a signed tag
    # that the commit merges.
    #: (Array[String] ids) -> Array[[String, String]]
    def messages(ids)
      objects = git_bytes("cat-file", "--batch", input: ids.map { |id| "#{id}\n" }.join)
      position = 0
      ids.flat_map do |id|
        start = objects.index("\n", position).to_i + 1
        size = objects.byteslice(position...start).to_s.split.last.to_i
        position = start + size + 1
        header, message = objects.byteslice(start, size).to_s.split("\n\n", 2)
        place = "commit #{id[0, 10]}"
        numbered(message, "the message of #{place}") + header.to_s.lines(chomp: true).map do |line|
          ["the header of #{place}", line] #: [String, String]
        end
      end
    end

    #: (String? text, String name) -> Array[[String, String]]
    def numbered(text, name)
      text.to_s.lines(chomp: true).each_with_index.map do |line, index|
        ["line #{index + 1} of #{name}", line] #: [String, String]
      end
    end

    # Binary, because a changed file can have any encoding.
    #: (*String arguments) -> String
    def patch(*arguments) = git_bytes(*arguments, *PATCH)

    # The added lines of a patch, each with "path:line", and the name of each new or renamed file,
    # in a place that does not show it. The hunk header gives the number of lines, so a line that looks like a
    # header is still read as text. There are context lines only when the variable GIT_DIFF_OPTS asks for them.
    #: (String patch) -> Array[[String, String]]
    def added_lines(patch)
      path = names = ""
      number = left = 0
      patch.each_line(chomp: true).filter_map do |line|
        if left.positive? && line.start_with?("+", " ")
          left -= 1
          number += 1
          next line.start_with?("+") ? ["#{path}:#{number}", line.byteslice(1..).to_s] : nil
        end
        if (hunk = HUNK.match(line))
          number = hunk[1].to_i - 1
          left = (hunk[2] || 1).to_i
        elsif line.start_with?("diff --git ")
          names = line.delete_prefix("diff --git ")
        elsif line.start_with?("new file mode ") # the header then holds the same name twice
          next ["the name of a new file", names.byteslice(0, names.bytesize / 2).to_s]
        elsif line.start_with?("rename to ")
          next ["the name of a new file", line.delete_prefix("rename to ")]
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
    def git(*arguments, input: "") = without_password { Command.capture(*command(arguments), chdir: @folder, input:) }

    # For output that can hold any encoding, such as the lines of a file or the name of a branch.
    #: (*String arguments, ?input: String) -> String
    def git_bytes(*arguments, input: "") = without_password { Command.bytes(*command(arguments), chdir: @folder, input:) }

    # An address can be an argument, or stand in the output of Git, so no error shows its password.
    #: () { () -> String } -> String
    def without_password
      yield
    rescue Command::Failure => error
      raise Command::Failure.new(error.message.gsub(CREDENTIALS, ""), error.reason.gsub(CREDENTIALS, ""), error.status), cause: nil
    rescue Command::Error => error
      raise error.class, error.message.gsub(CREDENTIALS, ""), cause: nil
    end

    # credential.interactive=false makes a missing sign-in an error, not a window that waits. A push sends the original
    # of a replaced object, so the original is also what is read.
    #: (Array[String] arguments) -> Array[String]
    def command(arguments) = ["git", "--no-replace-objects", "-c", "credential.interactive=false", "-c", "core.quotePath=false", *arguments]
  end
end
