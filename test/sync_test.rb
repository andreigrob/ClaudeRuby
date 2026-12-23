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

  def test_without_a_change_makes_no_commit_and_asks_no_check
    gh = FakeGh.new("PRIVATE")
    before = head
    assert_empty sync(checks: [:private], gh:)
    assert_equal [before, 0], [head, gh.calls]
  end

  def test_leaves_ignored_files_out
    write(".gitignore", "/*\n!/a.md\n!/.gitignore\n")
    write("private.txt", "x\n")
    assert_equal [".gitignore"], sync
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
    assert_refused("is public, not private", checks: [:private], gh: FakeGh.new("PUBLIC"))
    assert_equal before, head(@remote)
    assert_equal ["a.md"], sync(gh: FakeGh.new("PUBLIC"))
  end

  def with_password_in_the_address
    git("remote", "set-url", "backup", "https://user:#{SECRET}@127.0.0.1:1/o/r.git")
    write("a.md", "two\n")
  end

  def test_a_refusal_does_not_print_the_password_of_the_address
    with_password_in_the_address
    message = assert_refused("https://127.0.0.1:1/o/r.git is public", checks: [:private], gh: FakeGh.new("PUBLIC"))
    refute_includes message, SECRET
  end

  def test_a_failed_check_does_not_print_the_password_of_the_address
    with_password_in_the_address
    gh = ClaudeRuby::Gh.new([RbConfig.ruby, "-e", "abort ARGV.join(' ')", "--"])
    error = assert_raises(ClaudeRuby::Gh::Error) { sync(checks: [:private], gh:) }
    assert_includes error.message, "127.0.0.1"
    refute_includes error.message, SECRET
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
    sync(message: settings["message"], checks: settings["checks"], gh: FakeGh.new("PRIVATE"))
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
