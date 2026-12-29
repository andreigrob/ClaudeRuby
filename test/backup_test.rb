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

  def test_a_rebased_branch_is_named_and_not_forced_and_the_others_go_out
    backup
    before = stored("topic")
    git("commit", "-q", "--amend", "-m", "Other")
    git("branch", "more")
    message = assert_raises(ClaudeRuby::Backup::Error) { backup }.message
    assert_includes message, "store did not take topic (git:"
    assert_equal [before, git("rev-parse", "more")], [stored("topic"), stored("more")]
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
    git("config", "user.useConfigOnly", "true")
    %w[user.name user.email].each { |name| git("config", "--unset", name) }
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
