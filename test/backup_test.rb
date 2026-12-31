require "minitest/autorun"
require "stringio"
require_relative "push_sandbox"

# A backup to a second, empty remote of a clone that has the branch topic with one commit that is on no remote.
class BackupTest < Minitest::Test
  include PushSandbox
  GUIDE = ClaudeRuby::Text.read(File.expand_path("../CLAUDE_README.md", __dir__))[/^## Backup\n.*?(?=^## )/m]

  def setup
    super
    @store = File.join(@dir, "store.git")
    git("init", "-q", "--bare", @store, folder: @dir)
    git("remote", "add", "store", "../store.git")
  end

  def backup(**settings) = ClaudeRuby::Backup.new(@folder, "store", **settings).run

  def stored(ref) = git("for-each-ref", "--format=%(objectname)", "refs/heads/#{ref}", folder: @store)

  def add_worktree(name, *options)
    File.join(@dir, name).tap { |folder| git("worktree", "add", "-q", *options, folder) }
  end

  # Moves a branch of a store to a commit on topic that the clone does not know.
  def move_elsewhere(ref, folder: @store)
    git("-c", "user.name=Test", "-c", "user.email=test@example.com", "commit-tree", "topic^{tree}", "-p", "topic", "-m", "Elsewhere", folder:).tap do |id|
      git("update-ref", "refs/heads/#{ref}", id, folder:)
    end
  end

  # Git then makes no commit in the clone.
  def forget_author
    git("config", "user.useConfigOnly", "true")
    %w[user.name user.email].each { |name| git("config", "--unset", name) }
  end

  # A repository in the object format, with an empty commit on the branch main, or on stored for a bare one; without
  # it when `commit` is false.
  def repository(name, format, bare: false, commit: true)
    File.join(@dir, name).tap do |folder|
      git("init", "-q", "-b", "main", *("--bare" if bare), "--object-format=#{format}", folder, folder: @dir)
      next unless commit

      id = git("-c", "user.name=Test", "-c", "user.email=test@example.com", "commit-tree", git("mktree", folder:), "-m", "First", folder:)
      git("update-ref", "refs/heads/#{bare ? 'stored' : 'main'}", id, folder:)
    end
  end

  def test_every_local_branch_goes_out_under_its_name
    assert_equal %w[main topic], backup.sort
    assert_equal [git("rev-parse", "main"), git("rev-parse", "topic")], [stored("main"), stored("topic")]
  end

  def test_uncommitted_and_untracked_files_are_copied_and_ignored_ones_are_not
    write(".gitignore", "*.log\n")
    write("a.md", "changed\n")
    write("new.md", "new\n")
    write("x.log", "x\n")
    assert_includes backup, "wip/folder"
    names = git("ls-tree", "-r", "--name-only", "wip/folder", folder: @store).lines(chomp: true)
    assert_equal [%w[.gitignore a.md new.md], "changed"], [names, git("show", "wip/folder:a.md", folder: @store)]
    assert_equal git("rev-parse", "HEAD"), git("rev-parse", "wip/folder^1", folder: @store)
  end

  def test_the_clone_stays_as_it_is
    write("a.md", "staged\n")
    git("add", "a.md")
    write("a.md", "changed\n")
    write("new.md", "new\n")
    before = [File.binread(File.join(@folder, ".git/index")), git("for-each-ref", "refs/heads"), git("symbolic-ref", "HEAD")]
    backup
    assert_equal before, [File.binread(File.join(@folder, ".git/index")), git("for-each-ref", "refs/heads"), git("symbolic-ref", "HEAD")]
    assert_equal "changed\n", ClaudeRuby::Text.read(File.join(@folder, "a.md"))
    assert_equal "staged", git("show", ":a.md")
  end

  def test_a_later_copy_extends_the_earlier_one
    write("a.md", "first\n")
    backup
    first = stored("wip/folder")
    write("a.md", "second\n")
    backup
    assert_equal first, git("rev-parse", "wip/folder^2", folder: @store)
  end

  def test_the_same_changes_make_no_new_copy
    write("a.md", "first\n")
    backup
    first = stored("wip/folder")
    backup
    assert_equal first, stored("wip/folder")
    commit_file("a.md", "first\n")
    write("a.md", "second\n")
    backup
    refute_equal first, stored("wip/folder")
  end

  def test_an_earlier_copy_that_the_clone_no_longer_has_is_fetched
    write("a.md", "first\n")
    backup
    git("update-ref", "-d", "refs/remotes/store/wip/folder")
    git("gc", "-q", "--prune=now")
    write("a.md", "second\n")
    assert_includes backup, "wip/folder"
  end

  def test_changes_in_another_worktree_are_copied
    other = add_worktree("side tree", "-b", "side")
    write("a.md", "side\n", folder: other)
    assert_equal %w[main side topic wip/side-tree], backup.sort
    assert_equal "side", git("show", "wip/side-tree:a.md", folder: @store)
  end

  def test_a_detached_worktree_goes_out_only_with_commits_of_its_own
    add_worktree("same", "--detach")
    own = add_worktree("own", "--detach")
    commit_file("own.md", "x\n", folder: own)
    assert_equal %w[detached/own main topic], backup.sort
    assert_equal git("rev-parse", "HEAD", folder: own), stored("detached/own")
    assert_equal %w[detached/own main topic], backup.sort, "the tracking branch of the backup is not another copy"
  end

  def test_a_worktree_whose_folder_is_gone_does_not_stop_the_others
    gone = add_worktree("gone", "-b", "side")
    FileUtils.remove_entry(gone)
    assert_equal %w[main side topic], backup.sort
  end

  def test_works_during_an_unfinished_merge
    git("switch", "-q", "main")
    commit_file("a.md", "main\n")
    assert_raises(ClaudeRuby::Command::Failure) { git("merge", "topic") }
    backup
    assert_includes git("show", "wip/folder:a.md", folder: @store), "<<<<<<<"
    assert_path_exists File.join(@folder, ".git/MERGE_HEAD")
  end

  def test_a_rewritten_branch_goes_out_beside_the_earlier_one
    backup
    before = stored("topic")
    git("commit", "-q", "--amend", "-m", "Second")
    second = git("rev-parse", "topic")
    assert_equal %w[main rewritten/topic], backup.sort
    assert_equal [before, second], [stored("topic"), stored("rewritten/topic")]
    git("commit", "-q", "--amend", "-m", "Third")
    backup
    joined = stored("rewritten/topic")
    assert_equal [git("rev-parse", "topic"), second], [git("rev-parse", "#{joined}^1", folder: @store), git("rev-parse", "#{joined}^2", folder: @store)]
    backup
    assert_equal [before, joined], [stored("topic"), stored("rewritten/topic")], "no new copy without a change"
  end

  def test_a_rewritten_branch_keeps_the_folder_in_its_name
    git("branch", "-m", "fix/topic")
    backup
    git("commit", "-q", "--amend", "-m", "Second")
    assert_equal %w[main rewritten/fix/topic], backup.sort
  end

  def test_a_branch_whose_remote_commit_the_clone_does_not_know_goes_out_beside_it
    backup
    other = move_elsewhere("topic")
    assert_equal %w[main rewritten/topic], backup.sort
    assert_equal [other, git("rev-parse", "topic")], [stored("topic"), stored("rewritten/topic")]
  end

  def test_a_rewritten_branch_joins_the_copy_of_another_clone
    backup
    other = move_elsewhere("rewritten/topic")
    git("commit", "-q", "--amend", "-m", "Second")
    backup
    assert_equal "#{git('rev-parse', 'topic')} #{other}", git("log", "-1", "--format=%P", "rewritten/topic", folder: @store)
  end

  def test_a_branch_that_one_of_two_addresses_has_with_another_commit_goes_out_beside_it_on_both
    backup
    second = repository("second.git", git("rev-parse", "--show-object-format"), bare: true, commit: false)
    git("fetch", "-q", @folder, "topic:topic", folder: second)
    other = move_elsewhere("topic", folder: second)
    [@store, second].each { |store| git("remote", "set-url", "--push", "--add", "store", store) }
    assert_equal %w[main rewritten/topic], backup.sort
    topic = git("rev-parse", "topic")
    assert_equal [topic, topic], [stored("topic"), stored("rewritten/topic")]
    assert_equal [other, topic], [git("rev-parse", "topic", folder: second), git("rev-parse", "rewritten/topic", folder: second)]
  end

  def test_a_rewritten_branch_without_a_copy_is_named_and_the_others_go_out
    backup
    git("commit", "-q", "--amend", "-m", "Second")
    backup
    git("commit", "-q", "--amend", "-m", "Third")
    git("branch", "more", "main")
    forget_author
    assert_includes assert_raises(ClaudeRuby::Backup::Error) { backup }.message, "topic has no copy ("
    assert_equal git("rev-parse", "main"), stored("more")
  end

  def test_a_secret_in_a_rewritten_branch_is_refused
    backup
    write("a.md", "#{SECRET}\n")
    git("commit", "-q", "-a", "--amend", "-m", "Second")
    assert_match(/a\.md:1 of commit/, assert_raises(ClaudeRuby::Backup::Error) { backup }.message)
    assert_empty stored("rewritten/topic")
  end

  def test_a_rewritten_branch_that_cannot_lie_beside_a_local_one_is_named_and_the_others_go_out
    git("branch", "-m", "fix/topic")
    backup
    git("commit", "-q", "--amend", "-m", "Second")
    %w[rewritten rewritten/fix rewritten/fix/topic rewritten/fix/topic/more].each do |name|
      git("branch", name, "main")
      assert_includes assert_raises(ClaudeRuby::Backup::Error) { backup }.message,
                      "fix/topic has no copy (rewritten/fix/topic cannot lie beside the local branch #{name}; rename that branch)"
      assert_equal git("rev-parse", "main"), stored(name)
      git("branch", "-D", name)
      git("update-ref", "-d", "refs/heads/#{name}", folder: @store)
    end
  end

  def test_a_secret_in_uncommitted_changes_or_in_a_branch_is_refused
    write("a.md", "#{SECRET}\n")
    assert_match(/a\.md:1 of commit/, assert_raises(ClaudeRuby::Backup::Error) { backup }.message)
    git("commit", "-q", "-a", "-m", "By hand")
    assert_raises(ClaudeRuby::Backup::Error) { backup }
    assert_empty git("for-each-ref", folder: @store)
  end

  def test_only_a_base_that_is_named_counts_as_published
    commit_file("a.md", "#{SECRET}\n")
    git("push", "-q", "backup", "topic")
    assert_raises(ClaudeRuby::Backup::Error) { backup }
    assert_equal %w[main topic], backup(base: "backup/topic").sort
    git("update-ref", "-d", "refs/heads/topic", folder: @store)
    write(".git/info/exclude", ".claude_rb.yml\n")
    write(".claude_rb.yml", "push:\n  base: backup/topic\n")
    assert_equal %w[main topic], backup.sort, "the setting names it too"
  end

  def test_a_tracking_branch_whose_remote_branch_is_gone_does_not_count
    commit_file("s.md", "#{SECRET}\n")
    git("push", "-q", "store", "topic")
    git("update-ref", "-d", "refs/heads/topic", folder: @store)
    ["store", @store].each { |remote| assert_raises(ClaudeRuby::Backup::Error, remote) { ClaudeRuby::Backup.new(@folder, remote).run } }
    assert_empty git("for-each-ref", folder: @store)
  end

  def test_a_shallow_clone_is_told_what_to_do_and_no_branch_is_said_to_be_there
    shallow = File.join(@dir, "shallow")
    commit_file("a.md", "three\n")
    git("clone", "-q", "--depth=1", "file://#{'/' if Gem.win_platform?}#{@folder}", shallow, folder: @dir)
    message = assert_raises(ClaudeRuby::Backup::Error) { ClaudeRuby::Backup.new(shallow, @store).run }.message
    assert_includes message, "run git fetch --unshallow"
    refute_includes message, "The other branches are pushed"
  end

  def test_without_an_author_the_branches_go_out_and_the_copy_is_named
    forget_author
    write("a.md", "changed\n")
    assert_includes assert_raises(ClaudeRuby::Backup::Error) { backup }.message, "wip/folder has no copy ("
    assert_equal git("rev-parse", "topic"), stored("topic")
  end

  def test_a_worktree_inside_another_one_is_no_change_of_it
    git("worktree", "add", "-q", "-b", "inner", File.join(@folder, "trees/one"))
    assert_equal %w[inner main topic], backup.sort
    write("trees/one/a.md", "changed\n")
    assert_equal %w[inner main topic wip/one], backup.sort
  end

  def test_a_folder_is_refused_with_the_private_check
    error = assert_raises(ClaudeRuby::Backup::Error) { backup(checks: [:private], gh: FakeGh.new("private")) }
    assert_includes error.message, "is not the address of a GitHub repository"
    assert_empty git("for-each-ref", folder: @store)
  end

  # Backup reads the branches of the remote before the checks, so the remote has to answer: its address has the shape of
  # one of GitHub, and a stand-in for ssh runs the command of Git in the test folder. The answer of the check alone then
  # stops the push.
  def test_a_public_repository_is_refused_with_the_private_check
    remote = File.join(@dir, "o/r.git")
    git("init", "-q", "--bare", remote, folder: @dir)
    ENV.update("GIT_SSH_VARIANT" => "simple", "GIT_SSH_COMMAND" => %(serve() { cd "#{@dir}" && eval "git ${2#git-}"; }; serve))
    git("remote", "set-url", "store", "127.0.0.1:o/r.git")
    gh = FakeGh.new("public")
    error = assert_raises(ClaudeRuby::Backup::Error) { backup(checks: [:private], gh:) }
    assert_includes error.message, "127.0.0.1:o/r.git is public, not private"
    assert_equal [%w[api --hostname 127.0.0.1 repos/o/r]], gh.questions
    assert_empty git("for-each-ref", folder: remote)
  end

  def test_two_worktrees_with_one_name_are_refused
    add_worktree("x/same", "-b", "one").then { |folder| write("a.md", "1\n", folder:) }
    add_worktree("y/same", "-b", "two").then { |folder| write("a.md", "2\n", folder:) }
    assert_includes assert_raises(ClaudeRuby::Backup::Error) { backup }.message, "need the name wip/same"
  end

  def test_an_unknown_remote_is_named
    error = assert_raises(ClaudeRuby::Repository::Error) { ClaudeRuby::Backup.new(@folder, "nowhere").run }
    assert_includes error.message, "the branches of nowhere cannot be read"
  end

  # The loose objects of the clone show that no copy was read: a copy of the files adds their objects.
  def test_a_remote_with_another_object_format_is_refused_before_any_work
    [%w[sha1 sha256], %w[sha256 sha1]].each do |ours, theirs|
      clone = repository("clone-#{ours}", ours)
      store = repository("store-#{theirs}.git", theirs, bare: true)
      write("new.md", "uncommitted\n", folder: clone)
      before = [git("count-objects", folder: clone), git("for-each-ref", folder: store)]
      message = assert_raises(ClaudeRuby::Repository::Error, ours) { ClaudeRuby::Backup.new(clone, store).run }.message
      assert_equal "#{clone}: #{store} keeps its objects in #{theirs} and this clone in #{ours}; create the remote with the format of the clone, " \
                   "such as git init --bare --object-format=#{ours}.", message
      assert_equal before, [git("count-objects", folder: clone), git("for-each-ref", folder: store)]
    end
  end

  # The message names the address and not the remote, because only one of its addresses has the other format.
  def test_one_push_address_of_another_object_format_stops_the_backup_to_all
    clone = repository("clone", "sha1")
    good = repository("good.git", "sha1", bare: true)
    bad = repository("bad.git", "sha256", bare: true)
    git("remote", "add", "both", good, folder: clone)
    [good, bad].each { |store| git("remote", "set-url", "--push", "--add", "both", store, folder: clone) }
    before = git("for-each-ref", folder: good)
    message = assert_raises(ClaudeRuby::Repository::Error) { ClaudeRuby::Backup.new(clone, "both").run }.message
    assert_includes message, "#{bad} keeps its objects in sha256"
    assert_equal before, git("for-each-ref", folder: good), "nothing goes to the other address"
  end

  def test_the_message_on_another_object_format_hides_what_can_be_a_password
    copies = ClaudeRuby::Backup::Copies.new(repository("clone", "sha1"), repository("store.git", "sha1", bare: true), nil)
    { "https://user:<password>@example.com/o/r" => "https://example.com/o/r", "https://example.com/o/r@v1" => "https://***@v1" }.each do |address, shown|
      error = assert_raises(ClaudeRuby::Repository::Error) { copies.send(:check_format, address, "0" * 64) }
      assert_includes error.message, " #{shown} keeps its objects in sha256"
    end
  end

  def test_a_remote_with_the_same_object_format_takes_the_branches_also_when_it_is_empty
    %w[sha1 sha256].product([true, false]).each do |format, empty|
      clone = repository("clone-#{format}-#{empty}", format)
      store = repository("store-#{format}-#{empty}.git", format, bare: true, commit: !empty)
      assert_equal %w[main], ClaudeRuby::Backup.new(clone, store).run, "#{format}, empty: #{empty}"
      assert_equal git("rev-parse", "main", folder: clone), git("rev-parse", "main", folder: store)
    end
  end

  # An empty remote shows no ID, and Git names no format of it, so a remote whose format is not known is not refused.
  def test_an_empty_remote_of_another_object_format_is_not_refused
    clone = repository("clone", "sha1")
    store = repository("empty-sha256.git", "sha256", bare: true, commit: false)
    assert_kind_of ClaudeRuby::Backup::Copies, ClaudeRuby::Backup::Copies.new(clone, store, nil)
  end

  # Git refuses the push and the question after it. The remote is an address with a password, which an alias leads to the
  # empty store.
  def test_the_error_for_an_empty_remote_of_another_object_format_is_one_line_without_the_command_and_the_password
    [%w[sha1 sha256], %w[sha256 sha1]].each do |ours, theirs|
      clone = repository("clone-#{ours}", ours)
      store = repository("empty-#{theirs}.git", theirs, bare: true, commit: false)
      address = "https://user:#{PASSWORD}@example.com/x.git"
      git("config", "url.#{store}.insteadOf", address, folder: clone)
      message = assert_raises(ClaudeRuby::Repository::Error, ours) { ClaudeRuby::Backup.new(clone, address).run }.message
      start = "#{clone}: what https://example.com/x.git has after the push cannot be read (git: "
      assert_match(/\A#{Regexp.escape(start)}\S.*\)\.\z/, message)
      ["--porcelain", PASSWORD].each { |hidden| refute_includes message, hidden }
    end
  end

  # A failure to read the format of the clone is not taken for a remote that cannot be read.
  def test_a_clone_whose_object_format_cannot_be_read_is_named
    clone = repository("clone", "sha1")
    store = repository("store.git", "sha1", bare: true)
    broken = Class.new(ClaudeRuby::Backup::Copies) do
      private def git(*arguments, **options)
        raise ClaudeRuby::Command::Failure.new("git rev-parse failed", "fatal: broken", 128) if arguments.include?("--show-object-format")

        super
      end
    end
    error = assert_raises(ClaudeRuby::Repository::Error) { broken.new(clone, store, nil) }
    assert_equal "#{clone}: the object format of the clone cannot be read (git: fatal: broken).", error.message
  end

  def test_the_command_takes_a_folder_and_a_remote
    assert_equal 0, ClaudeRuby::Cli.run(["backup", @folder, "store"])
    assert_equal git("rev-parse", "topic"), stored("topic")
    assert_equal 2, ClaudeRuby::Cli.run(["backup", @folder], err: StringIO.new)
  end

  def test_the_examples_of_the_guide_run
    FileUtils.mkdir_p(File.join(@dir, "path/to"))
    File.rename(@folder, File.join(@dir, "path/to/repository"))
    git("remote", "set-url", "store", @store, folder: File.join(@dir, "path/to/repository"))
    Dir.chdir(@dir) do
      assert_equal %w[main topic], eval(GUIDE[/^```ruby\n(.*?)^```/m, 1]).sort # rubocop:disable Security/Eval -- the guide's own code
      assert_equal 0, ClaudeRuby::Cli.run(GUIDE[/^claude_rb (backup .*)$/, 1].split)
    end
  end

  def test_a_folder_name_that_no_branch_can_have_is_changed
    names = { ".notes" => "wip/-notes", "a..b" => "wip/a-b", "x.lock" => "wip/x-", "y z" => "wip/y-z" }
    names.each_key { |name| write("a.md", "#{name}\n", folder: add_worktree(name, "--detach")) }
    assert_equal names.values.sort, backup.grep(/\Awip/).sort
  end

  def test_a_detached_worktree_that_moves_keeps_the_earlier_commits
    own = add_worktree("own", "--detach")
    commit_file("own.md", "one\n", folder: own)
    first = git("rev-parse", "HEAD", folder: own)
    backup
    git("checkout", "-q", "main", "--detach", folder: own)
    commit_file("own.md", "two\n", folder: own)
    backup
    joined = stored("detached/own")
    assert_equal ["two", first, git("rev-parse", "HEAD", folder: own)],
                 [git("show", "#{joined}:own.md", folder: @store), git("rev-parse", "#{joined}^2", folder: @store), git("rev-parse", "#{joined}^1", folder: @store)]
    backup
    assert_equal joined, stored("detached/own"), "no new copy without a change"
  end

  def test_a_clone_whose_git_folder_lies_elsewhere
    git("init", "-q", "--separate-git-dir", File.join(@dir, "elsewhere"))
    write("a.md", "changed\n")
    assert_includes backup, "wip/folder"
  end

  def test_a_new_file_outside_a_sparse_checkout_is_copied
    commit_file("in/f.md", "old\n")
    commit_file("out/g.md", "old\n")
    git("sparse-checkout", "set", "in")
    write("in/f.md", "changed\n")
    write("out/new.md", "new\n")
    backup
    assert_equal %w[changed old new], %w[in/f.md out/g.md out/new.md].map { |name| git("show", "wip/folder:#{name}", folder: @store) }
  end

  def test_a_split_index_leaves_no_file_in_the_clone
    git("config", "core.splitIndex", "true")
    write("a.md", "changed\n")
    git("add", "a.md")
    before = Dir.children(File.join(@folder, ".git")).sort
    write("a.md", "again\n")
    write("new.md", "new\n")
    backup
    assert_equal before, Dir.children(File.join(@folder, ".git")).sort
  end

  def test_a_clone_inside_a_worktree_is_only_a_commit_as_the_guide_says
    inner = File.join(@folder, "inner")
    git("clone", "-q", @folder, inner)
    write("inner/own.md", "own\n")
    backup
    assert_equal ["160000 commit #{git("rev-parse", "HEAD", folder: inner)}\tinner"], git("ls-tree", "wip/folder", "inner", folder: @store).lines.map(&:chomp)
  end

  def test_a_worktree_that_cannot_be_read_is_named_and_the_others_go_out
    File.delete(File.join(add_worktree("broken", "-b", "side"), ".git"))
    write("a.md", "changed\n")
    assert_match(%r{/broken has no copy}, assert_raises(ClaudeRuby::Backup::Error) { backup }.message)
    assert_equal [git("rev-parse", "side"), "changed"], [stored("side"), git("show", "wip/folder:a.md", folder: @store)]
  end

  def test_a_worktree_without_a_commit_makes_no_new_copy_without_a_change
    git("switch", "-q", "--orphan", "fresh")
    copies = %w[1 2 2 2].map do |text|
      write("n.md", "#{text}\n")
      backup
      stored("wip/folder")
    end
    assert_equal 2, copies.uniq.size
  end

  def test_a_branch_that_no_copy_can_lie_beside_is_named
    git("branch", "wip")
    write("a.md", "changed\n")
    assert_includes assert_raises(ClaudeRuby::Backup::Error) { backup }.message, "need the name wip;"
  end
end
