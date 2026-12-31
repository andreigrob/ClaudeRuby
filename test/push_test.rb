require "minitest/autorun"
require "stringio"
require "yaml"
require_relative "push_sandbox"

class PushTest < Minitest::Test
  include PushSandbox
  GUIDE = ClaudeRuby::Text.read(File.expand_path("../CLAUDE_README.md", __dir__))[/^## Push\n.*?(?=^## )/m].to_s

  def test_pushes_to_the_branch_of_the_same_name_and_not_to_the_base_it_tracks
    main = remote_id("refs/heads/main")
    assert_equal git("rev-parse", "HEAD"), push.run
    assert_equal [git("rev-parse", "HEAD"), main], [remote_id("refs/heads/topic"), remote_id("refs/heads/main")]
    assert_equal "backup/topic", git("rev-parse", "--abbrev-ref", "@{upstream}")
  end

  def test_works_without_settings_and_without_a_known_base
    git("branch", "-q", "--unset-upstream")
    ClaudeRuby::Push.new(@folder).run
    assert_equal git("rev-parse", "HEAD"), remote_id("refs/heads/topic")
  end

  def test_the_default_base_is_the_default_branch_of_the_remote
    git("remote", "set-head", "backup", "main")
    assert_equal push.change, ClaudeRuby::Push.new(@folder).change
  end

  def test_a_review_without_a_known_base_is_refused_with_a_way_to_fix_it
    assert_refused("name it under `push: base:`", error: ClaudeRuby::Repository::Error) { reviewed(base: nil).run }
    assert_refused("other/main is not known", error: ClaudeRuby::Repository::Error) { push(base: "other/main").run }
  end

  def test_of_several_remotes_the_configured_one_counts_then_origin
    git("init", "-q", "--bare", "second.git", folder: @dir)
    git("remote", "add", "second", "../second.git")
    assert_refused("several remotes", error: ClaudeRuby::Repository::Error) { push.run }
    git("config", "remote.pushDefault", "second")
    push.run
    assert_empty remote_id("refs/heads/topic")
    git("config", "--unset", "remote.pushDefault")
    git("config", "--remove-section", "branch.topic")
    git("remote", "rename", "backup", "origin")
    push(base: "origin/main").run
    assert_equal git("rev-parse", "HEAD"), remote_id("refs/heads/topic")
  end

  def test_never_overwrites_a_remote_branch_that_has_moved
    push.run
    git("commit", "-q", "--amend", "-m", "Rewritten")
    assert_refused("rejected", error: ClaudeRuby::Command::Failure) { push.run }
  end

  def test_a_remote_that_changes_the_pushed_commit_is_reported
    hook = File.join(@remote, "hooks", "post-receive")
    File.binwrite(hook, "#!/bin/sh\ngit update-ref refs/heads/topic refs/heads/main\n")
    File.chmod(0o755, hook)
    error = assert_raises(ClaudeRuby::Repository::Error) { push.run }
    assert_includes error.message, "does not have #{git('rev-parse', 'HEAD')} at refs/heads/topic"
  end

  # Git explains a missing repository in several lines, with an empty one between them.
  def test_a_remote_that_does_not_answer_after_the_push_is_named_in_one_line
    hook = File.join(@remote, "hooks", "post-receive")
    File.binwrite(hook, "#!/bin/sh\nrm HEAD\n")
    File.chmod(0o755, hook)
    message = assert_raises(ClaudeRuby::Repository::Error) { push.run }.message
    assert_match(/\A#{Regexp.escape("#{@folder}: what backup has after the push cannot be read (git: ")}\S.*\S \S.*\)\.\z/, message)
    refute_includes message, "  "
  end

  def test_a_tag_with_the_name_of_the_branch_does_not_change_the_target
    git("tag", "topic")
    push.run
    assert_equal git("rev-parse", "HEAD"), remote_id("refs/heads/topic")
    assert_empty remote_id("refs/heads/heads/topic")
  end

  def test_sends_no_tag_with_the_branch
    git("tag", "-a", "v9", "-m", "Version 9")
    git("config", "push.followTags", "true")
    push.run
    assert_empty remote_id("refs/tags/v9")
  end

  def test_confirms_the_commit_at_the_address_of_the_push
    git("init", "-q", "--bare", "second.git", folder: @dir)
    git("remote", "set-url", "--push", "backup", "../second.git")
    push.run
    assert_equal git("rev-parse", "HEAD"), git("rev-parse", "refs/heads/topic", folder: File.join(@dir, "second.git"))
  end

  def test_keeps_the_upstream_next_to_a_configured_push_remote
    git("init", "-q", "--bare", "fork.git", folder: @dir)
    git("remote", "add", "fork", "../fork.git")
    git("config", "remote.pushDefault", "fork")
    push.run
    assert_equal "backup/main", git("rev-parse", "--abbrev-ref", "@{upstream}")
    git("branch", "-q", "--unset-upstream")
    push.run
    assert_equal "fork/topic", git("rev-parse", "--abbrev-ref", "@{upstream}"), "a branch without an upstream gets one"
  end

  def test_a_secret_in_a_commit_is_refused_by_default
    commit_file("b.md", "#{SECRET}\n")
    message = assert_refused("b.md:1 of commit", "github token") { push.run }
    refute_includes message, SECRET
  end

  def test_a_replaced_commit_is_checked_as_it_is_sent
    commit_file("b.md", "#{SECRET}\n")
    secret = git("rev-parse", "HEAD")
    git("replace", secret, git("commit-tree", "HEAD~1^{tree}", "-p", "HEAD~1", "-m", "Harmless"))
    git("reset", "-q", "--hard")
    assert_refused("b.md:1 of commit") { push.run }
  end

  def test_commits_of_a_branch_that_the_remote_no_longer_has_are_checked
    commit_file("b.md", "#{SECRET}\n")
    git("push", "-q", "backup", "topic:old")
    git("update-ref", "-d", "refs/heads/old", folder: @remote)
    assert_refused("b.md:1 of commit") { push.run }
  end

  def test_commits_that_the_address_of_the_push_does_not_have_are_checked
    commit_file("b.md", "#{SECRET}\n")
    git("push", "-q", "backup", "topic:old")
    git("init", "-q", "--bare", "second.git", folder: @dir)
    git("remote", "set-url", "--push", "backup", "../second.git")
    assert_refused("b.md:1 of commit") { push.run }
    git("tag", "-a", "v1", "-m", "Version 1")
    assert_refused("push the branch first", error: ClaudeRuby::Repository::Error) { push.tag("v1") }
  end

  def test_of_several_addresses_each_one_must_have_a_commit_that_is_not_checked
    commit_file("b.md", "#{SECRET}\n")
    git("push", "-q", "backup", "topic:old")
    git("init", "-q", "--bare", "second.git", folder: @dir)
    git("remote", "set-url", "--push", "backup", "../second.git")
    git("remote", "set-url", "--push", "--add", "backup", "../remote.git")
    assert_refused("b.md:1 of commit") { push.run }
  end

  def test_needs_no_author_and_accepts_an_upstream_that_is_set_twice
    git("config", "--add", "branch.topic.merge", "refs/heads/other")
    git("config", "--unset", "user.email")
    git("config", "--unset", "user.name")
    git("config", "user.useConfigOnly", "true")
    assert_equal git("rev-parse", "HEAD"), push.run
    assert_equal "refs/heads/topic", git("config", "--get-all", "branch.topic.merge")
  end

  def test_what_an_address_without_a_name_has_from_others_is_not_checked
    commit_file("b.md", "#{SECRET}\n")
    git("push", "-q", @remote, "topic:main") # by address, so backup/main does not move
    move_other_clone
    git("config", "remote.pushDefault", "../remote.git")
    commit_file("c.md", "x\n")
    push.run
    assert_equal git("rev-parse", "HEAD"), remote_id("refs/heads/topic")
  end

  def test_what_a_separate_push_address_has_from_others_is_not_checked
    git("init", "-q", "--bare", "empty.git", folder: @dir)
    commit_file("b.md", "#{SECRET}\n")
    git("push", "-q", @remote, "topic:main")
    move_other_clone
    git("remote", "set-url", "backup", "../empty.git")
    git("remote", "set-url", "--push", "backup", "../remote.git")
    commit_file("c.md", "x\n")
    push.run
    assert_equal git("rev-parse", "HEAD"), remote_id("refs/heads/topic")
  end

  def test_the_fetch_settings_of_the_remote_do_not_stop_a_push
    git("push", "-q", "backup", "topic:fix") # the clone keeps backup/fix, where the remote now has a folder
    git("update-ref", "-d", "refs/heads/fix", folder: @remote)
    git("push", "-q", @remote, "topic:fix/x")
    push.run
    git("config", "remote.backup.fetch", "+refs/heads/old:refs/remotes/backup/old") # a clone of a branch that is gone
    commit_file("b.md", "x\n")
    assert_equal git("rev-parse", "HEAD"), push.run
  end

  # Git can remove local tags in a fetch, and a push must not.
  def test_a_push_changes_no_other_reference_of_the_clone
    commit_file("b.md", "#{SECRET}\n")
    git("push", "-q", @remote, "topic:main")
    move_other_clone
    git("tag", "-a", "local", "-m", "Not pushed")
    git("tag", "-a", "v1", "-m", "Another one", folder: File.join(@dir, "other"))
    git("push", "-q", "origin", "v1", folder: File.join(@dir, "other"))
    git("tag", "-a", "v1", "-m", "Not pushed")
    git("remote", "set-url", "--push", "backup", "#{@remote}/.") # another text, so Git is asked by address
    %w[fetch.prune fetch.pruneTags].each { |name| git("config", name, "true") }
    before = git("for-each-ref", "refs/tags")
    push.run
    assert_equal before, git("for-each-ref", "refs/tags")
    refute File.exist?(File.join(@folder, ".git/FETCH_HEAD")), "the last fetch of the user must stay known"
  end

  # Git gets each object that a partial clone lacks by a download of its own.
  def test_a_partial_clone_does_not_download_the_branches_of_others
    push.run
    git("config", "uploadpack.allowFilter", "true", folder: @remote)
    git("clone", "-q", "--filter=blob:none", "--branch", "topic", "file://#{'/' unless @remote.start_with?('/')}#{@remote}", "partial", folder: @dir)
    partial = File.join(@dir, "partial")
    identify(partial)
    git("tag", "-a", "v1", "-m", "Version 1", folder: partial)
    move_other_clone
    commit_file("b.md", "x\n", folder: partial)
    ClaudeRuby::Push.new(partial).tag("v1")
    ClaudeRuby::Push.new(partial).run
    assert_equal git("rev-parse", "HEAD", folder: partial), remote_id("refs/heads/topic")
    main = remote_id("refs/heads/main")
    assert_includes git("--no-lazy-fetch", "cat-file", "--batch-check", input: "#{main}\n", folder: partial), "missing"
  end

  def test_what_the_remote_has_through_a_tag_is_not_checked_but_a_tag_needs_a_branch
    commit_file("b.md", "#{SECRET}\n")
    git("tag", "-a", "v1", "-m", "Version 1")
    git("tag", "-a", "v2", "-m", "Version 2")
    git("push", "-q", @remote, "v1")
    assert_refused("push the branch first", error: ClaudeRuby::Repository::Error) { push.tag("v2") }
    commit_file("c.md", "x\n")
    assert_equal git("rev-parse", "HEAD"), push.run
  end

  def test_keeps_an_upstream_on_another_remote
    git("init", "-q", "--bare", "fork.git", folder: @dir)
    git("remote", "add", "origin", "../fork.git")
    git("config", "remote.pushDefault", "")
    push.run
    assert_equal "backup/main", git("rev-parse", "--abbrev-ref", "@{upstream}")
  end

  def test_gets_the_commits_of_others_only_when_a_check_finds_something
    move_other_clone
    push.run
    missing = git("cat-file", "--batch-check=%(objectname)", input: "#{remote_id('refs/heads/main')}\n")
    assert_includes missing, "missing"
  end

  def test_a_submodule_that_does_not_answer_does_not_stop_a_push
    inner = add_submodule
    commit_file("others.md", "#{SECRET}\n") # a finding that only the commits of others explain
    git("push", "-q", @remote, "topic:main")
    move_submodule_elsewhere(inner)
    FileUtils.remove_entry(inner)
    git("config", "fetch.recurseSubmodules", "true")
    commit_file("b.md", "x\n")
    assert_equal git("rev-parse", "HEAD"), push.run
  end

  # Others could not check out a submodule whose commit is on no remote.
  def test_a_submodule_commit_that_is_not_pushed_is_refused_where_the_settings_ask_for_it
    add_submodule
    commit_file("s.md", "two\n", folder: File.join(@folder, "sub"))
    git("commit", "-q", "-a", "-m", "Move the submodule")
    { "push.recurseSubmodules" => %w[check on-demand], "submodule.recurse" => %w[true] }.each do |name, values|
      values.each do |value|
        git("config", name, value)
        assert_refused("sub", error: ClaudeRuby::Command::Failure) { push.run }
        assert_raises(ClaudeRuby::Command::Failure, "a sync must be refused too") { ClaudeRuby::Sync.new(@folder).run }
        git("config", "--unset", name)
      end
    end
    assert_equal git("rev-parse", "HEAD"), push.run
  end

  def test_the_lines_of_a_submodule_are_not_sent
    add_submodule
    git("config", "diff.submodule", "diff")
    commit_file("s.md", "#{SECRET}\n", folder: File.join(@folder, "sub"))
    git("commit", "-q", "-a", "-m", "Move the submodule")
    assert_equal git("rev-parse", "HEAD"), push.run
    commit_file("s.md", "#{SECRET}\nmore #{SECRET}\n", folder: File.join(@folder, "sub"))
    assert_equal ["sub"], ClaudeRuby::Sync.new(@folder).run, "a sync reads the staged submodule"
  end

  # A password that starts with digits and a "/" looks like a port, and Git takes the rest for the path (L-120), as for
  # an "@" in the path after a port: neither can be told from the other, so both are hidden. What follows a hidden "/" is
  # not the host of Git, so the message marks it.
  def test_a_password_with_a_slash_or_after_a_port_is_not_shown
    { "https://user:pass/word@127.0.0.1:1/x.git" => "https://***@127.0.0.1:1/x.git", "https://127.0.0.1:1/#{PASSWORD}@x.git" => "https://***@x.git" }.each do |address, shown|
      git("config", "remote.pushDefault", address)
      message = assert_refused(shown, error: ClaudeRuby::Repository::Error) { push.run }
      refute_includes message, "word", address
    end
  end

  def test_an_address_that_does_not_answer_is_named_without_its_password
    git("remote", "set-url", "--push", "backup", "https://user:#{PASSWORD}@127.0.0.1:1/x.git")
    message = assert_refused("the branches of backup cannot be read", error: ClaudeRuby::Repository::Error) { push.run }
    refute_includes message, "pass-word"
  end

  def test_pushes_to_an_address_without_a_name
    git("init", "-q", "--bare", "fork.git", folder: @dir)
    git("config", "branch.topic.pushRemote", "../fork.git")
    push.run
    git("tag", "-a", "v1", "-m", "Version 1")
    push.tag("v1")
    assert_equal git("rev-parse", "HEAD"), git("rev-parse", "refs/heads/topic", folder: File.join(@dir, "fork.git"))
    assert_equal ["../fork.git"], ClaudeRuby::Branch.new(@folder, base: "backup/main").remote_urls
  end

  def test_a_refused_push_does_not_show_the_password_of_an_address_without_a_name
    git("init", "-q", "--bare", "fork.git", folder: @dir)
    git("config", "url.../fork.git.insteadOf", "https://user:#{PASSWORD}@example.com/x.git")
    git("config", "branch.topic.pushRemote", "https://user:#{PASSWORD}@example.com/x.git")
    commit_file("b.md", "Later.\n")
    git("push", "-q", "../fork.git", "topic")
    git("reset", "-q", "--hard", "HEAD~1")
    hook = File.join(@folder, ".git/hooks/pre-push")
    ClaudeRuby::Text.write(hook, "#!/bin/sh\necho 'to https://user:#{PASSWORD}@example.com/x.git' >&2\n")
    File.chmod(0o755, hook)
    error = assert_raises(ClaudeRuby::Command::Failure) { push.run }
    assert_includes error.message, "https://example.com/x.git"
    refute_includes error.message, "pass-word"
    refute_includes error.reason, "pass-word"
    assert_nil error.cause, "the first error holds the password"
  end

  def test_a_remote_branch_whose_name_is_not_utf8_does_not_stop_the_push
    commit_bytes("refs", "#{git('rev-parse', 'HEAD~1')} refs/heads/caf\xE9\n".b)
    FileUtils.cp(File.join(@folder, "refs"), File.join(@remote, "packed-refs"))
    assert_equal git("rev-parse", "HEAD"), push.run
  end

  def test_an_error_about_the_text_of_git_does_not_show_a_password
    git("config", "branch.topic.pushRemote", "https://user:#{PASSWORD}@example.com/x.git")
    commit_bytes("alias", "[url \"https://caf\xE9/\"]\n\tinsteadOf = https://user:#{PASSWORD}@example.com/\n".b)
    git("config", "include.path", File.join(@folder, "alias"))
    error = assert_raises(ClaudeRuby::Command::Error) { push.run }
    assert_includes error.message, "is not valid UTF-8"
    refute_includes error.full_message, "pass-word"
  end

  def test_an_alias_is_expanded_once_as_git_does
    git("init", "-q", "--bare", "fork.git", folder: @dir)
    git("config", "url.../.insteadOf", "short:")
    git("config", "url.missing/.insteadOf", "../")
    git("config", "branch.topic.pushRemote", "short:fork.git")
    push.run
    assert_equal git("rev-parse", "HEAD"), git("rev-parse", "refs/heads/topic", folder: File.join(@dir, "fork.git"))
  end

  def test_the_checks_see_the_address_behind_an_alias
    git("config", "url.https://example.com/.insteadOf", "short:")
    git("config", "branch.topic.pushRemote", "short:a/b")
    assert_equal ["https://example.com/a/b"], ClaudeRuby::Branch.new(@folder, base: "backup/main").remote_urls
  end

  def test_commits_of_the_base_are_not_checked_again
    git("remote", "add", "fork", "../fork.git")
    git("init", "-q", "--bare", "fork.git", folder: @dir)
    move_base("secret.md", "#{SECRET}\n")
    git("merge", "-q", "backup/main")
    git("config", "remote.pushDefault", "fork")
    assert_equal git("rev-parse", "HEAD"), push.run
  end

  def test_a_base_that_is_not_known_does_not_show_the_password_of_an_address
    git("config", "branch.topic.pushRemote", "https://user:#{PASSWORD}@127.0.0.1:1/x.git")
    { nil => "name it under `push: base:`.", "main" => "main is not a branch of a remote." }.each do |base, text|
      message = assert_refused(text, error: ClaudeRuby::Repository::Error) { ClaudeRuby::Push.new(@folder, base:).change }
      refute_includes message, "pass-word"
    end
  end

  def test_a_local_base_is_refused_because_it_can_hold_unchecked_commits
    git("branch", "work")
    assert_refused("work is not a branch of a remote", error: ClaudeRuby::Repository::Error) { push(base: "work").run }
  end

  def test_the_first_commit_is_checked_whatever_the_settings_are
    git("switch", "-q", "--orphan", "new")
    commit_file("b.md", "#{SECRET}\n")
    git("config", "log.showRoot", "false")
    assert_refused("b.md:1 of commit") { push.run }
  end

  def test_pushes_a_tag_whose_commit_is_on_the_remote
    git("tag", "-a", "v1", "-m", "Version 1")
    assert_refused("push the branch first", error: ClaudeRuby::Repository::Error) { push.tag("v1") }
    push.run
    assert_equal git("rev-parse", "v1"), push.tag("v1")
    assert_equal git("rev-parse", "v1"), remote_id("refs/tags/v1")
  end

  def test_refuses_a_tag_when_the_branch_of_its_commit_is_deleted_on_the_remote
    push.run
    git("tag", "-a", "v1", "-m", "Version 1")
    git("update-ref", "-d", "refs/heads/topic", folder: @remote)
    assert_refused("push the branch first", error: ClaudeRuby::Repository::Error) { push.tag("v1") }
  end

  def test_refuses_a_tag_of_a_merge_commit_that_the_remote_does_not_have
    push.run
    git("switch", "-q", "-c", "release", "backup/main")
    git("merge", "-q", "--no-ff", "-m", "Merge topic", "topic")
    git("tag", "-a", "v1", "-m", "Version 1")
    assert_refused("push the branch first", error: ClaudeRuby::Repository::Error) { push.tag("v1") }
  end

  def test_pushes_a_tag_to_addresses_whose_branches_have_moved_apart
    push.run
    git("tag", "-a", "v1", "-m", "Version 1")
    git("clone", "-q", "--bare", @remote, "second.git", folder: @dir)
    commit_file("b.md", "Later.\n")
    git("push", "-q", "../second.git", "topic")
    %w[../remote.git ../second.git].each { |address| git("config", "--add", "remote.backup.pushurl", address) }
    assert_equal git("rev-parse", "v1"), push.tag("v1")
    assert_equal git("rev-parse", "v1"), git("rev-parse", "refs/tags/v1", folder: File.join(@dir, "second.git"))
  end

  def test_sends_the_tag_that_was_checked_when_another_program_moves_it
    push.run
    git("tag", "-a", "v1", "-m", "Version 1")
    checked = git("rev-parse", "v1")
    git("config", "remote.backup.uploadpack", "git -C '#{@folder}' tag -f -a v1 -m Other >&2; git-upload-pack")
    push.tag("v1")
    refute_equal checked, git("rev-parse", "v1"), "the tag must move during the check"
    assert_equal checked, remote_id("refs/tags/v1")
  end

  def test_refuses_a_missing_tag_and_one_without_a_message
    git("tag", "light")
    assert_refused("there is no tag v2", error: ClaudeRuby::Repository::Error) { push.tag("v2") }
    assert_refused("not an annotated tag", error: ClaudeRuby::Repository::Error) { push.tag("light") }
    git("tag", "-a", "blob", "-m", "A file", "HEAD:a.md")
    assert_refused("does not name a commit", error: ClaudeRuby::Repository::Error) { push.tag("blob") }
  end

  def test_a_secret_in_the_message_of_a_tag_is_refused_also_inside_another_tag
    push.run
    git("tag", "-a", "inner", "-m", "Key\n\n#{SECRET}")
    git("tag", "-a", "outer", "-m", "Harmless", "inner")
    assert_refused("line 8 of the tag inner") { push.tag("inner") }
    assert_refused("of a tag inside the tag outer") { push.tag("outer") }
  end

  def test_a_tag_needs_no_review_and_no_checked_out_branch
    push.run
    git("tag", "-a", "v1", "-m", "Version 1")
    git("switch", "-q", "--detach")
    assert_equal git("rev-parse", "v1"), reviewed.tag("v1")
  end

  def test_a_refused_tag_of_a_shallow_clone_names_the_missing_history
    move_other_clone
    git("clone", "-q", "--depth", "1", "--branch", "main", "file://#{'/' unless @remote.start_with?('/')}#{@remote}", "shallow", folder: @dir)
    shallow = File.join(@dir, "shallow")
    identify(shallow)
    old = git("rev-parse", "main~1", folder: @remote)
    git("fetch", "-q", "--depth", "1", "origin", old, folder: shallow)
    git("tag", "-a", "v1", "-m", "Version 1", old, folder: shallow)
    assert_refused("git fetch --unshallow", error: ClaudeRuby::Repository::Error) { ClaudeRuby::Push.new(shallow).tag("v1") }
    git("fetch", "-q", "--unshallow", folder: shallow)
    assert_equal git("rev-parse", "v1", folder: shallow), ClaudeRuby::Push.new(shallow).tag("v1")
  end

  def test_the_drive_of_a_file_address_is_not_a_user_name
    git("config", "remote.pushDefault", "file://C:/folder@x/r.git")
    assert_equal ["file://C:/folder@x/r.git"], ClaudeRuby::Branch.new(@folder, base: "backup/main").remote_urls
  end

  # Git ends the host of a web address at its first "/". A user name with a "/" (L-297), a password after a port (L-120),
  # a password with an "@" and a later "/", and an "@" of the path look alike, so the text before the last "@" is hidden,
  # in any case of the scheme, and the private check refuses "***@" instead of asking about a host that Git does not use.
  def test_the_addresses_of_a_push_hide_the_text_before_the_last_at_of_a_web_address
    { "https://us/er:#{PASSWORD}@127.0.0.1/o/r" => "https://***@127.0.0.1/o/r", "https://user:12/#{PASSWORD}@127.0.0.1/o/r" => "https://***@127.0.0.1/o/r",
      "https://127.0.0.1/o/r@v1" => "https://***@v1", "https://user:#{PASSWORD}@127.0.0.1/o/r@v1" => "https://***@v1",
      "https://user:#{PASSWORD}@wo/rd@127.0.0.1/o/r" => "https://***@127.0.0.1/o/r", "HTTPS://us/er:#{PASSWORD}@127.0.0.1/o/r" => "HTTPS://***@127.0.0.1/o/r",
      "Https://user:12/#{PASSWORD}@127.0.0.1/o/r" => "Https://***@127.0.0.1/o/r", "HTTPS://user:#{PASSWORD}@127.0.0.1/o/r" => "HTTPS://***@127.0.0.1/o/r" }.each do |address, shown|
      git("config", "remote.pushDefault", address)
      assert_equal [shown], ClaudeRuby::Branch.new(@folder, base: "backup/main").remote_urls, address
    end
  end

  def test_pushes_a_tag_during_a_merge
    push.run
    git("tag", "-a", "v1", "-m", "Version 1")
    git("switch", "-q", "-c", "side", "backup/main")
    commit_file("b.md", "x\n")
    git("merge", "-q", "--no-commit", "--no-ff", "topic")
    assert_equal git("rev-parse", "v1"), push.tag("v1")
  end

  def test_a_change_with_a_conflict_has_no_id
    write("a.md", "stashed\n")
    git("stash", "-q")
    commit_file("a.md", "committed\n")
    assert_raises(ClaudeRuby::Command::Failure) { git("stash", "pop", "-q") }
    assert_refused("a conflict is not resolved", error: ClaudeRuby::Repository::Error) { push.change }
  end

  def test_pushes_a_tag_from_a_clone_that_does_not_have_the_branch
    push.run
    git("tag", "-a", "v1", "-m", "Version 1")
    git("clone", "-q", "--single-branch", "--branch", "main", "remote.git", "single", folder: @dir)
    single = File.join(@dir, "single")
    git("fetch", "-q", "../folder", "tag", "v1", folder: single)
    git("switch", "-q", "-c", "later")
    commit_file("later.md", "Later.\n")
    git("push", "-q", "backup", "later:topic")
    assert_equal git("rev-parse", "v1"), ClaudeRuby::Push.new(single).tag("v1")
  end

  def test_the_checks_follow_an_alias_for_a_push
    commit_file("b.md", "#{SECRET}\n")
    git("push", "-q", "backup", "topic:old")
    git("init", "-q", "--bare", "second.git", folder: @dir)
    git("config", "url.../remote.insteadOf", "short:remote")
    git("config", "url.../second.pushInsteadOf", "short:remote")
    git("config", "branch.topic.pushRemote", "short:remote.git")
    assert_refused("b.md:1 of commit") { push.run }
    push(checks: []).run
    assert_equal git("rev-parse", "HEAD"), git("rev-parse", "refs/heads/topic", folder: File.join(@dir, "second.git"))
    assert_equal ["../second.git"], ClaudeRuby::Branch.new(@folder, base: "backup/main").remote_urls
  end

  def test_an_alias_of_a_separate_push_address_is_expanded_once
    git("init", "-q", "--bare", "fork.git", folder: @dir)
    git("config", "url.../.insteadOf", "short:")
    git("config", "url.missing/.insteadOf", "../fork")
    git("config", "remote.backup.pushurl", "short:fork.git")
    push.run
    assert_equal git("rev-parse", "HEAD"), git("rev-parse", "refs/heads/topic", folder: File.join(@dir, "fork.git"))
  end

  def test_the_private_check_asks_for_the_push_remote
    git("config", "remote.backup.pushurl", "https://127.0.0.1/o/r.git")
    assert_refused("is public, not private") { push(checks: [:private], gh: FakeGh.new("public")).run }
  end

  def test_the_commands_print_the_change_and_push_with_the_settings_of_the_guide
    settings = YAML.safe_load(GUIDE[/^```yaml\n(.*?)^```/m, 1])
    settings["push"]["base"] = "backup/main"
    ClaudeRuby::Text.write(File.join(@dir, ".claude_rb.yml"), YAML.dump(settings))
    change = run_command("change").strip
    err = StringIO.new
    assert_equal 1, ClaudeRuby::Cli.run(["push", @folder], err:)
    assert_match(/\Aclaude_rb push: Nothing was pushed: [^\n]*\n\z/, err.string)
    reviews = ClaudeRuby::Reviews.new(File.join(@folder, settings["push"]["review_folder"]))
    [*settings["push"]["reviewers"], "answers"].each { |name| ClaudeRuby::Text.write(File.join(@folder, settings["push"]["review_folder"], change, "#{name}.md"), "x\n") }
    assert_empty reviews.missing(change, settings["push"]["reviewers"])
    assert_equal "#{git('rev-parse', 'HEAD')}\n", run_command("push")
  end

  def test_the_examples_of_the_guide_run
    git("remote", "set-head", "backup", "main")
    git("tag", "-a", "v1.2.0", "-m", "Version 1.2.0")
    commands, script = %w[sh ruby].map { |language| GUIDE[/^```#{language}\n(.*?)^```/m, 1].gsub("path/to/repository", @folder) }
    change = push.change
    assert_equal [change, git("rev-parse", "HEAD")], commands.lines.map { |line| run_command(line.split[1]).strip }
    file = File.join(@dir, "example.rb")
    ClaudeRuby::Text.write(file, script)
    ClaudeRuby::Command.capture(RbConfig.ruby, "-I", File.expand_path("../lib", __dir__), file)
    assert_equal git("rev-parse", "v1.2.0"), remote_id("refs/tags/v1.2.0")
  end

  # The output of one command, in a process of its own.
  def run_command(name)
    library = File.expand_path("../lib", __dir__)
    ClaudeRuby::Command.capture(RbConfig.ruby, "-I", library, File.expand_path("../exe/claude_rb", __dir__), name, @folder)
  end
end
