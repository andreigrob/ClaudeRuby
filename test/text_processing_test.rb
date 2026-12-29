require "minitest/autorun"
require "open3"
require "rbconfig"
require "stringio"
require "tmpdir"
require "claude_rb"

# Text operations that replace shell redirection: standard input, line ranges, line inserts, captured
# output, text comparison and the create and write commands.
class TextProcessingTest < Minitest::Test
  Text = ClaudeRuby::Text
  EXE = File.expand_path("../exe/claude_rb", __dir__)
  LIBRARY = File.expand_path("../lib", __dir__)

  def setup
    @dir = Dir.mktmpdir
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def file_with(text)
    path = File.join(@dir, "a.txt")
    File.binwrite(path, text)
    path
  end

  def claude_rb(*args, input:)
    Open3.capture3(RbConfig.ruby, "-I", LIBRARY, EXE, *args, stdin_data: input, chdir: @dir, binmode: true)
  end

  def test_stdin_turns_crlf_into_lf
    assert_equal "one\ntwo\n", Text.stdin(StringIO.new("one\r\ntwo\r\n".b))
  end

  def test_stdin_refuses_invalid_utf8
    assert_raises(ClaudeRuby::EditError) { Text.stdin(StringIO.new("\xFF".b)) }
  end

  def test_lines_reads_a_range_counted_from_one
    assert_equal "two\nthree\n", Text.lines(file_with("one\ntwo\nthree\nfour\n"), 2..3)
  end

  def test_lines_reads_an_endless_range_to_the_end
    assert_equal "three\nfour\n", Text.lines(file_with("one\ntwo\nthree\nfour\n"), 3..)
  end

  def test_lines_outside_the_file_raise
    error = assert_raises(ArgumentError) { Text.lines(file_with("one\n"), 1..2) }
    assert_match(/lines 1\.\.2 are outside 1\.\.1/, error.message)
  end

  def test_insert_before_line_takes_the_line_indentation
    path = file_with("def a\n  b\nend\n")
    Text.edit(path) { |file| file.insert_before_line("b", "x\ny\n") }
    assert_equal "def a\n  x\n  y\n  b\nend\n", File.binread(path)
  end

  def test_insert_after_line_takes_the_line_indentation
    path = file_with("def a\n  b\nend\n")
    Text.edit(path) { |file| file.insert_after_line("b", "x\n") }
    assert_equal "def a\n  b\n  x\nend\n", File.binread(path)
  end

  def test_insert_before_line_checks_the_count
    path = file_with("  b\n  b\n")
    assert_raises(ClaudeRuby::EditError) { Text.edit(path) { |file| file.insert_before_line("b", "x") } }
    assert_equal "  b\n  b\n", File.binread(path)
  end

  def test_capture_returns_lf_output
    output = ClaudeRuby::Command.capture(RbConfig.ruby, "-e", "$stdout.binmode; print %Q(a\\r\\nb\\r\\n)")
    assert_equal "a\nb\n", output
  end

  def test_capture_raises_with_the_status_and_error_output
    error = assert_raises(ClaudeRuby::Command::Error) do
      ClaudeRuby::Command.capture(RbConfig.ruby, "-e", "warn %q(broken); exit 3")
    end
    assert_match(/exited with status 3: broken/, error.message)
  end

  ECHO = "$stdin.binmode; $stdout.binmode; IO.copy_stream($stdin, $stdout)".freeze

  # Two megabytes go in while they come out: a program that waits for its output to be read does not stop the input.
  def test_each_part_yields_the_parts_and_sends_the_input_as_it_is
    parts = (1..2000).map { |number| "#{number}\r\n\0#{'x' * 1000}" }
    seen = []
    ClaudeRuby::Command.each_part(RbConfig.ruby, "-e", ECHO, separator: "|", input: "#{parts.join('|')}|unended") { |part| seen << part }
    assert_equal parts, seen
  end

  # The program ends without reading its input, which is larger than a pipe holds: the exit status is the error, not
  # the write to the closed pipe.
  def test_each_part_raises_after_the_parts_that_came_before
    seen = []
    error = assert_raises(ClaudeRuby::Command::Failure) do
      ClaudeRuby::Command.each_part(RbConfig.ruby, "-e", "print %q(a|b|c); warn %q(broken); exit 3", separator: "|", input: "x" * 4_000_000) { |part| seen << part }
    end
    assert_equal [%w[a b], 3, "broken"], [seen, error.status, error.reason]
  end

  def test_diff_of_equal_texts_is_empty
    assert_empty ClaudeRuby::Diff.lines("a\nb\n", "a\nb\n")
  end

  def test_diff_lists_removed_and_added_lines_in_order
    changes = ClaudeRuby::Diff.lines("a\nb\nc\n", "a\nx\nc\nd\n").map(&:to_s)
    assert_equal ["-2: b", "+2: x", "+4: d"], changes
  end

  def test_diff_reports_a_final_newline_difference
    assert_equal ["~1: the final newline differs"], ClaudeRuby::Diff.lines("a\n", "a").map(&:to_s)
  end

  def test_command_create_writes_standard_input_in_lf
    _out, error, status = claude_rb("create", "new.md", input: "one\r\ntwo\n")
    assert status.success?, error
    assert_equal "one\ntwo\n", File.binread(File.join(@dir, "new.md"))
  end

  def test_command_create_refuses_an_existing_file
    File.binwrite(File.join(@dir, "old.md"), "keep\n")
    _out, _error, status = claude_rb("create", "old.md", input: "new\n")
    refute status.success?
    assert_equal "keep\n", File.binread(File.join(@dir, "old.md"))
  end

  def test_command_write_replaces_a_file
    File.binwrite(File.join(@dir, "old.md"), "keep\n")
    _out, error, status = claude_rb("write", "old.md", input: "new\n")
    assert status.success?, error
    assert_equal "new\n", File.binread(File.join(@dir, "old.md"))
  end

  def test_unknown_command_prints_every_subcommand
    _out, error, status = claude_rb("nonsense", input: "")
    assert_equal 2, status.exitstatus
    ClaudeRuby::Cli::COMMANDS.each_key { |name| assert_includes error, "claude_rb #{name} " }
  end
end
