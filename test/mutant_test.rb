require "minitest/autorun"
require "tmpdir"
require "claude_rb"

class MutantTest < Minitest::Test
  Mutant = ClaudeRuby::Mutant

  def setup
    @dir = Dir.mktmpdir
    @a = File.join(@dir, "a.txt")
    @b = File.join(@dir, "b.txt")
    File.binwrite(@a, "if line < 0 {\n")
    File.binwrite(@b, "if end < line {\n")
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def changes
    [Mutant::Change.new(path: @a, from: "line < 0", to: "false"),
     Mutant::Change.new(path: @b, from: "end < line", to: "false")]
  end

  def test_files_are_mutated_during_the_block
    seen = Mutant.run(changes) { [File.binread(@a), File.binread(@b)] }
    assert_equal ["if false {\n", "if false {\n"], seen
  end

  def test_files_are_restored_after_the_block
    Mutant.run(changes) { nil }
    assert_equal "if line < 0 {\n", File.binread(@a), "the mutant must be undone"
  end

  def test_files_are_restored_after_the_block_raises
    assert_raises(RuntimeError) { Mutant.run(changes) { raise "build failed" } }
    assert_equal "if end < line {\n", File.binread(@b), "the mutant must be undone after an exception"
  end

  def test_an_edit_made_during_the_block_is_kept_and_reported
    error = assert_raises(ClaudeRuby::EditError) do
      Mutant.run(changes) { ClaudeRuby::Text.edit(@a) { |file| file.insert_after("{\n", "  another edit\n") } }
    end
    assert_match(/a\.txt.*the mutant can still be in it/, error.message)
    refute_match(/b\.txt/, error.message)
    assert_equal "if false {\n  another edit\n", File.binread(@a), "the other edit must be kept"
    assert_equal "if end < line {\n", File.binread(@b), "the other file must be restored"
  end

  def test_a_block_that_restores_or_removes_a_file_leaves_the_original
    Mutant.run(changes) do
      File.binwrite(@a, "if line < 0 {\n")
      File.delete(@b)
    end
    assert_equal ["if line < 0 {\n", "if end < line {\n"], [File.binread(@a), File.binread(@b)]
  end

  def test_a_file_that_the_run_left_open_is_restored
    open_file = Mutant.run(changes) { File.open(@a, "rb") }
    assert_equal "if line < 0 {\n", File.binread(@a)
  ensure
    open_file&.close
  end

  def test_a_held_file_is_named_with_the_reason
    ClaudeRuby::Text.write(File.join(@dir, ".claude_rb.yml"), "text:\n  lock_timeout: 1\n")
    holder = nil
    error = assert_raises(ClaudeRuby::EditError) do
      Mutant.run(changes) do
        ready = Queue.new
        holder = Thread.new { ClaudeRuby::Text.edit(@a) { ready << 1; sleep 2 } }
        ready.pop
      end
    end
    holder.join
    assert_match(/a\.txt.*another edit holds it/, error.message)
    assert_equal "if end < line {\n", File.binread(@b)
  end

  def test_a_missing_anchor_changes_no_file
    broken = changes + [Mutant::Change.new(path: @a, from: "absent", to: "x")]
    assert_raises(ClaudeRuby::EditError) { Mutant.run(broken) { flunk "the block must not run" } }
    assert_equal "if end < line {\n", File.binread(@b), "a failed change must leave every file as it was"
  end
end
