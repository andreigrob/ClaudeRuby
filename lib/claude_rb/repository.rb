require "fileutils"
require "tmpdir"
require_relative "busy"
require_relative "command"
require_relative "incoming"
require_relative "originals"
require_relative "path"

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
    # The user name and password of an address, also when the password holds a "/", which Git refuses and prints. Git ends
    # the host of the web at the first "/", "?", "#" or "@", so a "/" in the user name, a password that starts with digits
    # and a "/" like a port, or an unencoded "@" before a "/" in the password makes it take the rest for the path and print
    # it. So all text of a web address up to its last "@" is taken, also an "@" of the path, which looks the same: a hidden
    # password is worth more than the address. A scheme can be written in any case, as RFC 3986 allows.
    CREDENTIALS = %r{(?<=://)(?:(?<=http://|https://)\S*@|[^/]*@|(?<!file://)[^/\s:]+:(?!\d+/)\S*@)}i #: Regexp
    # What stands for a hidden user name and password after which the text is not the host that Git uses.
    HIDDEN = "***@" #: String
    # The start of an address whose user part cannot hide the host. A "%" is for passwords of the web alone, because Git
    # decodes the address of ssh before it looks for the host, and takes a host in brackets from any place. An "@" in the
    # user part of the web is written "%40": a second "@" leaves the host unclear, and the check would judge the last one.
    PLAIN_USER = %r{\A(?:https?://[\w.~%!$&'()*+,;=:-]*|(?:ssh|git\+ssh|ssh\+git)://[\w.+~-]+)@\z} #: Regexp
    # A renamed file has only the lines that change, and a submodule only its commit ID, because a push sends no more.
    PATCH = %w[-p --text -U0 --inter-hunk-context=0 --no-color --no-ext-diff --no-textconv --find-renames -l1000 --submodule=short
               --src-prefix= --dst-prefix=].freeze #: Array[String]
    # What a push sends does not depend on the settings of the user: no tag and no submodule goes with the branch, because
    # no check has read them.
    PUSH = %w[push --no-follow-tags].freeze #: Array[String]
    # Nor does what a fetch changes in the clone.
    FETCH = %w[fetch -q --no-tags --no-prune --no-prune-tags --no-recurse-submodules --no-write-fetch-head].freeze #: Array[String]
    SUBMODULE = "160000" #: String
    # The most names that a message lists.
    LISTED = 10 #: Integer
    # The values of push.recurseSubmodules with which Git looks for submodule commits that are on no remote.
    SUBMODULE_CHECKS = %w[check on-demand only].freeze #: Array[String]

    # Raises Error, and changes nothing, when the folder is not ready to be committed and pushed.
    #: (String folder) -> void
    def initialize(folder)
      @folder = folder
      check_folder
      check_operation if needs_branch?
      @branch = current_branch #: String?
      check_commit
    end

    # Stages every change that .gitignore allows, and returns the changed paths. In a sparse checkout, these are also new
    # and changed files outside its definition, which `git add -A` alone refuses or leaves out, but no deletion there: a
    # file that is only absent here stays in the repository. Git applies the definition in the second step. The first step
    # stops at a deleted file with a conflict, so other checkouts leave it out. It needs Git 2.34.
    #: () -> Array[String]
    def stage
      git("add", "--sparse", "--ignore-removal", ".") if setting("core.sparseCheckout", "--type=bool") == "true"
      git("add", "-A")
      git("diff", "--cached", "--no-renames", "--name-only", "-z").split("\0")
    end

    #: () -> void
    def unstage = git("reset", "-q")

    #: (String message) -> void
    def commit(message) = git("commit", "-q", "-F", "-", input: message)

    # Pushes the branch to its upstream, never forced.
    #: () -> void
    def push = git(*PUSH, submodule_option, "-q", remote, "HEAD:#{upstream_ref}")

    # Gets what others pushed to the upstream and merges it. The merge is made without a file first, and its tree is then
    # checked out: a conflict, or something that Git could not give back, is named, and nothing changes. `git merge` is not
    # used, because it can stop half-way, and drops local changes of a file that is marked as unchanged. Every step uses the
    # two commits that are read here, because another program can fetch or commit meanwhile. A change that
    # `incoming` does not allow is refused. Needs Git 2.38.
    #: (?incoming: Incoming?) -> void
    def merge_upstream(incoming: nil)
      git(*FETCH, remote, upstream_ref)
      ours, theirs = %w[HEAD @{upstream}].map { |name| git("rev-parse", name).strip } #: [String, String]
      return unless commits?("#{ours}..#{theirs}")

      tree = merged_tree(ours, theirs)
      changes = changes_between(ours, tree)
      check_incoming(changes, incoming) if incoming
      check_submodules(changes)
      check_untracked(changes)
      merged = commits?("#{theirs}..#{ours}") ? merge_commit(tree, ours, theirs) : theirs
      check_out(ours, tree, changes)
      git("update-ref", "-m", "merge: the commits of others", "HEAD", merged, ours)
    end

    # Whether a commit waits to be pushed.
    #: () -> bool
    def unsent? = commits?("@{upstream}..HEAD")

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

    # The addresses that a push goes to, without the user name and password that an address can hold. "***@" stands for a
    # text before the "@" that is not plainly one, so that nobody takes what follows for the host.
    #: () -> Array[String]
    def remote_urls = push_addresses.map { |url| url.sub(CREDENTIALS) { |user| PLAIN_USER.match?("#{$`}#{user}") ? "" : HIDDEN } }

    # A text, such as a message, without the user names and passwords of its addresses. HIDDEN marks a hidden text with a
    # "/", "?", "#" or an "@" before its last character, because Git ends the host of the web at the first of them, so what
    # follows the last "@" is not the host that Git used. O(n) time.
    #: (String text) -> String
    def self.without_credentials(text) = text.gsub(CREDENTIALS) { |user| user.chop.match?(%r{[/?#@]}) ? HIDDEN : "" }

    private

    #: (String range) -> bool
    def commits?(range) = git("rev-list", "--count", range).to_i.positive?

    # Whether the work depends on a checked-out branch, and on no operation being unfinished.
    #: () -> bool
    def needs_branch? = true

    #: () -> String?
    def current_branch
      ask("symbolic-ref", "HEAD", problem: "no branch is checked out; run git switch BRANCH").delete_prefix("refs/heads/")
    rescue Error
      raise if needs_branch?
    end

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
      unfinished = operation
      raise Error, "#{@folder}: a #{unfinished} is not finished; continue or abort it first." if unfinished
    end

    # The unfinished operation, or nil.
    #: () -> String?
    def operation
      git_folder = git("rev-parse", "--absolute-git-dir").strip
      OPERATIONS.find { |name, _| File.exist?(File.join(git_folder, name)) }&.last
    end

    # The tree that a merge of the two commits gives.
    #: (String ours, String theirs) -> String
    def merged_tree(ours, theirs)
      git("merge-tree", "--write-tree", "--name-only", "--no-messages", "-z", ours, theirs).delete_suffix("\0")
    rescue Command::Failure => error
      raise unless error.status == 1

      files = error.output.dup.force_encoding(Encoding::UTF_8).scrub.split("\0").drop(1).uniq
      raise Error, "#{@folder}: the changes of others conflict with the ones here in #{listed(files)}; the ones here are committed and not pushed. " \
                   "Run git merge, resolve the conflict and commit."
    end

    # What changes between two trees: for each path the two modes, the two IDs and the letter of the change.
    #: (String before, String after) -> Array[[Array[String], String]]
    def changes_between(before, after)
      git("diff", "--raw", "--no-abbrev", "--no-renames", "--ignore-submodules=none", "-z", before, after).split("\0")
        .each_slice(2).map { |state, path| [state.to_s.split, path.to_s] }
    end

    # O(n) time in the changes.
    #: (Array[[Array[String], String]] changes, Incoming incoming) -> void
    def check_incoming(changes, incoming)
      refused = changes.filter_map { |state, path| path unless incoming.allow?(state.fetch(1), path) }
      return if refused.empty?

      raise Error, "#{@folder}: others changed #{listed(refused)}, and only #{incoming} are taken over. The changes here are " \
                   "committed and not pushed. Read git diff HEAD...@{upstream}, and run git merge to take all of it over."
    end

    # A merge leaves the folder of a submodule as it is, and the next run would send that as a change made here.
    #: (Array[[Array[String], String]] changes) -> void
    def check_submodules(changes)
      moved = changes.filter_map { |state, path| path if state.take(2).any? { |mode| mode.end_with?(SUBMODULE) } && entry("#{path}/.git") }
      return if moved.empty?

      raise Error, "#{@folder}: others moved or removed the submodule #{listed(moved)}. The changes here are committed and not pushed. Run git merge. Then run " \
                   "git submodule update for one that moved, or move the folder of a removed one away, and run this again."
    end

    # Raises Error when a file that the merge adds would take the place of another one, which Git ignores or knows under a
    # name in other letter case. Files are compared by their identity on the disk. O(n) time in the files that the merge
    # adds or removes.
    #: (Array[[Array[String], String]] changes) -> void
    def check_untracked(changes)
      tracked = changes.filter_map { |state, path| identity(path) if state.last == "D" }.to_set # also at a new letter case
      in_the_way = changes.flat_map { |state, path| state.last == "A" ? files_at(path) : [] }.uniq.reject { |path| tracked.include?(identity(path)) }
      return if in_the_way.empty?

      raise Error, "#{@folder}: others added a file in the place of another one here: #{listed(in_the_way)}. Git ignores the one here, or its name " \
                   "differs only in letter case. The changes here are committed and not pushed; rename one of the two, and run this again."
    end

    #: (Array[String] names) -> String
    def listed(names) = names.take(LISTED).join(", ") + (names.size > LISTED ? " and #{names.size - LISTED} more" : "")

    # The files that a new file would replace: at its path, in the place of one of its folders, or below it.
    #: (String path) -> Array[String]
    def files_at(path)
      parts = path.split("/")
      above = parts.each_index.map { |index| parts.take(index + 1).join("/") }.select { |name| file?(name) }
      return above unless entry(path)&.directory?

      above + Dir.glob("**/*", File::FNM_DOTMATCH, base: File.join(@folder, path)).map { |name| "#{path}/#{name}" }.select { |name| file?(name) }
    end

    # Whether a file, or a link to anything, is at the path.
    #: (String path) -> bool
    def file?(path) = Path.file?(@folder, path)

    # The number of a file on its disk, or nil without a file.
    #: (String path) -> Array[Integer]?
    def identity(path) = entry(path)&.then { |stat| [stat.dev, stat.ino] }

    #: (String path) -> File::Stat?
    def entry(path) = Path.entry(@folder, path)

    # A commit that joins both, signed when the settings ask for that.
    #: (String tree, String ours, String theirs) -> String
    def merge_commit(tree, ours, theirs)
      signature = setting("commit.gpgSign", "--type=bool") == "true" ? ["-S"] : [] #: Array[String]
      git("commit-tree", *signature, tree, "-p", ours, "-p", theirs, "-F", "-", input: "Merge branch '#{upstream_ref.delete_prefix('refs/heads/')}'").strip
    end

    # Changes the files and the index from one tree to the other, as `git pull` does. The first run of Git writes nothing:
    # it compares every file, and refuses when one has changes. The removed files are deleted here, because Git goes on when
    # it cannot delete one, and the next run would send it as a new file. After a stop, for example at a full disk or a
    # file that another program holds open, the old files are put back. O(n) time in the size of the changed files.
    #: (String before, String after, Array[[Array[String], String]] changes) -> void
    def check_out(before, after, changes)
      states = changes.to_h { |state, path| [path, state] }
      removed, written = states.keys.partition { |path| states.fetch(path).last == "D" }
      store = Dir.mktmpdir("claude_rb-", File.expand_path(git("rev-parse", "--git-dir").strip, @folder))
      originals = Originals.new(@folder, store, written + removed) # a new letter case goes away before the old one comes back
      update = ["-m", "-u", "--no-recurse-submodules", before, after]
      git("read-tree", "-n", *update)
      started = originals
      removed.each do |path|
        Busy.retry do # looks again before each try, because the program that holds the file can save it
          raise Error, "#{@folder}: #{path} was changed during the merge." unless originals.same?(path)

          File.delete(File.join(@folder, path)) if file?(path)
        end
      end
      late = written.select { |path| states.fetch(path).last == "A" && file?(path) } # Git replaces an ignored file
      raise Error, "#{@folder}: #{listed(late)} was added here and by others during the merge." if late.any?

      git("read-tree", *update)
      started = nil
    rescue SystemCallError => error
      raise Error, "#{@folder}: a file that others changed cannot be exchanged here (#{error.message}). The changes here are committed and not pushed; " \
                   "run this again when the file can be changed."
    ensure
      left = started ? started.restore { |paths| from_change(paths, states) } : [] #: Array[String]
      FileUtils.rm_rf(store) if store && left.empty?
      if left.any? && (stop = $!).is_a?(StandardError) # an interrupt goes on as it is
        raise Error, "#{@folder}: the merge was stopped (#{stop.message.strip}). Look at #{listed(left)}: the folder #{store} has in `found` the text " \
                     "that was there, and in `old` copies of the files from before."
      end
    end

    # The files that are from the stopped change: they have the new content, or its beginning, as a full disk leaves it.
    # A link holds the object as it is, any other file the object after the filters of its path, which Git takes from
    # the path in the request. One Git process reads each kind; a path that starts with a blank or a tab has one of its
    # own, because Git skips those characters in a request and would take the attributes of another path. O(n) time in
    # the size of the files.
    #: (Array[String] paths, Hash[String, Array[String]] states) -> Array[String]
    def from_change(paths, states)
      ids = paths.to_h { |path| [path, states.fetch(path)] }.reject { |_, state| state.last == "D" }.transform_values { |state| state.fetch(3) }
      links, files = ids.partition { |path, _| File.symlink?(File.join(@folder, path)) }
      blank, files = files.partition { |path, _| path.start_with?(" ", "\t") }
      accepted(links) { |file, object| object == File.readlink(file).b } +
        accepted(files.map { |path, id| [path, "#{id} #{path}"] }, "--filters") { |file, object| object.start_with?(File.binread(file)) } +
        blank.filter_map { |path, id| path if from_file?(path, id) }
    end

    # Whether the file holds the object after the filters of its path, or its beginning. `--path` takes the path as it is.
    # O(n) time in the size of the object.
    #: (String path, String id) -> bool
    def from_file?(path, id)
      git_bytes("cat-file", "--filters", "--path=#{path}", id).start_with?(File.binread(File.join(@folder, path)))
    rescue Command::Failure, SystemCallError
      false
    end

    # The paths whose file the block accepts with the content of its object, all read by one `git cat-file`. Git prints the
    # size from before a filter (Git 2.43), so each request is followed by a name that no object has, and its answer
    # ends the content. A missing object, one that is not a file, and a file that cannot be read are not accepted. A
    # filter that fails ends Git at its object, and a new process reads the rest; an error of the system while Git
    # starts or is read counts the same, so that a stopped merge still puts the files back. O(n) time in the size of the
    # objects, and one process more for each failure; it holds one object at a time.
    #: (Array[[String, String]] requests, *String options) { (String file, String object) -> bool } -> Array[String]
    def accepted(requests, *options, &accept)
      separator = "?#{Random.new_seed.to_s(16)}" # 128 random bits; no name of an object starts with "?"
      found = [] #: Array[String]
      pending = requests
      until pending.empty?
        answered = 0
        input = pending.map { |_, request| "#{request}\0#{separator}\0" }.join
        pending = begin
          git_parts("cat-file", "--batch", "-z", *options, separator: "#{separator} missing\n", input:) do |answer|
            path = pending.fetch(answered).first
            answered += 1
            header, object = answer.split("\n", 2)
            found << path if header.to_s.split[1] == "blob" && accept.call(File.join(@folder, path), object.to_s.delete_suffix("\n"))
          rescue SystemCallError
            nil
          end
          [] #: Array[[String, String]]
        rescue Command::Failure, SystemCallError
          pending.drop(answered + 1) # Git ended at the object after the answered ones, which is not accepted
        end
      end
      found
    end

    #: () -> String
    def remote = git("config", "branch.#{@branch}.remote").strip

    #: () -> String
    def upstream_ref = git("config", "branch.#{@branch}.merge").strip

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

    # The answer of git, or an Error in one line with the problem when git has none.
    #: (*String arguments, problem: String) -> String
    def ask(*arguments, problem:)
      git(*arguments).strip
    rescue Command::Failure => error
      reason = error.reason.empty? ? "" : " (git: #{error.reason.gsub(/\s*\n\s*/, " ")})"
      raise Error, "#{@folder}: #{problem}#{reason}."
    end

    #: (*String arguments, ?input: String, ?env: Hash[String, String]) -> String
    def git(*arguments, input: "", env: {}) = without_password { Command.capture(*command(arguments), chdir: @folder, input:, env:) }

    # For output that can hold any encoding, such as the lines of a file or the name of a branch.
    #: (*String arguments, ?input: String) -> String
    def git_bytes(*arguments, input: "") = without_password { Command.bytes(*command(arguments), chdir: @folder, input:) }

    # For output too large to hold at once, in parts that end with the separator; the input goes to Git as it is.
    #: (*String arguments, separator: String, input: String) { (String part) -> void } -> void
    def git_parts(*arguments, separator:, input:, &) = without_password { Command.each_part(*command(arguments), chdir: @folder, separator:, input:, &) }

    # An address can be an argument, or stand in the output of Git, so no error shows its password.
    #: [T] () { () -> T } -> T
    def without_password
      yield
    rescue Command::Failure => error
      raise Command::Failure.new(Repository.without_credentials(error.message), Repository.without_credentials(error.reason), error.status, error.output), cause: nil
    rescue Command::Error => error
      raise error.class, Repository.without_credentials(error.message), cause: nil
    end

    # credential.interactive=false makes a missing sign-in an error, not a window that waits. A push sends the original
    # of a replaced object, so the original is also what is read.
    #: (Array[String] arguments) -> Array[String]
    def command(arguments) = ["git", "--no-replace-objects", "-c", "credential.interactive=false", "-c", "core.quotePath=false", *arguments]
  end
end
