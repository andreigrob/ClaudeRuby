require "minitest/autorun"
require_relative "git_sandbox"

# A folder that two clones change: with `remote: merge`, sync merges what the other one pushed.
class SyncMergeTest < Minitest::Test
  include GitSandbox

  def setup
    super
    @other = File.join(@dir, "other")
    FileUtils.cp_r(@folder, @other)
  end

  def sync(folder: @folder, **settings) = ClaudeRuby::Sync.new(folder, remote: :merge, **settings).run

  def push_other(name, text)
    commit_file(name, text, folder: @other)
    git("push", "-q", folder: @other)
    head(@other)
  end

  def on_remote(name) = git("show", "main:#{name}", folder: @remote)

  def test_the_commits_of_both_are_on_the_remote
    theirs = push_other("theirs.md", "x\n")
    write("a.md", "two\n")
    assert_equal ["a.md"], sync
    assert_equal %w[x two], [on_remote("theirs.md"), on_remote("a.md")]
    assert_equal [head, theirs], [head(@remote), git("rev-parse", "main^2", folder: @remote)]
  end

  def test_changes_in_different_places_of_one_file_are_merged
    commit_file("a.md", "one\n2\n3\n4\n5\n")
    git("push", "-q")
    git("pull", "-q", folder: @other)
    push_other("a.md", "ONE\n2\n3\n4\n5\n")
    write("a.md", "one\n2\n3\n4\nFIVE\n")
    sync
    assert_equal "ONE\n2\n3\n4\nFIVE", on_remote("a.md")
  end

  def test_without_a_change_gets_the_commits_of_others_and_makes_none
    theirs = push_other("theirs.md", "x\n")
    gh = FakeGh.new("private")
    assert_empty sync(checks: [:private], gh:)
    assert_equal [theirs, theirs, 0], [head, head(@remote), gh.calls]
  end

  def test_a_commit_that_waits_is_merged_and_sent
    push_other("theirs.md", "x\n")
    commit_file("b.md", "x\n")
    assert_empty sync
    assert_equal head, head(@remote)
  end

  def test_a_conflict_is_undone_and_named_and_the_change_stays_committed
    theirs = push_other("a.md", "theirs\n")
    write("a.md", "mine\n")
    message = assert_raises(ClaudeRuby::Repository::Error) { sync }.message
    assert_includes message, "conflict with the ones here in a.md;"
    assert_equal theirs, head(@remote), "nothing may be pushed"
    assert_equal ["mine", ""], [git("show", "HEAD:a.md"), git("status", "--porcelain")]
    assert_equal "mine\n", ClaudeRuby::Text.read(File.join(@folder, "a.md"))
    assert_includes assert_raises(ClaudeRuby::Repository::Error) { sync }.message, "a.md", "the next run must report it again"
  end

  def test_a_merge_that_cannot_be_signed_changes_nothing
    push_other("theirs.md", "x\n")
    commit_file("b.md", "x\n")
    before = head
    { "commit.gpgSign" => "true", "gpg.program" => "no-such-program" }.each { |name, value| git("config", name, value) }
    assert_raises(ClaudeRuby::Command::Failure) { sync }
    assert_equal [before, ""], [head, git("status", "--porcelain")]
  end

  def test_the_merge_settings_of_the_user_do_not_stop_it
    git("config", "merge.ff", "only")
    git("config", "branch.main.mergeOptions", "--no-commit")
    push_other("theirs.md", "x\n")
    write("a.md", "two\n")
    sync
    assert_equal head, head(@remote)
  end

  def test_what_the_merge_adds_is_checked_before_the_push
    write(".gitattributes", "a.md merge=add\n")
    git("add", "-A")
    git("commit", "-q", "-m", "Attributes")
    git("push", "-q")
    git("pull", "-q", folder: @other)
    git("config", "merge.add.driver", "echo #{SECRET} > %A")
    theirs = push_other("a.md", "theirs\n")
    write("a.md", "mine\n")
    message = assert_raises(ClaudeRuby::Sync::Error) { sync }.message
    assert_match(/\ANothing was pushed: a\.md:1 of commit/, message)
    assert_equal theirs, head(@remote)
  end

  def test_only_changes_in_the_named_folders_are_merged
    theirs = push_other("items/7/theirs.md", "x\n")
    write("a.md", "two\n")
    assert_equal ["a.md"], sync(incoming: %w[other items !their !theirs.md.txt])
    assert_equal ["x", theirs], [on_remote("items/7/theirs.md"), git("rev-parse", "main^2", folder: @remote)]
  end

  # Each case has a name that only looks like the folder, or a file of the rules of this folder.
  def test_a_change_outside_of_the_named_folders_is_refused_and_nothing_changes
    %w[a.md items.md items-2/x.md Items/x.md sub/items/x.md .claude_rb.yml items/RULES.md items/7/rules.md items/.tool/x.md].each do |name|
      id = git("hash-object", "-w", "--stdin", folder: @other, input: "theirs\n")
      git("update-index", "--add", "--cacheinfo", "100644,#{id},#{name}", folder: @other) # keeps the letter case on Windows
      git("commit", "-q", "-m", "Add", folder: @other)
      git("push", "-q", folder: @other)
      theirs = head(@other)
      commit_file("mine.md", "#{name}\n")
      before = head
      message = assert_raises(ClaudeRuby::Repository::Error, name) { sync(incoming: %w[items !RULES.md !.tool]) }.message
      assert_includes message, "others changed #{name}, and only plain files below items without the names rules.md, .tool are", name
      assert_equal [before, "", theirs], [head, git("status", "--porcelain"), head(@remote)], name
      git("reset", "-q", "--hard", "HEAD~1", folder: @other)
      git("push", "-q", "--force", folder: @other)
    end
  end

  def test_a_deleted_file_outside_of_the_named_folders_is_refused
    git("rm", "-q", "a.md", folder: @other)
    push_other("items/x.md", "x\n")
    assert_includes assert_raises(ClaudeRuby::Repository::Error) { sync(incoming: ["items"]) }.message, "others changed a.md"
    assert_path_exists File.join(@folder, "a.md")
  end

  def test_a_file_moved_into_a_named_folder_counts_at_its_old_place
    FileUtils.mkdir_p(File.join(@other, "items"))
    git("mv", "a.md", "items/a.md", folder: @other)
    push_other("items/x.md", "x\n")
    assert_includes assert_raises(ClaudeRuby::Repository::Error) { sync(incoming: ["items"]) }.message, "others changed a.md,"
  end

  def test_a_link_and_a_submodule_in_a_named_folder_are_refused
    { "120000" => git("hash-object", "-w", "a.md", folder: @other), "160000" => head(@other) }.each do |mode, id|
      git("update-index", "--add", "--cacheinfo", "#{mode},#{id},items/#{mode}", folder: @other)
      git("commit", "-q", "-m", "Add", folder: @other)
      git("push", "-q", folder: @other)
      assert_includes assert_raises(ClaudeRuby::Repository::Error, mode) { sync(incoming: ["items"]) }.message, "items/#{mode}"
    end
  end

  def test_after_a_merge_by_hand_the_next_run_goes_on
    push_other("b.md", "x\n")
    write("a.md", "two\n")
    assert_raises(ClaudeRuby::Repository::Error) { sync(incoming: ["items"]) }
    git("merge", "-q", "--no-edit", "@{upstream}")
    assert_empty sync(incoming: ["items"])
    assert_equal head, head(@remote)
  end

  def test_the_command_takes_the_folders_after_the_one_to_sync
    write(".claude_rb.yml", "sync:\n  remote: merge\n")
    sync
    git("pull", "-q", folder: @other)
    push_other("items/7/claim.md", "claim\n")
    assert_equal [0, "claim"], [ClaudeRuby::Cli.run(["sync", @folder, "items"]), git("show", "HEAD:items/7/claim.md")]
    push_other("RULES.md", "changed\n")
    err = StringIO.new
    assert_equal 1, ClaudeRuby::Cli.run(["sync", @folder, "items"], err:)
    assert_match(/\Aclaude_rb sync: .*others changed RULES\.md, .*\n\z/, err.string)
    refute_path_exists File.join(@folder, "RULES.md")
    assert_equal 0, ClaudeRuby::Cli.run(["sync", @folder]), "without folders, everything is merged"
    assert_path_exists File.join(@folder, "RULES.md")
    assert_equal 2, ClaudeRuby::Cli.run(["sync"], err:)
  end

  def test_the_secrets_of_others_are_not_reported
    push_other("theirs.md", "#{SECRET}\n")
    write("a.md", "two\n")
    assert_equal ["a.md"], sync
  end

  def test_a_refused_change_is_not_committed
    before = head
    write("a.md", "#{SECRET}\n")
    assert_match(/\ANothing was committed or pushed/, assert_raises(ClaudeRuby::Sync::Error) { sync }.message)
    assert_equal before, head
  end

  def test_the_repository_can_choose_it
    write(".claude_rb.yml", "sync:\n  remote: merge\n")
    push_other("theirs.md", "x\n")
    ClaudeRuby::Sync.new(@folder).run
    assert_equal head, head(@remote)
  end

  def test_an_unknown_mode_is_named_with_the_known_ones
    error = assert_raises(ArgumentError) { ClaudeRuby::Sync.new(@folder, remote: :force) }
    assert_equal "Unknown remote mode force; use one of refuse, merge.", error.message
  end

  def test_two_runs_in_one_folder_wait_for_each_other
    write("a.md", "two\n")
    run = nil
    ClaudeRuby::FileLock.hold([@folder]) do
      run = Thread.new { sync }
      refute run.join(0.3), "the folder is held by another run"
    end
    assert_equal ["a.md"], run.value
  end

  # An ignored file has no copy in Git, so nothing may replace it.
  def assert_keeps_ignored(path, mine = path)
    write(".git/info/exclude", "*.cfg\n")
    write(mine, "my own\n")
    message = assert_raises(ClaudeRuby::Repository::Error) { sync }.message
    assert_includes message, mine
    assert_equal "my own\n", ClaudeRuby::Text.read(File.join(@folder, mine))
    refute_equal head, head(@remote)
  end

  def test_an_ignored_file_is_kept_from_a_merge
    push_other("local.cfg", "theirs\n")
    write("a.md", "two\n")
    assert_keeps_ignored("local.cfg")
  end

  def test_an_ignored_file_is_kept_from_a_fast_forward
    push_other("local.cfg", "theirs\n")
    assert_keeps_ignored("local.cfg")
  end

  def test_an_ignored_file_is_kept_from_a_new_folder_and_from_a_file_over_its_folder
    push_other("x.cfg/theirs.md", "theirs\n")
    assert_keeps_ignored("x.cfg/theirs.md", "x.cfg")
  end

  def test_an_ignored_file_in_a_folder_is_kept_from_a_file_with_the_name_of_the_folder
    push_other("sub", "theirs\n")
    assert_keeps_ignored("sub", "sub/my.cfg")
  end

  def test_an_ignored_file_is_kept_from_a_conflict
    write("local.cfg", "theirs\n", folder: @other)
    push_other("a.md", "theirs\n")
    write("a.md", "mine\n")
    write(".git/info/exclude", "*.cfg\n")
    write("local.cfg", "my own\n")
    assert_includes assert_raises(ClaudeRuby::Repository::Error) { sync }.message, "a.md"
    assert_equal "my own\n", ClaudeRuby::Text.read(File.join(@folder, "local.cfg"))
  end

  def test_a_tracked_file_can_become_a_folder_and_change_its_letter_case
    commit_file("Case.md", "x\n")
    git("push", "-q")
    git("pull", "-q", folder: @other)
    git("mv", "Case.md", "case.md", folder: @other)
    git("rm", "-q", "a.md", folder: @other)
    push_other("a.md/inner.md", "x\n")
    assert_empty sync
    assert_equal head(@remote), head
    assert_equal "x\n", ClaudeRuby::Text.read(File.join(@folder, "a.md/inner.md"))
  end

  def test_a_secret_that_was_taken_back_from_the_remote_is_not_sent_again
    commit_file("s.md", "#{SECRET}\n")
    git("push", "-q")
    git("update-ref", "refs/heads/main", "main~1", folder: @remote)
    write("a.md", "two\n")
    assert_match(/\ANothing was pushed: s\.md:1 of commit/, assert_raises(ClaudeRuby::Sync::Error) { sync }.message)
    assert_equal git("rev-parse", "main~2"), head(@remote)
  end

  # The next run would send the old commit of the submodule as a change made here.
  def test_a_submodule_that_others_moved_is_refused
    inner = File.join(@dir, "inner")
    git("clone", "-q", @remote, inner, folder: @dir)
    { "user.name" => "Test", "user.email" => "test@example.com" }.each { |name, value| git("config", name, value, folder: inner) }
    git("-c", "protocol.file.allow=always", "submodule", "--quiet", "add", inner, "sub")
    git("commit", "-q", "-m", "Add a submodule")
    git("push", "-q")
    git("pull", "-q", folder: @other)
    commit_file("s.md", "two\n", folder: inner)
    git("update-index", "--cacheinfo", "160000,#{git('rev-parse', 'HEAD', folder: inner)},sub", folder: @other)
    git("commit", "-q", "-m", "Move the submodule", folder: @other)
    git("push", "-q", folder: @other)
    2.times { assert_includes assert_raises(ClaudeRuby::Repository::Error) { sync }.message, "the submodule sub." }
    assert_equal head(@other), head(@remote)
  end

  def test_a_fetch_of_another_program_during_the_merge_adds_nothing_unchecked
    write(".git/info/exclude", "*.cfg\n")
    write("local.cfg", "my own\n")
    first = push_other("theirs.md", "x\n")
    fetch = -> { push_other("local.cfg", "theirs\n") && git("fetch", "-q") }
    repository = ClaudeRuby::Repository.new(@folder)
    repository.define_singleton_method(:check_out) { |*arguments| fetch.call && super(*arguments) }
    repository.merge_upstream
    assert_equal [first, "my own\n"], [head, ClaudeRuby::Text.read(File.join(@folder, "local.cfg"))]
  end

  # Yields while Git cannot replace the file: an open one on Windows, an immutable one for root, whom no right of a folder
  # stops, and one in a folder without the right to write elsewhere.
  def hold(name)
    path = File.join(@folder, name)
    return File.open(path) { yield } if Gem.win_platform?
    return immutable(path) { yield } if Process.euid.zero?

    File.chmod(0o555, File.dirname(path))
    yield
  ensure
    File.chmod(0o755, File.dirname(path))
  end

  # Yields while the file has the attribute immutable of Linux, which root needs the right CAP_LINUX_IMMUTABLE to set;
  # where chattr cannot set it, the test is skipped with chattr's own reason. A delete of the file by Ruby then raises
  # EPERM, which Busy.retry does not try again, so as root the stop comes at once, without the second of retries that
  # the EACCES of a read-only folder goes through.
  def immutable(path)
    output, status = begin
      ClaudeRuby::Command.combined("chattr", "+i", path)
    rescue ClaudeRuby::Command::Missing => error # outside the yield, so that no Missing of the test becomes a skip
      [error.message, nil]
    end
    skip "root cannot hold a file here: chattr +i failed (#{output.strip})" unless status&.zero?
    begin
      yield
    ensure
      ClaudeRuby::Command.capture("chattr", "-i", path) # a failure shows, instead of a file that stays immutable
    end
  end

  def test_a_merge_that_stops_half_way_leaves_the_files_as_they_were
    %w[b.md k/c.md Case.md].each { |name| write(name, "old\n") }
    git("add", "-A")
    git("commit", "-q", "-m", "Files")
    git("push", "-q")
    git("pull", "-q", folder: @other)
    git("mv", "Case.md", "case.md", folder: @other)
    %w[a-new.md b.md].each { |name| write(name, "new\n", folder: @other) }
    write("k/c.md", "old\nmore\n", folder: @other) # begins with the text that is held here
    theirs = push_other("z.md", "new\n")
    hold("k/c.md") { assert_raises(ClaudeRuby::Command::Failure) { sync } }
    assert_equal ["", "old"], [git("status", "--porcelain"), ClaudeRuby::Text.read(File.join(@folder, "b.md")).chomp]
    refute_path_exists File.join(@folder, "z.md")
    assert_empty sync
    assert_equal [theirs, theirs, ""], [head, head(@remote), git("status", "--porcelain")]
  end

  # Files of others are b.md and c.cfg; c.cfg is marked as unchanged here and has a text of its own.
  def assert_keeps_marked(*changed)
    %w[b.md c.cfg k/c.md].each { |name| write(name, "old\n") }
    git("add", "-A")
    git("commit", "-q", "-m", "Files")
    git("push", "-q")
    git("pull", "-q", folder: @other)
    changed.each { |name| write(name, "new\n", folder: @other) }
    push_other("z.md", "new\n")
    git("update-index", "--assume-unchanged", "c.cfg")
    write("c.cfg", "my own\n")
    yield
    assert_equal %W[my\ own old], %w[c.cfg b.md].map { |name| ClaudeRuby::Text.read(File.join(@folder, name)).chomp }
    assert_empty git("status", "--porcelain")
  end

  def test_a_file_that_is_marked_as_unchanged_keeps_its_text
    assert_keeps_marked("b.md", "c.cfg") { assert_match(/c\.cfg/, assert_raises(ClaudeRuby::Command::Failure) { sync }.message) }
  end

  def test_a_marked_file_keeps_its_text_when_another_file_stops_the_merge
    assert_keeps_marked("b.md", "k/c.md") { hold("k/c.md") { assert_raises(ClaudeRuby::Command::Failure) { sync } } }
  end

  def test_a_link_of_a_stopped_merge_is_removed
    skip "the right to make links is needed" if Gem.win_platform?
    write("k/c.md", "old\n")
    git("add", "-A")
    git("commit", "-q", "-m", "Files")
    git("push", "-q")
    git("pull", "-q", folder: @other)
    File.symlink("nowhere", File.join(@other, "a-link"))
    push_other("k/c.md", "new\n")
    message = hold("k/c.md") { assert_raises(ClaudeRuby::Command::Failure) { sync }.message }
    assert_includes message, "k/c.md"
    assert_empty git("status", "--porcelain")
  end

  def test_a_commit_of_another_program_during_the_merge_stays_on_the_branch
    push_other("theirs.md", "x\n")
    repository = ClaudeRuby::Repository.new(@folder)
    test = self
    repository.define_singleton_method(:check_out) { |*arguments| super(*arguments).tap { test.commit_file("own.md", "x\n") } }
    assert_raises(ClaudeRuby::Command::Failure) { repository.merge_upstream }
    assert_equal "By hand", git("log", "-1", "--format=%s")
    assert_empty sync
    assert_equal %w[x x], [on_remote("own.md"), on_remote("theirs.md")]
  end

  # Files that both clones have.
  def share(*names)
    names.each { |name| write(name, "old\n") }
    git("add", "-A")
    git("commit", "-q", "-m", "Files")
    git("push", "-q")
    git("pull", "-q", folder: @other)
  end

  def test_a_removed_file_that_cannot_be_deleted_does_not_come_back
    share("b.md", "k/gone.md")
    git("rm", "-q", "b.md", "k/gone.md", folder: @other)
    push_other("z.md", "new\n")
    write("a.md", "mine\n")
    message = hold("k/gone.md") { assert_raises(ClaudeRuby::Repository::Error) { sync }.message }
    assert_includes message, "k/gone.md"
    assert_equal ["", "old\n"], [git("status", "--porcelain"), ClaudeRuby::Text.read(File.join(@folder, "b.md"))]
    assert_empty sync
    assert_equal %w[a.md z.md], git("ls-tree", "-r", "--name-only", "main", folder: @remote).split
    refute_path_exists File.join(@folder, "k/gone.md")
  end

  def test_a_file_that_becomes_a_folder_is_put_back_after_a_stop
    share("b.md", "k/c.md")
    git("rm", "-q", "b.md", folder: @other)
    write("b.md/inner.md", "new\n", folder: @other)
    push_other("k/c.md", "new\n")
    hold("k/c.md") { assert_raises(ClaudeRuby::Command::Failure) { sync } }
    assert_equal ["", "old\n"], [git("status", "--porcelain"), ClaudeRuby::Text.read(File.join(@folder, "b.md"))]
    assert_empty sync
    assert_equal "new\n", ClaudeRuby::Text.read(File.join(@folder, "b.md/inner.md"))
  end

  def read(name) = File.binread(File.join(@folder, name))

  def test_a_new_file_that_cannot_be_written_changes_nothing
    share("b.md", "c.md")
    git("config", "filter.broken.smudge", "false")
    git("config", "filter.broken.required", "true")
    write(".gitattributes", "z.md filter=broken\n", folder: @other)
    write("b.md", "new\n", folder: @other)
    push_other("z.md", "new\n")
    assert_raises(ClaudeRuby::Command::Failure) { sync }
    assert_equal ["", "old\n"], [git("status", "--porcelain"), read("b.md")]
    assert_empty Dir.glob(File.join(@folder, ".git/claude_rb-*"))
  end

  def test_an_index_that_another_program_holds_puts_every_file_back
    share("b.md", "k/gone.md")
    git("rm", "-q", "k/gone.md", folder: @other)
    write("b.md", "new\n", folder: @other)
    push_other("n/new.md", "new\n")
    lock = File.join(@folder, ".git/index.lock")
    repository = ClaudeRuby::Repository.new(@folder)
    repository.define_singleton_method(:git) do |*arguments, **options|
      File.binwrite(lock, "") if arguments.first(2) == %w[read-tree -m]
      super(*arguments, **options)
    end
    assert_raises(ClaudeRuby::Command::Failure) { repository.merge_upstream }
    File.delete(lock)
    assert_equal ["", "old\n", "old\n"], [git("status", "--porcelain"), read("b.md"), read("k/gone.md")]
    refute_path_exists File.join(@folder, "n/new.md")
  end

  # Runs the block, and then merges, when Git is about to change the files. Returns the message of the stop.
  def stop_after(&change)
    repository = ClaudeRuby::Repository.new(@folder)
    repository.define_singleton_method(:git) do |*arguments, **options|
      change.call if arguments.first(2) == %w[read-tree -m]
      super(*arguments, **options)
    end
    assert_raises(ClaudeRuby::Repository::Error) { repository.merge_upstream }.message
  end

  def test_a_file_that_the_user_writes_during_a_stopped_merge_is_kept
    share("b.md")
    write("b.md", "new\n", folder: @other)
    push_other("z.md", "theirs\n")
    message = stop_after { write("z.md", "mine\n") }
    assert_match(/overwritten.*Look at z\.md/m, message)
    assert_equal ["mine\n"], Dir.glob(File.join(@folder, ".git/claude_rb-*/found/z.md")).map { |file| File.binread(file) }
    assert_equal ["", "old\n"], [git("status", "--porcelain"), read("b.md")]
  end

  def test_a_half_written_file_of_a_stopped_merge_is_put_back
    share("b.md", "d.md")
    %w[b.md d.md].each { |name| write(name, "new text\n", folder: @other) }
    push_other("a-new.md", "new text\n")
    repository = ClaudeRuby::Repository.new(@folder)
    test = self
    repository.define_singleton_method(:git) do |*arguments, **options|
      { "a-new.md" => "new", "b.md" => "new te", "d.md" => "" }.each { |name, text| test.write(name, text) } if arguments.first(2) == %w[read-tree -m]
      super(*arguments, **options)
    end
    assert_raises(ClaudeRuby::Command::Failure) { repository.merge_upstream }
    assert_equal ["", "old\n", "old\n"], [git("status", "--porcelain"), read("b.md"), read("d.md")]
    assert_empty Dir.glob(File.join(@folder, ".git/claude_rb-*"))
  end

  # Gives the files their texts when Git is about to change them, as a stop at a full disk leaves them, so that Git refuses
  # the merge, and runs the block there too. Returns the error of the stop and the number of runs of `git cat-file`.
  def stop_with(texts, repository: ClaudeRuby::Repository.new(@folder), &before)
    folder = @folder
    reads = 0
    repository.define_singleton_method(:command) do |arguments|
      reads += 1 if arguments.first == "cat-file"
      super(arguments)
    end
    repository.define_singleton_method(:git) do |*arguments, **options|
      if arguments.first(2) == %w[read-tree -m]
        texts.each { |name, text| File.binwrite(File.join(folder, name), text) }
        before&.call
      end
      super(*arguments, **options)
    end
    [assert_raises(ClaudeRuby::Command::Failure, ClaudeRuby::Repository::Error) { repository.merge_upstream }, reads]
  end

  def test_a_stopped_merge_reads_the_changed_files_with_one_git_process
    names = (1..20).map { |number| "f#{number}.md" }
    share(*names)
    names.each { |name| write(name, "new\n", folder: @other) }
    push_other("z.md", "new\n")
    _, reads = stop_with((names + ["z.md"]).to_h { |name| [name, "new\n"] })
    assert_equal [1, "", "old\n"], [reads, git("status", "--porcelain"), read("f20.md")]
    refute_path_exists File.join(@folder, "z.md")
  end

  # An error of the system while Git reads the objects, such as EINVAL from a pipe on Windows, counts each file as not
  # from the change, so that all of them are put back and the message names the folder with the copies.
  def test_an_error_of_the_system_while_git_reads_the_objects_puts_the_files_back
    share("f1.md", "f2.md")
    %w[f1.md f2.md].each { |name| write(name, "new\n", folder: @other) }
    push_other("z.md", "new\n")
    repository = ClaudeRuby::Repository.new(@folder)
    repository.define_singleton_method(:git_parts) { |*, **| raise Errno::EINVAL, "write" }
    error, = stop_with(%w[f1.md f2.md z.md].to_h { |name| [name, "new\n"] }, repository:)
    assert_match(/the merge was stopped.*claude_rb-/m, error.message)
    assert_equal ["", "old\n", "old\n"], [git("status", "--porcelain"), read("f1.md"), read("f2.md")]
  end

  # A link holds the object as it is, a file the object after its filters, or the beginning of it. A filter that fails, a
  # missing object and a text of the user are not from the change, and none of them stops the others. A path that starts
  # with a blank or a tab gets its own attributes, not those of the path without them.
  def test_each_file_of_a_stopped_merge_is_judged_on_its_own
    write(".gitattributes", "*.txt eol=crlf\na-broken.dat filter=broken\n?lead.txt -text\n?tab.txt -text\n")
    blank = Gem.win_platform? ? [" lead.txt"] : [" lead.txt", "\ttab.txt"] # Windows has no tab in a name
    share("b.txt", "c.md", "gone.md", "mine.md", *blank)
    added = { "a-broken.dat" => "new\n", "d with blanks.md" => "new\n", "\u00e4\u00df.md" => "new\n", "z.md" => "new\n" }
    added["e\nline.md"] = "new\n" unless Gem.win_platform? # Windows has no newline in a name
    { "b.txt" => "new\n", "c.md" => "new text\n", "gone.md" => "new gone\n", "mine.md" => "new\n", **blank.to_h { |name| [name, "new\n"] }, **added }.each { |name, text| write(name, text, folder: @other) }
    File.symlink("two\nlines", File.join(@other, "link.txt")) unless Gem.win_platform? # a filter would end its lines in CRLF
    push_other("mine.md", "theirs\n")
    # Global, after the other clone is done: a sandbox can run Git reads without the programs that .git/config names.
    git("config", "--global", "filter.broken.smudge", "false")
    git("config", "--global", "filter.broken.required", "true")
    texts = { "b.txt" => "new\r\n", "c.md" => "new te", "gone.md" => "new gone\n", "mine.md" => "mine\n", **blank.to_h { |name| [name, "new\n"] }, **added }
    error, reads = stop_with(texts) do
      File.symlink("two\nlines", File.join(@folder, "link.txt")) unless Gem.win_platform?
      object = git("rev-parse", "@{upstream}:gone.md").then { |id| File.join(@folder, ".git/objects", id[0, 2], id[2..]) }
      File.chmod(0o644, object)
      File.delete(object)
    end
    found = Dir.glob("**/*", base: Dir.glob(File.join(@folder, ".git/claude_rb-*/found")).first.to_s).sort
    assert_equal [%w[a-broken.dat gone.md mine.md], (Gem.win_platform? ? 2 : 3) + blank.size], [found, reads], error.message
    assert_equal ["", "old\n", "old\n", "old\n", *blank.map { "old\n" }], [git("status", "--porcelain"), read("b.txt"), read("c.md"), read("mine.md"), *blank.map { |name| read(name) }]
    assert_empty [*added.keys, "link.txt"].select { |name| ClaudeRuby::Path.entry(@folder, name) }
  end

  def test_a_file_that_others_add_outside_a_sparse_checkout_stays_on_the_remote
    share("in/f.md", "out/g.md")
    git("sparse-checkout", "set", "in")
    push_other("out/new.md", "new\n")
    assert_empty sync
    assert_empty git("status", "--porcelain")
    git("sparse-checkout", "disable")
    assert_empty sync
    assert_equal ["new", "new\n"], [on_remote("out/new.md"), read("out/new.md")]
  end

  def test_a_note_in_the_folder_of_a_submodule_without_files_is_kept
    add_submodule
    sync
    write("sub/note.txt", "mine\n")
    git("update-index", "--cacheinfo", "160000,#{head(@other)},sub", folder: @other)
    push_other("z.md", "newer\n")
    sync
    assert_equal "mine\n", read("sub/note.txt")
    git("rm", "-q", "--cached", "sub", folder: @other)
    push_other("z.md", "newest\n")
    sync
    assert_equal "mine\n", read("sub/note.txt")
  end

  def test_the_attributes_of_others_hold_for_the_files_of_the_same_merge
    share("b.txt", "k/c.md")
    write(".gitattributes", "*.txt eol=crlf\n", folder: @other)
    write("b.txt", "new\n", folder: @other)
    push_other("k/c.md", "new\n")
    hold("k/c.md") { assert_raises(ClaudeRuby::Command::Failure) { sync } }
    assert_equal ["", "old\n"], [git("status", "--porcelain"), read("b.txt")]
    assert_empty sync
    assert_equal ["", "new\r\n"], [git("status", "--porcelain"), read("b.txt")]
  end

  # Others add a submodule that has no files in either clone.
  def add_submodule
    Dir.mkdir(File.join(@other, "sub"))
    git("update-index", "--add", "--cacheinfo", "160000,#{head(@other)},sub", folder: @other)
    push_other("z.md", "new\n")
  end

  def test_a_submodule_that_others_add_stays
    add_submodule
    assert_empty sync
    assert_empty git("status", "--porcelain")
    assert_match(/\A160000/, git("ls-tree", "main", "sub", folder: @remote))
  end

  def test_files_with_converted_newlines_are_put_back_after_a_stop
    git("config", "core.autocrlf", "true")
    share("b.md", "k/c.md")
    write("b.md", "new\n", folder: @other)
    push_other("k/c.md", "new\n")
    hold("k/c.md") { assert_raises(ClaudeRuby::Command::Failure) { sync } }
    assert_equal ["", "old\n"], [git("status", "--porcelain"), read("b.md")]
  end

  def test_a_removed_file_that_the_user_changes_during_the_merge_is_kept
    share("b.md", "gone.md")
    git("rm", "-q", "gone.md", folder: @other)
    push_other("b.md", "new\n")
    repository = ClaudeRuby::Repository.new(@folder)
    test = self
    repository.define_singleton_method(:git) do |*arguments, **options|
      super(*arguments, **options).tap { test.write("gone.md", "mine\n") if arguments.first(2) == %w[read-tree -n] }
    end
    message = assert_raises(ClaudeRuby::Repository::Error) { repository.merge_upstream }.message
    assert_includes message, "gone.md was changed during the merge"
    assert_equal ["mine\n"], Dir.glob(File.join(@folder, ".git/claude_rb-*/found/gone.md")).map { |file| File.binread(file) }
    assert_equal ["", "old\n"], [git("status", "--porcelain"), read("b.md")]
  end

  def test_a_file_that_becomes_nested_folders_is_put_back_after_a_stop
    share("b.md", "k/c.md")
    git("rm", "-q", "b.md", folder: @other)
    write("b.md/x/inner.md", "new\n", folder: @other)
    push_other("k/c.md", "new\n")
    hold("k/c.md") { assert_raises(ClaudeRuby::Command::Failure) { sync } }
    assert_equal ["", "old\n"], [git("status", "--porcelain"), read("b.md")]
  end

  def test_a_new_letter_case_and_text_go_back_after_a_stop
    share("Case.md", "k/c.md")
    git("mv", "Case.md", "case.md", folder: @other)
    write("case.md", "new\n", folder: @other)
    push_other("k/c.md", "new\n")
    hold("k/c.md") { assert_raises(ClaudeRuby::Command::Failure) { sync } }
    assert_equal ["", "old\n"], [git("status", "--porcelain"), read("Case.md")]
    assert_empty Dir.glob(File.join(@folder, ".git/claude_rb-*"))
  end

  def test_a_link_to_a_folder_can_become_a_folder
    skip "the right to make links is needed" if Gem.win_platform?
    write("../outside/x.md", "outside\n")
    File.symlink("../outside", File.join(@folder, "k"))
    commit_file("a.md", "x\n")
    git("add", "-A")
    git("commit", "-q", "-m", "Link", "--allow-empty")
    git("push", "-q")
    git("pull", "-q", folder: @other)
    File.delete(File.join(@other, "k"))
    push_other("k/x.md", "new\n")
    assert_empty sync
    assert_equal ["new\n", "outside\n"], [read("k/x.md"), read("../outside/x.md")]
  end

  def test_a_removed_file_that_is_held_for_a_moment_does_not_stop_the_merge
    share("k/gone.md")
    git("rm", "-q", "k/gone.md", folder: @other)
    push_other("z.md", "new\n")
    delete = File.method(:delete)
    refusals = 3
    File.define_singleton_method(:delete) { |*paths| paths.first.end_with?("gone.md") && (refusals -= 1) >= 0 ? raise(Errno::EACCES) : delete.call(*paths) }
    assert_empty sync
    refute_path_exists File.join(@folder, "k/gone.md")
  ensure
    File.define_singleton_method(:delete, delete)
  end

  def test_a_text_that_is_saved_while_a_removed_file_is_held_is_kept
    share("gone.md")
    git("rm", "-q", "gone.md", folder: @other)
    push_other("z.md", "new\n")
    delete = File.method(:delete)
    held = File.join(@folder, "gone.md")
    File.define_singleton_method(:delete) do |*paths|
      next delete.call(*paths) unless paths == [held] && File.binread(held) == "old\n"

      File.binwrite(held, "mine\n")
      raise Errno::EACCES
    end
    assert_match(/gone\.md was changed during the merge.*Look at gone\.md/m, assert_raises(ClaudeRuby::Repository::Error) { sync }.message)
    assert_equal ["mine\n"], Dir.glob(File.join(@folder, ".git/claude_rb-*/found/gone.md")).map { |file| File.binread(file) }
  ensure
    File.define_singleton_method(:delete, delete)
  end

  def test_an_ignored_file_that_appears_during_the_merge_is_kept
    File.binwrite(File.join(@folder, ".git/info/exclude"), "*.cfg\n")
    push_other("local.cfg", "theirs\n")
    repository = ClaudeRuby::Repository.new(@folder)
    file = File.join(@folder, "local.cfg")
    repository.define_singleton_method(:git) do |*arguments, **options|
      super(*arguments, **options).tap { File.binwrite(file, "mine\n") if arguments.first(2) == %w[read-tree -n] }
    end
    error = assert_raises(ClaudeRuby::Repository::Error) { repository.merge_upstream }
    assert_match(/Look at local\.cfg: the folder (.+) has in/, error.message)
    assert_equal "mine\n", File.binread(File.join(error.message[/the folder (.+) has in/, 1], "found/local.cfg"))
  end

  def test_an_interrupt_goes_on_and_keeps_the_text_of_the_user
    share("b.md")
    push_other("b.md", "new\n")
    repository = ClaudeRuby::Repository.new(@folder)
    test = self
    repository.define_singleton_method(:git) do |*arguments, **options|
      super(*arguments, **options).tap do
        next unless arguments.first(2) == %w[read-tree -m]

        test.write("b.md", "mine\n")
        raise Interrupt
      end
    end
    assert_raises(Interrupt) { repository.merge_upstream }
    assert_equal "old\n", read("b.md")
    assert_equal ["mine\n"], Dir.glob(File.join(@folder, ".git/claude_rb-*/found/b.md")).map { |file| File.binread(file) }
  end

  def test_a_strategy_in_the_settings_of_the_branch_does_not_drop_the_changes_of_others
    git("config", "branch.main.mergeOptions", "-s ours")
    push_other("a.md", "theirs\n")
    write("n.md", "mine\n")
    sync
    assert_equal %w[theirs mine], [on_remote("a.md"), on_remote("n.md")]
  end

  def test_a_long_list_of_files_is_cut
    write(".git/info/exclude", "*.cfg\n")
    12.times { |n| write("sub/#{n}.cfg", "x\n") }
    push_other("sub", "theirs\n")
    assert_match(/, sub\/\d+\.cfg and 2 more\. /, assert_raises(ClaudeRuby::Repository::Error) { sync }.message)
  end

  def test_a_conflict_with_a_deleted_file_and_a_recorded_resolution_is_named
    git("config", "rerere.enabled", "true")
    git("config", "rerere.autoupdate", "true")
    git("rm", "-q", "a.md", folder: @other)
    push_other("b.md", "x\n")
    write("a.md", "mine\n")
    assert_includes assert_raises(ClaudeRuby::Repository::Error) { sync }.message, "in a.md;"
    refute File.exist?(File.join(@folder, ".git/MERGE_HEAD"))
  end
end
