require "minitest/autorun"
require "open3"
require "rbconfig"
require "tmpdir"
require "claude_rb"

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
