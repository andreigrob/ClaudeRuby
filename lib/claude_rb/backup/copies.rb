require_relative "../outgoing"
require_relative "files"
require_relative "worktree"

module ClaudeRuby
  class Backup
    # The branches that a backup sends, each with its commit: the local ones under their names, or as `rewritten/NAME`
    # where the remote has other commits, `detached/NAME` for the own commits of a detached worktree, and `wip/NAME` for
    # uncommitted changes.
    class Copies < Outgoing
      HEADS = "refs/heads/" #: String
      # A command line has a limited length on Windows.
      BATCH = 100 #: Integer

      #: (String folder, String remote, String? base) -> void
      def initialize(folder, remote, base)
        @chosen = remote
        super(folder)
        @base_commits = [*base&.then { |name| base_commit(name) }] #: Array[String]
        @remote_refs = remote_refs(["--heads", "--tags"]) #: Hash[String, Hash[String, String]]
        @failed = [] #: Array[String]
        @commits = named_once(branches + copies) #: Hash[String, String]
      end

      # Every line that the backup would send, without what the remote has now and without the commits of the base. Another
      # tracking branch does not count: its remote can have deleted the branch, and be private where this one is not.
      #: () -> Array[[String, String]]
      def outgoing_lines = commit_lines(new_commits(@commits.values.uniq, published_heads, published: @base_commits))

      #: () -> bool
      def learn_published = fetch_unknown(published_heads)

      # Pushes every branch, never forced, and returns their names. A branch that the remote refuses, or a worktree that
      # cannot be read, does not hold up the others; Error names it.
      #: () -> Array[String]
      def push
        refused = @commits.map { |ref, id| "#{id}:#{ref}" }.each_slice(BATCH).to_h { |refspecs| send_batch(refspecs) }.reject { |missing, _| missing.empty? }
        problems = [*refused.map { |missing, reason| "#{remote_name} did not take #{missing.join(', ')}#{reason}" }, *(missing_history if refused.any?), *@failed]
        raise Error, "#{@folder}: #{problems.join('; ')}.#{' The other branches are pushed.' if refused.keys.sum(&:size) < @commits.size}" if problems.any?

        @commits.keys.map { |ref| ref.delete_prefix(HEADS) }
      end

      private

      #: () -> bool
      def needs_branch? = false

      #: () -> String
      def push_remote = @chosen

      #: () -> Hash[String, Array[String]]
      def published_heads = @remote_refs.transform_values(&:values)

      #: () -> Array[[String, String]]
      def local_branches
        git("for-each-ref", "--format=%(refname) %(objectname)", HEADS).lines.map do |line|
          ref, id = line.split
          [ref.to_s, id.to_s] #: [String, String]
        end
      end

      # The local branches under their names. One that the remote cannot take without force, such as a rebased or amended
      # one, goes to `rewritten/BRANCH`, and the remote keeps the earlier one. O(b) runs of Git for b branches that differ.
      #: () -> Array[[String, String]]
      def branches
        local = local_branches
        fetch_earlier(local.flat_map { |ref, _| [ref, rewritten(ref)] })
        local.filter_map do |ref, id|
          try_copy(ref.delete_prefix(HEADS)) do
            next [ref, id] if unmerged(earlier(ref) - [id], id).empty?

            check_free(rewritten(ref), local.map(&:first))
            [rewritten(ref), copy(tree_of(id).to_s, id, earlier(rewritten(ref)))]
          end #: [String, String]?
        end
      end

      #: (String ref) -> String
      def rewritten(ref) = ref.sub(HEADS, "#{HEADS}rewritten/")

      # Git cannot keep two branches when the name of one is the name of the other or a folder of it. O(b) for b names.
      #: (String ref, Array[String] names) -> void
      def check_free(ref, names)
        beside = names.find { |name| "#{name}/".start_with?("#{ref}/") || "#{ref}/".start_with?("#{name}/") }
        raise Repository::Error, "#{ref.delete_prefix(HEADS)} cannot lie beside the local branch #{beside.delete_prefix(HEADS)}; rename that branch" if beside
      end

      # The commits that the addresses of the remote have now for a branch.
      #: (String ref) -> Array[String]
      def earlier(ref) = @remote_refs.values.filter_map { |refs| refs[ref] }.uniq

      #: (Array[String] refs) -> bool
      def fetch_earlier(refs) = fetch_unknown(@remote_refs.transform_values { |found| found.slice(*refs).values })

      # The commits that the head does not contain.
      #: (Array[String] ids, String head) -> Array[String]
      def unmerged(ids, head) = ids.reject { |id| git("rev-list", "--count", id, "^#{head}").to_i.zero? }

      # The branches of the detached commits and of the uncommitted changes. O(w) runs of Git for w worktrees.
      #: () -> Array[[String, String]]
      def copies
        found = detached_commits + uncommitted_changes
        fetch_earlier(found.map(&:first))
        found.filter_map do |ref, tree, head|
          try_copy(ref.delete_prefix(HEADS)) { [ref, copy(tree, head, earlier(ref))] } #: [String, String]?
        end
      end

      # The branch, the tree and the commit of each detached worktree with commits that neither a local branch nor the base has.
      #: () -> Array[[String, String, String?]]
      def detached_commits
        worktrees.filter_map do |worktree|
          head = worktree.head
          next unless worktree.detached && head
          next if git("rev-list", "--count", head, "--not", "--branches", *@base_commits).to_i.zero?

          ["#{HEADS}detached/#{worktree.name}", tree_of(head), head] #: [String, String, String?]
        end
      end

      # The branch, the tree and the commit of each worktree whose files differ from its commit. A worktree whose folder is
      # gone has no files.
      #: () -> Array[[String, String, String?]]
      def uncommitted_changes
        worktrees.select { |worktree| File.directory?(worktree.folder) }.filter_map do |worktree|
          try_copy(worktree.folder) do
            tree = Files.new(worktree.folder).tree(except: worktrees_in(worktree.folder))
            ["#{HEADS}wip/#{worktree.name}", tree, worktree.head] unless tree == tree_of(worktree.head) #: [String, String, String?]?
          end
        end
      end

      # The value of the block, or nil after a problem, which the end of the backup names.
      #: [T] (String name) { () -> T } -> T?
      def try_copy(name)
        yield
      rescue Repository::Error, Command::Failure => error
        @failed << "#{name} has no copy (#{error.message})"
        nil
      end

      # The paths of the worktrees that lie inside the folder of another one; each has a copy of its own.
      #: (String folder) -> Array[String]
      def worktrees_in(folder) = worktrees.map(&:folder).select { |path| path.start_with?("#{folder}/") }.map { |path| path.delete_prefix("#{folder}/") }

      #: (String? commit) -> String?
      def tree_of(commit) = commit && git("rev-parse", "#{commit}^{tree}").strip

      # The commit that a copy sends: the commit itself where it has the tree and extends the earlier copies, or an earlier
      # copy that still holds, or a new commit that has the commit and the earlier copies as parents. So a copy can always be
      # pushed without force.
      #: (String tree, String? head, Array[String] earlier) -> String
      def copy(tree, head, earlier)
        others = head ? unmerged(earlier, head) : earlier
        return head if head && others.empty? && tree == tree_of(head)

        same = others.first
        return same if same && others.one? && git("log", "-1", "--format=%T %P", same).split.take([tree, *head].size) == [tree, *head]

        parents = [head, *others].compact
        git("commit-tree", tree, *parents.flat_map { |id| ["-p", id] }, "-F", "-", input: "Copy of unfinished work").strip
      end

      # The worktrees with files, as Git lists them: one record each, with fields that end in a zero byte. For a clone whose
      # Git folder lies elsewhere, Git lists that folder in place of the clone.
      #: () -> Array[Worktree]
      def worktrees
        @worktrees ||= begin
          git_folder = git("rev-parse", "--absolute-git-dir").strip
          git("worktree", "list", "--porcelain", "-z").split("\0\0").filter_map do |record|
            fields = record.split("\0").to_h { |field| [field[/\A\S+/].to_s, field[/ (.*)\z/m, 1].to_s] }
            folder = Path.same?(fields.fetch("worktree"), git_folder) ? @folder : fields.fetch("worktree")
            Worktree.new(folder, fields["HEAD"], detached: fields.key?("detached")) unless fields.key?("bare")
          end
        end #: Array[Worktree]
      end

      # Two worktrees can have the same folder name, a branch can have the name of a copy, and Git cannot keep a branch
      # `wip` beside `wip/NAME`.
      #: (Array[[String, String]] pairs) -> Hash[String, String]
      def named_once(pairs)
        names = pairs.map(&:first)
        taken = names.tally.find { |_, count| count > 1 }&.first || (names & names.map { |name| File.dirname(name) }).first
        raise Error, "#{@folder}: two branches of the backup need the name #{taken.delete_prefix(HEADS)}; rename a worktree folder or the branch." if taken

        pairs.to_h
      end

      # Sends some branches, and returns those that the remote refused, with the reason. The remote says what it has, also
      # after a failure, because Git reports one when a single branch of several is refused.
      #: (Array[String] refspecs) -> [Array[String], String]
      def send_batch(refspecs)
        reason = begin
          git(*PUSH, submodule_option, "-q", @remote, *refspecs)
          ""
        rescue Command::Failure => error
          " (git: #{error.reason})"
        end
        [missing_states(*refspecs).filter_map { |state| state[%r{:#{HEADS}(\S+)}o, 1] }.uniq, reason]
      end
    end
  end
end
