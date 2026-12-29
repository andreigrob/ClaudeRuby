require "json"
require "minitest/autorun"
require "stringio"
require "yaml"
require_relative "git_sandbox"

class SyncTest < Minitest::Test
  include GitSandbox
  GUIDE = ClaudeRuby::Text.read(File.expand_path("../CLAUDE_README.md", __dir__))[/^## Sync\n.*?(?=^## )/m]

  def sync(**settings) = ClaudeRuby::Sync.new(@folder, **settings).run

  def assert_refused(text, **settings)
    error = assert_raises(ClaudeRuby::Sync::Error, "the check must refuse: #{text}") { sync(**settings) }
    assert_includes error.message, text
    error.message
  end

  def test_without_settings_pushes_the_change_and_names_the_file
    write("a.md", "two\n")
    assert_equal ["a.md"], sync
    assert_equal "Update a.md\n\na.md", remote_message
    assert_equal head, head(@remote)
  end

  def test_several_files_are_counted
    write("a.md", "two\n")
    write("b.md", "x\n")
    sync
    assert_equal "Update 2 files\n\na.md\nb.md", remote_message
  end

  def test_a_long_path_does_not_go_into_the_subject
    write("#{'x' * 80}.md", "x\n")
    sync
    assert_equal "Update 1 file", remote_message.lines.first.strip
  end

  def test_reads_the_message_and_the_checks_of_the_repository
    write(".claude_rb.yml", "sync:\n  message: \"docs: save {files}\"\n  checks: []\n")
    write("a.md", "#{SECRET}\n")
    sync
    assert_equal "docs: save 2 files", remote_message.lines.first.strip
  end

  def test_an_argument_wins_over_the_repository
    write(".claude_rb.yml", "sync:\n  message: Repository\n")
    sync(message: "Argument")
    assert_equal "Argument", remote_message.lines.first.strip
  end

  def test_an_unknown_check_is_named_with_the_known_ones
    error = assert_raises(ArgumentError) { sync(checks: [:spelling]) }
    assert_equal "Unknown sync check spelling; use one of secrets, private.", error.message
  end

  def test_the_first_commit_is_checked_whatever_the_settings_are
    git("config", "log.showRoot", "false")
    git("switch", "-q", "--orphan", "fresh")
    commit_file("b.md", "#{SECRET}\n")
    git("branch", "-q", "--set-upstream-to=backup/main")
    assert_refused("b.md:1 of commit")
  end

  def test_a_secret_in_a_message_that_waits_is_refused
    git("commit", "-q", "--allow-empty", "-m", "Key", "-m", SECRET)
    assert_refused("line 3 of the message of commit #{head[0, 10]}")
  end

  # Git copies a signed tag into the header of the commit that merges it.
  def test_a_secret_in_the_header_of_a_commit_is_refused
    tag = "object #{head}\n type commit\n tag v1\n tagger A <a@example.com> 1700000000 +0000\n \n #{SECRET}\n"
    person = "A <a@example.com> 1700000000 +0000"
    commit = "tree #{git('rev-parse', 'HEAD^{tree}')}\nparent #{head}\nauthor #{person}\ncommitter #{person}\nmergetag #{tag}\nMerge v1\n"
    git("reset", "-q", "--hard", git("hash-object", "-t", "commit", "-w", "--stdin", input: commit))
    assert_refused("the header of commit #{head[0, 10]}")
  end

  def test_a_secret_in_the_name_of_a_new_file_is_refused_and_not_shown
    write("#{SECRET}.md", "x\n")
    refute_includes assert_refused("the name of a new file"), SECRET
  end

  def test_a_renamed_file_is_read_only_where_it_changes
    commit_file("a.md", "one\n#{SECRET}\n#{"line\n" * 20}")
    git("push", "-q")
    git("mv", "a.md", "b.md")
    assert_equal ["a.md", "b.md"], sync.sort
    git("mv", "b.md", "c.md")
    write("c.md", "one\n#{SECRET}\n#{"line\n" * 20}#{SECRET}\n")
    refute_includes assert_refused("c.md:23"), "c.md:2 "
  end

  def test_a_secret_in_the_new_name_of_a_file_is_refused
    git("mv", "a.md", "#{SECRET}.md")
    refute_includes assert_refused("the name of a new file"), SECRET
  end

  def test_a_secret_in_a_file_that_git_treats_as_binary_is_refused
    write(".gitattributes", "*.env -diff\n")
    write("a.env", "#{SECRET}\n")
    assert_refused("a.env:1")
  end

  def test_a_secret_in_two_bytes_per_character_is_refused
    %w[UTF-16LE UTF-16BE].each do |encoding|
      File.binwrite(File.join(@folder, "wide.txt"), "Key\nAKIA#{'A1' * 8}".encode(encoding)) # each letter counts
      assert_refused("wide.txt:2")
    end
  end

  def test_a_tab_does_not_end_a_text_with_two_bytes_per_character
    File.binwrite(File.join(@folder, "wide.txt"), "password\t= \"abc12345xyz\"\n".encode("UTF-16LE"))
    assert_refused("wide.txt:1")
  end

  def test_a_secret_after_a_zero_byte_is_refused
    File.binwrite(File.join(@folder, "data.bin"), "GH_TOKEN\0#{SECRET}\0next")
    assert_refused("data.bin:1")
  end

  def test_two_texts_with_zero_bytes_between_them_are_not_one
    File.binwrite(File.join(@folder, "data.bin"), "#{'Password'}:\0\0\0Version10.0\0")
    assert_equal ["data.bin"], sync
  end

  def test_a_place_does_not_show_a_secret_in_the_name_of_a_file
    write("#{SECRET}.md", "#{SECRET}\n")
    refute_includes assert_refused("a file with such a name"), SECRET
  end

  def test_a_secret_that_only_a_merge_adds_is_refused_and_a_merged_one_is_not_repeated
    git("switch", "-q", "-c", "side")
    commit_file("side.md", "#{SECRET}\n")
    git("push", "-q", "backup", "side")
    git("switch", "-q", "main")
    commit_file("b.md", "x\n")
    git("merge", "-q", "--no-commit", "--no-ff", "side")
    write("merge.md", "#{SECRET}\n")
    git("add", "-A")
    git("commit", "-q", "-m", "Merge side")
    message = assert_refused("merge.md:1 of commit #{head[0, 10]}")
    refute_includes message, "side.md:1 of commit #{head[0, 10]}"
  end

  def test_a_secret_that_only_a_merge_adds_is_found_also_with_context_lines
    ENV["GIT_DIFF_OPTS"] = "-u3" # Git then shows other context lines for each parent
    commit_file("a.md", "one\ntwo\nthree\nfour\nfive\n")
    git("switch", "-q", "-c", "side")
    commit_file("a.md", "zero\none\ntwo\nthree\nfour\nfive\n")
    git("switch", "-q", "main")
    commit_file("b.md", "x\n")
    git("merge", "-q", "--no-commit", "--no-ff", "side")
    write("a.md", "zero\none\ntwo\nthree\nfour\n#{SECRET}\n")
    git("commit", "-q", "-a", "-m", "Merge side")
    assert_refused("a.md:6 of commit #{head[0, 10]}")
  ensure
    ENV.delete("GIT_DIFF_OPTS")
  end

  def test_the_settings_of_the_user_do_not_limit_the_search_for_renamed_files
    names = %w[a b c].to_h { |name| ["#{name}.md", "#{name}\n#{SECRET}\n#{"line of #{name}\n" * 20}"] }
    names.each { |name, text| write(name, text) }
    git("add", "-A")
    git("commit", "-q", "-m", "By hand")
    git("push", "-q")
    git("config", "diff.renameLimit", "1")
    names.each do |name, text|
      git("mv", name, "new-#{name}")
      write("new-#{name}", "#{text}more\n")
    end
    assert_equal 6, sync.size
  end

  def test_a_name_that_only_a_merge_gives_is_read_also_when_one_side_has_the_file
    git("switch", "-q", "-c", "side")
    git("rm", "-q", "a.md")
    commit_file("side.md", "side\n")
    git("switch", "-q", "main")
    commit_file("b.md", "x\n")
    git("merge", "-q", "--no-commit", "--no-ff", "side")
    write("#{SECRET}.md", git("show", "main:a.md") + "\n")
    git("add", "-A")
    git("commit", "-q", "-m", "Merge side")
    assert_refused("the name of a new file of commit #{head[0, 10]}")
  end

  def test_sends_no_submodule_that_no_check_has_read
    %w[only no].each do |value| # with "only", Git would send the submodules in place of the branch
      git("config", "push.recurseSubmodules", value)
      write("a.md", "#{value}\n")
      sync
      assert_equal head, head(@remote), value
    end
  end

  def test_a_replaced_commit_is_checked_as_it_is_sent
    clean = git("commit-tree", "HEAD^{tree}", "-p", "HEAD", "-m", "Clean")
    commit_file("b.md", "#{SECRET}\n")
    git("replace", "HEAD", clean)
    git("reset", "-q", "--hard")
    assert_refused("b.md:1 of commit")
  end

  # Also a user name with a "/", which makes Git take the password for a part of the path (L-297), so the message marks
  # what follows as not the host of Git, and a scheme in capitals.
  def test_a_refused_push_does_not_show_a_password_that_a_hook_prints
    hook = File.join(@folder, ".git/hooks/pre-push")
    write("a.md", "two\n")
    { "https://user" => "https://", "https://us/er" => "https://***@", "HTTPS://us/er" => "HTTPS://***@",
      "https://us?er" => "https://***@", "https://user:a#b" => "https://***@", "https://us@er" => "https://***@" }.each do |start, shown|
      ClaudeRuby::Text.write(hook, "#!/bin/sh\necho 'to #{start}:#{PASSWORD}@example.com/x.git' >&2\nexit 1\n")
      File.chmod(0o755, hook)
      error = assert_raises(ClaudeRuby::Command::Failure) { sync }
      assert_includes error.message, "to #{shown}example.com/x.git", start
      refute_includes error.message, PASSWORD, start
      assert_nil error.cause, "the first error holds the password"
    end
  end

  def test_sends_no_tag_that_no_check_has_read
    write("a.md", "two\n")
    git("commit", "-q", "-a", "-m", "By hand")
    git("tag", "-a", "v9", "-m", SECRET)
    git("config", "push.followTags", "true")
    sync
    assert_equal head, head(@remote)
    assert_empty git("tag", "--list", folder: @remote)
  end

  def test_a_tag_with_the_name_of_the_branch_does_not_stop_the_push
    git("tag", git("branch", "--show-current"))
    write("a.md", "two\n")
    sync
    assert_equal git("rev-parse", "HEAD"), git("rev-parse", "HEAD", folder: @remote)
  end

  def test_without_a_change_makes_no_commit_and_asks_no_check
    gh = FakeGh.new("private")
    before = head
    assert_empty sync(checks: [:private], gh:)
    assert_equal [before, 0], [head, gh.calls]
  end

  def test_leaves_ignored_files_out
    write(".gitignore", "/*\n!/a.md\n!/.gitignore\n")
    write("private.txt", "x\n")
    assert_equal [".gitignore"], sync
  end

  def test_a_new_file_outside_a_sparse_checkout_is_pushed_and_a_file_that_is_not_checked_out_stays
    commit_file("in/f.md", "old\n")
    commit_file("out/g.md", "old\n")
    git("sparse-checkout", "set", "in")
    write("in/f.md", "changed\n")
    write("out/new.md", "new\n")
    assert_equal %w[in/f.md out/new.md], sync
    assert_equal %w[changed old new], %w[in/f.md out/g.md out/new.md].map { |name| git("show", "main:#{name}", folder: @remote) }
  end

  # Git clears its mark of a file that is not checked out when it sees the file in the folder, so the file then looks deleted.
  def test_a_file_that_was_deleted_outside_a_sparse_checkout_stays_on_the_remote
    %w[in/f.md in/g.md out/g.md].each { |name| commit_file(name, "old\n") }
    git("sparse-checkout", "set", "in")
    write("out/g.md", "old\n")
    assert_empty sync
    %w[in/f.md out/g.md].each { |name| File.delete(File.join(@folder, name)) }
    assert_equal ["in/f.md"], sync
    assert_equal %w[in/g.md out/g.md], git("ls-tree", "-r", "--name-only", "main", "in", "out", folder: @remote).split
    git("rm", "-q", "--sparse", "out/g.md")
    assert_equal ["out/g.md"], sync, "a deletion that was staged by hand is sent"
  end

  def test_a_conflict_that_was_resolved_by_deleting_the_file_is_pushed
    write("a.md", "stashed\n")
    git("stash", "-q")
    commit_file("a.md", "committed\n")
    assert_raises(ClaudeRuby::Command::Failure) { git("stash", "pop", "-q") }
    File.delete(File.join(@folder, "a.md"))
    assert_equal ["a.md"], sync
  end

  def test_a_secret_is_refused_by_default_and_named_by_place_only
    before = head
    write("a.md", "one\ntwo\n#{SECRET}\n")
    message = assert_refused("a.md:3 is shaped like a secret (github token)")
    refute_includes message, SECRET
    assert_equal [before, before], [head, head(@remote)]
    assert_empty git("diff", "--cached", "--name-only"), "the change must not stay staged"
  end

  def test_a_secret_in_a_commit_made_by_hand_is_refused
    commit_file("a.md", "#{SECRET}\n")
    commit_file("a.md", "removed\n")
    assert_refused("a.md:1 of commit #{git('rev-parse', 'HEAD~1')[0, 10]}")
  end

  def test_text_that_is_already_pushed_is_not_checked_again
    commit_file("a.md", "one\n#{SECRET}\n")
    git("push", "-q")
    write("a.md", "one\n#{SECRET}\nthree\n")
    assert_equal ["a.md"], sync
  end

  def test_a_public_repository_is_refused_only_with_the_private_check
    before = head(@remote)
    write("a.md", "two\n")
    git("config", "remote.backup.pushurl", "https://127.0.0.1/o/r.git")
    assert_refused("is public, not private", checks: [:private], gh: FakeGh.new("public"))
    assert_equal before, head(@remote)
    git("config", "--unset", "remote.backup.pushurl")
    assert_equal ["a.md"], sync(gh: FakeGh.new("public"))
  end

  def questions_about(address, visibility: "private")
    gh = FakeGh.new(visibility)
    repository = Struct.new(:remote_urls).new([address])
    [ClaudeRuby::Sync::PrivateCheck.new(gh).findings(repository), gh.questions]
  end

  def test_the_private_check_asks_the_host_of_the_address_about_the_repository
    { "https://github.com/o/r.git" => %w[github.com o/r], "https://github.com/o/r" => %w[github.com o/r], "https://github.com/o/r/" => %w[github.com o/r],
      "git@github.com:o/r.name.git" => %w[github.com o/r.name], "ssh://github.com:22/o/r.git" => %w[github.com o/r],
      "ssh://ssh.github.com:443/o/r.git" => %w[github.com o/r], "https://WWW.GitHub.com/o/r" => %w[GitHub.com o/r],
      "git@ssh.github.com:o/r" => %w[github.com o/r], "git@github.com:/o/r.git" => %w[github.com o/r], "git+ssh://github.com/o/r" => %w[github.com o/r],
      "https://git.example.com:443/o/.github" => %w[git.example.com o/.github] }.each do |address, (host, name)|
      assert_equal [[], [["api", "--hostname", host, "repos/#{name}"]]], questions_about(address), address
    end
  end

  def test_the_private_check_refuses_an_address_that_is_not_of_github_without_a_question
    ["../remote.git", "C:/work/o/r.git", "C:/o/r", "/work/r.git", "file:///o/r.git", "https://example.com/group/o/r.git", "https://github.com/o/r?x=1", "https://git.example.com:8443/o/r", "http://github.com/o/r", "https://***@github.com/o/r"].each do |address|
      assert_equal [["#{address} is not the address of a GitHub repository"], []], questions_about(address), address
    end
  end

  def test_an_internal_repository_is_not_private
    assert_equal ["https://github.com/o/r is internal, not private"], questions_about("https://github.com/o/r", visibility: "internal").first
  end

  def test_an_answer_without_a_visibility_is_refused
    [{ "private" => true }, []].each do |answer|
      gh = FakeGh.new("private").tap { |fake| fake.define_singleton_method(:json) { |*| answer } }
      findings = ClaudeRuby::Sync::PrivateCheck.new(gh).findings(Struct.new(:remote_urls).new(["https://github.com/o/r"]))
      assert_equal ["https://github.com/o/r is of unknown visibility, not private"], findings
    end
  end

  def test_the_private_check_does_not_take_the_end_of_an_address_for_its_host
    write("a.md", "two\n")
    ["https://127.0.0.1?@github.com/o/r", "https://127.0.0.1\#@github.com/o/r", "https://127.0.0.1\\@github.com/o/r", "ssh://127.0.0.1:x/y@github.com/o/r",
     "[127.0.0.1]@github.com:o/r", "[127.0.0.1]x@github.com:o/r", "ssh://%5b127.0.0.1%5d@github.com/o/r", "ssh://127.0.0.1%2f@github.com/o/r",
     "ssh://git@127.0.0.1%2F@github.com/o/r", "https://x@127.0.0.1@github.com/o/r", "https://x@127.0.0.1:p@github.com/o/r"].each do |address|
      git("config", "remote.backup.pushurl", address)
      gh = FakeGh.new("private")
      assert_refused("is not the address of a GitHub repository", checks: [:private], gh:)
      assert_equal 0, gh.calls, address
    end
  end

  def test_the_private_check_leaves_out_a_plain_user_name_and_password
    write("a.md", "two\n")
    ["https://us%2fer:#{"p%40w"}@127.0.0.1/o/r", "ssh://git@127.0.0.1/o/r", "git@127.0.0.1:o/r"].each do |address|
      git("config", "remote.backup.pushurl", address)
      gh = FakeGh.new("public")
      assert_refused("is public, not private", checks: [:private], gh:)
      assert_equal [["api", "--hostname", "127.0.0.1", "repos/o/r"]], gh.questions, address
    end
  end

  def test_the_private_check_judges_every_push_address
    write("a.md", "two\n")
    %w[one two].each { |name| git("config", "--add", "remote.backup.pushurl", "https://user%40example.com:#{"pass"}@127.0.0.1/o/#{name}") }
    gh = FakeGh.new("public")
    assert_refused("https://127.0.0.1/o/one is public, not private; https://127.0.0.1/o/two is public", checks: [:private], gh:)
  end

  def with_password_in_the_address(host = "127.0.0.1:1")
    git("remote", "set-url", "backup", "https://user:#{SECRET}@#{host}/o/r.git")
    write("a.md", "two\n")
  end

  def test_a_refusal_does_not_print_the_password_of_the_address
    with_password_in_the_address("127.0.0.1")
    message = assert_refused("https://127.0.0.1/o/r.git is public", checks: [:private], gh: FakeGh.new("public"))
    refute_includes message, SECRET
  end

  def test_a_failed_check_does_not_print_the_password_of_the_address
    with_password_in_the_address("127.0.0.1")
    gh = ClaudeRuby::Gh.new([RbConfig.ruby, "-e", "abort ARGV.join(' ')", "--"])
    error = assert_raises(ClaudeRuby::Gh::Error) { sync(checks: [:private], gh:) }
    assert_includes error.message, "127.0.0.1"
    refute_includes error.message, SECRET
  end

  def test_an_answer_that_is_not_json_is_an_error_of_gh
    error = assert_raises(ClaudeRuby::Gh::Error) { ClaudeRuby::Gh.new([RbConfig.ruby, "-e", "puts '<html>'", "--"]).json("api", "repos/o/r") }
    assert_equal "gh api repos/o/r did not answer in JSON.", error.message
  end

  def test_a_failed_push_does_not_print_the_password_of_the_address
    with_password_in_the_address
    error = assert_raises(ClaudeRuby::Command::Failure) { sync(checks: []) }
    assert_includes error.message, "127.0.0.1"
    refute_includes error.message, SECRET
  end

  def test_the_next_run_sends_a_commit_that_could_not_be_pushed
    moved = "#{@remote}.moved"
    File.rename(@remote, moved)
    write("a.md", "two\n")
    assert_raises(ClaudeRuby::Command::Failure) { sync }
    File.rename(moved, @remote)
    assert_empty sync
    assert_equal head, head(@remote), "the waiting commit must be sent"
  end

  def test_never_overwrites_a_remote_that_has_moved
    other = File.join(@dir, "other")
    FileUtils.cp_r(@folder, other)
    commit_file("other.md", "x\n", folder: other)
    git("push", "-q", folder: other)
    write("a.md", "two\n")
    assert_raises(ClaudeRuby::Command::Failure, "the push must fail") { sync }
    assert_equal head(other), head(@remote), "the remote commit must stay"
  end

  def test_the_command_reports_a_refusal_on_one_line
    write("a.md", "#{SECRET}\n")
    err = StringIO.new
    assert_equal 1, ClaudeRuby::Cli.run(["sync", @folder], err:)
    assert_match(/\Aclaude_rb sync: Nothing was committed or pushed: a\.md:1 [^\n]*\n\z/, err.string)
  end

  def test_the_ruby_example_of_the_guide_runs
    File.rename(@folder, File.join(@dir, "notes"))
    code = GUIDE[/^```ruby\n(.*?)^```/m, 1]
    Dir.chdir(@dir) { assert_empty eval(code) } # rubocop:disable Security/Eval -- the guide's own code
  end

  def test_the_settings_of_the_guide_are_accepted
    settings = YAML.safe_load(GUIDE[/^```yaml\n(.*?)^```/m, 1]).fetch("sync")
    write("a.md", "two\n")
    sync(message: settings["message"], checks: settings["checks"] - ["private"]) # the remote is a folder, not on GitHub
    assert_equal "docs: update a.md", remote_message.lines.first.strip
    assert_equal ClaudeRuby::Sync::CHECKS.keys.map(&:to_s), settings["checks"], "the guide shows every check"
  end

  def test_every_command_of_the_guide_names_the_subcommand
    hook = JSON.parse(GUIDE[/^```json\n(.*?)^```/m, 1]).dig("hooks", "Stop", 0, "hooks", 0, "command")
    commands = [hook, GUIDE[/^claude_rb .*$/]]
    commands.each do |command|
      program, subcommand, = command.split
      assert_equal "claude_rb", program
      assert_equal 0, ClaudeRuby::Cli.run([subcommand, @folder])
    end
  end
end
