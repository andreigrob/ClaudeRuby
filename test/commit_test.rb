require "minitest/autorun"
require "open3"
require "rbconfig"
require "tmpdir"
require "claude_rb"
require_relative "git_sandbox"

class CommitTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  GOOD = "fix(text): keep CR out of new files\n\nThe buffer now turns CRLF into LF.\n"

  def rules(message, rules = ClaudeRuby::Commit::RULES)
    ClaudeRuby::Commit.new(message).findings(rules).map(&:rule)
  end

  def test_accepts_a_conventional_message
    assert_empty rules(GOOD)
  end

  def test_finds_a_subject_without_a_type
    assert_equal [:conventional], rules("Keep CR out of new files\n")
  end

  def test_limits_the_subject_length
    assert_equal [:length], rules("fix: #{'x' * 70}\n")
  end

  def test_needs_a_blank_line_after_the_subject
    assert_equal [:blank_line], rules("fix: x\nbody\n")
  end

  def test_finds_first_person_and_attribution_in_the_body
    assert_equal %i[first_person attribution], rules("fix: x\n\nI fixed it.\n\nCo-Authored-By: A <a@b.c>\n")
  end

  def test_skips_git_comment_lines
    assert_empty rules("#{GOOD}# Please enter the commit message. We will check it.\n")
  end

  def test_reads_the_rules_of_a_repository
    Dir.mktmpdir do |dir|
      config = File.join(dir, ".claude_rb.yml")
      assert_equal ClaudeRuby::Commit::DEFAULT_RULES, ClaudeRuby::Commit.rules_from(config)
      ClaudeRuby::Text.write(config, "commit:\n  rules: [conventional, attribution]\n")
      assert_equal %i[conventional attribution], ClaudeRuby::Commit.rules_from(config)
      ClaudeRuby::Text.write(config, "commit:\n  rules: [spelling]\n")
      assert_raises(ArgumentError) { ClaudeRuby::Commit.rules_from(config) }
    end
  end

  def test_an_empty_or_broken_configuration_is_handled
    Dir.mktmpdir do |dir|
      config = File.join(dir, ".claude_rb.yml")
      ClaudeRuby::Text.write(config, "")
      assert_equal ClaudeRuby::Commit::DEFAULT_RULES, ClaudeRuby::Commit.rules_from(config)
      ["commit: [", "commit: text\n"].each do |text|
        ClaudeRuby::Text.write(config, text)
        error = assert_raises(ArgumentError) { ClaudeRuby::Commit.rules_from(config) }
        assert_includes error.message, config
      end
    end
  end

  def test_types_and_the_subject_limit_are_settings
    Dir.mktmpdir do |dir|
      path = File.join(dir, "message")
      ClaudeRuby::Text.write(path, "archive: #{'x' * 80}\n")
      read = -> { ClaudeRuby::Commit.read(path, folder: dir).findings.map(&:rule) }
      assert_equal %i[conventional length], read.call
      ClaudeRuby::Text.write(File.join(dir, ".claude_rb.yml"), "commit:\n  types: [archive]\n  subject_limit: 100\n")
      assert_empty read.call
      ClaudeRuby::Text.write(path, "fix: x\n")
      assert_empty read.call, "the standard types stay allowed"
      ClaudeRuby::Text.write(path, "archived: x\n")
      assert_equal [:conventional], read.call
    end
  end

  def test_hook_names_a_missing_file_on_one_line
    _out, error, status = Open3.capture3(RbConfig.ruby, "-I", File.join(ROOT, "lib"), File.join(ROOT, "exe", "claude_rb"), "commit-msg", "no-such-file")
    assert_equal 1, status.exitstatus
    assert_equal ["claude_rb commit-msg: No such file or directory: no-such-file"], error.lines(chomp: true)
  end

  def test_accepts_the_subjects_that_git_writes
    ["Merge branch 'a'", "Merge branches 'a' and 'b'", "Merge remote-tracking branch 'o/a'", "Merge tag 'v1'", "Merge commit 'abc'",
     "Merge pull request #1 from a/b", 'Revert "feat: x"', 'Reapply "feat: x"', "fixup! feat: x", "squash! feat: x", "amend! feat: x"].each do |subject|
      assert_empty rules("#{subject} #{'x' * 72}\n"), subject
    end
    assert_equal [:conventional], rules("Merge the two parsers\n")
  end

  def test_skips_the_diff_of_a_verbose_commit
    assert_empty rules("#{GOOD}# #{'-' * 24} >8 #{'-' * 24}\n# Do not modify the line above.\ndiff --git a/a b/a\n+We fixed my file.\n")
  end

  def test_hook_exits_1_and_names_each_finding
    Dir.mktmpdir do |dir|
      message = File.join(dir, "COMMIT_EDITMSG")
      ClaudeRuby::Text.write(message, "Fixed it\n")
      _out, error, status = Open3.capture3(RbConfig.ruby, "-I", File.join(ROOT, "lib"), File.join(ROOT, "exe", "claude_rb"), "commit-msg", message, chdir: dir)
      assert_equal 1, status.exitstatus
      assert_includes error, "line 1: conventional (Fixed it)"
      ClaudeRuby::Text.write(message, GOOD)
      _out, _error, status = Open3.capture3(RbConfig.ruby, "-I", File.join(ROOT, "lib"), File.join(ROOT, "exe", "claude_rb"), "commit-msg", message, chdir: dir)
      assert status.success?
    end
  end
end

# The hook in a real repository: git merge and git commit -v write messages of their own.
class CommitHookTest < Minitest::Test
  include GitSandbox

  def test_the_hook_accepts_a_merge_and_a_verbose_commit
    exe = File.expand_path("../exe/claude_rb", __dir__)
    hook = File.join(@folder, ".git/hooks/commit-msg")
    write(".git/hooks/commit-msg", "#!/bin/sh\nexec \"#{RbConfig.ruby}\" -I \"#{File.expand_path('../lib', __dir__)}\" \"#{exe}\" commit-msg \"$1\"\n")
    File.chmod(0o755, hook)
    git("switch", "-q", "-c", "topic")
    write("b.md", "We fixed my file.\n")
    git("add", "-A")
    git("-c", "core.editor=true", "commit", "-q", "-v", "--edit", "-m", "docs: add b")
    git("switch", "-q", "main")
    git("merge", "-q", "--no-ff", "--no-edit", "topic")
    assert_equal ["Merge branch 'topic'", "docs: add b"], git("log", "-2", "--format=%s", "--topo-order").split("\n")
    error = assert_raises(ClaudeRuby::Command::Failure) { git("commit", "-q", "--allow-empty", "-m", "Fixed it") }
    assert_includes error.reason, "conventional"
  end
end
