require "minitest/autorun"
require "tmpdir"
require "claude_rb"
require_relative "stand_in"

class TextTest < Minitest::Test
  include StandIn

  Text = ClaudeRuby::Text
  EditError = ClaudeRuby::EditError

  def setup
    @dir = Dir.mktmpdir
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def file_with(text, name = "a.txt")
    path = File.join(@dir, name)
    File.binwrite(path, text)
    path
  end

  def bytes(path)
    File.binread(path).force_encoding(Encoding::UTF_8)
  end

  def test_unique_replace_writes_lf
    path = file_with("one\ntwo\n")
    Text.edit(path) { |file| file.replace("two", "2\r\n3") }
    assert_equal "one\n2\n3\n", bytes(path)
  end

  def test_missing_anchor_raises_and_keeps_file
    path = file_with("one\n")
    error = assert_raises(EditError) { Text.edit(path) { |file| file.replace("two", "2") } }
    assert_match(/expected 1 match\(es\) of "two", found 0/, error.message)
    assert_equal "one\n", bytes(path)
  end

def test_nil_anchor_names_the_file_and_writes_nothing
  path = file_with("one\n")
  error = assert_raises(ArgumentError) { Text.edit(path) { |file| file.insert_after(file.text[/missing/], "two\n") } }
  assert_match(/#{Regexp.escape(path)}: the anchor is nil, not a String or Regexp/, error.message)
  assert_equal "one\n", bytes(path)
end

  def test_repeated_anchor_raises
    path = file_with("x\nx\n")
    assert_raises(EditError) { Text.edit(path) { |file| file.replace("x", "y") } }
    assert_equal "x\nx\n", bytes(path)
  end

  def test_count_allows_several_matches
    path = file_with("x\nx\n")
    Text.edit(path) { |file| file.replace("x", "y", count: 2) }
    assert_equal "y\ny\n", bytes(path)
  end

  def test_regexp_block_gets_match_data
    path = file_with("Version 4\n")
    Text.edit(path) { |file| file.replace(/Version (\d+)/) { |match| "Version #{match[1].to_i + 1}" } }
    assert_equal "Version 5\n", bytes(path)
  end

  def test_replacement_text_is_literal
    path = file_with("a(b)\n")
    Text.edit(path) { |file| file.replace(/a\((b)\)/, %q(\1 \\ \&)) }
    assert_equal %q(\1 \\ \&) + "\n", bytes(path)
  end

  def test_insert_after_insert_before_and_delete
    path = file_with("head\nbody\ntail\n")
    Text.edit(path) do |file|
      file.insert_after("head\n", "after\n")
      file.insert_before("tail", "before\n")
      file.delete("body\n")
    end
    assert_equal "head\nafter\nbefore\ntail\n", bytes(path)
  end

  def test_failed_later_edit_writes_nothing
    path = file_with("one\ntwo\n")
    assert_raises(EditError) do
      Text.edit(path) do |file|
        file.replace("one", "1")
        file.replace("three", "3")
      end
    end
    assert_equal "one\ntwo\n", bytes(path)
  end

  def leftovers = Dir.children(@dir).grep(/claude_rb-/)

  def test_edit_all_changes_every_file
    a = file_with("one\n", "a.txt")
    b = file_with("two\n", "b.txt")
    Text.edit_all(a, b) do |files|
      files[a].replace("one", "1")
      files[b].replace("two", "2")
    end
    assert_equal ["1\n", "2\n"], [bytes(a), bytes(b)]
    assert_empty leftovers
  end

  def test_edit_all_changes_no_file_when_a_later_anchor_fails
    a = file_with("one\n", "a.txt")
    b = file_with("two\n", "b.txt")
    assert_raises(EditError) do
      Text.edit_all(a, b) do |files|
        files[a].replace("one", "1")
        files[b].replace("three", "3")
      end
    end
    assert_equal ["one\n", "two\n"], [bytes(a), bytes(b)]
    assert_empty leftovers
  end

  def test_edit_all_changes_no_file_when_the_check_refuses_the_copies
    a = file_with("one\n", "a.txt")
    b = file_with("two\n", "b.txt")
    seen = nil
    check = lambda do |copies|
      seen = copies.transform_values { |copy| bytes(copy) }
      false
    end
    error = assert_raises(EditError) do
      Text.edit_all(a, b, check:) do |files|
        files[a].replace("one", "1")
        files[b].replace("two", "2")
      end
    end
    assert_match(/check refused/, error.message)
    assert_equal({ a => "1\n", b => "2\n" }, seen)
    assert_equal ["one\n", "two\n"], [bytes(a), bytes(b)]
    assert_empty leftovers
  end

  def test_edit_with_a_check_that_raises_keeps_the_file
    path = file_with("one\n")
    error = assert_raises(EditError) do
      Text.edit(path, check: ->(_) { raise "syntax error" }) { |file| file.replace("one", "1") }
    end
    assert_match(/raised RuntimeError: syntax error/, error.message)
    assert_equal "one\n", bytes(path)
    assert_empty leftovers
  end

  def test_failed_rename_restores_every_original
    a = file_with("one\n", "a.txt")
    b = file_with("two\n", "b.txt")
    calls = 0
    renamer = lambda do |from, to|
      calls += 1
      raise Errno::EACCES, to if calls == 2 # the move of the second copy into place

      File.rename(from, to)
    end
    texts = { a => "1\n", b => "2\n" }
    assert_raises(Errno::EACCES) { ClaudeRuby::Transaction.new(texts, renamer:).commit }
    assert [a, b].all? { |path| File.exist?(path) }, "a failed rename must restore every original"
    assert_equal ["one\n", "two\n"], [bytes(a), bytes(b)]
    assert_empty leftovers
  end

  def two_files = [file_with("one\n", "a.txt"), file_with("two\n", "b.txt")]

  # A renamer that raises the error at each numbered call.
  def failing_renamer(errors)
    calls = 0
    lambda do |from, to|
      calls += 1
      raise errors[calls] if errors.key?(calls)

      File.rename(from, to)
    end
  end

  def test_an_interrupt_between_two_moves_restores_the_first_file
    a, b = two_files
    assert_raises(Interrupt) { ClaudeRuby::Transaction.new({ a => "1\n", b => "2\n" }, renamer: failing_renamer(2 => Interrupt)).commit }
    assert_equal ["one\n", "two\n"], [bytes(a), bytes(b)]
    assert_empty leftovers
  end

  # Ctrl-C can arrive after the system moved a file and before Ruby goes on.
  def test_an_interrupt_just_after_a_move_leaves_a_whole_group
    a, b = two_files
    { 1 => ["one\n", "two\n"], 2 => ["1\n", "2\n"] }.each do |call, expected|
      calls = 0
      renamer = ->(from, to) { File.rename(from, to) && (calls += 1) == call && raise(Interrupt) }
      assert_raises(Interrupt) { ClaudeRuby::Transaction.new({ a => "1\n", b => "2\n" }, renamer:).commit }
      assert_equal expected, [bytes(a), bytes(b)], "after move #{call}"
      assert_empty leftovers
    end
  end

  def test_an_original_that_cannot_be_restored_is_kept_and_named
    a, b = two_files
    renamer = failing_renamer(2 => Errno::EACCES, 3 => Errno::EACCES)
    error = assert_raises(EditError) { ClaudeRuby::Transaction.new({ a => "1\n", b => "2\n" }, renamer:).commit }
    assert_equal 1, leftovers.size, "only the original of the first file"
    assert_includes error.message, leftovers.first
    assert_equal "one\n", bytes(File.join(@dir, leftovers.first))
  end

  # Such as a log that `tail -f` shows: the file cannot be replaced in one step on Windows, but it can be renamed.
  def test_a_file_that_a_program_holds_open_is_replaced
    path = file_with("one\n")
    File.open(path, File::RDONLY | File::BINARY | File::SHARE_DELETE) do
      Text.edit(path) { |file| file.replace("one", "1") }
      assert_equal "1\n", bytes(path)
    end
    assert_empty leftovers
  end

  # Runs the block with File.rename replaced: it gets the number of the call, the names, and the real rename.
  def with_rename(replacement, &block)
    real = File.method(:rename)
    calls = 0
    with_method(File, :rename, ->(from, to) { replacement.call(calls += 1, from, to, real) }, &block)
  end

  # Fails the first renames for longer than the retry, so that the file is moved aside, then those that match.
  def refuse(pattern)
    aside = false
    lambda do |_call, from, to, real|
      aside ||= to.end_with?(".old")
      raise Errno::EACCES, to if !aside || pattern.match?("#{File.extname(from)} to #{File.extname(to)}")

      real.call(from, to)
    end
  end

  def test_an_original_that_was_moved_aside_is_put_back_or_named
    path = file_with("one\n")
    change = -> { Text.edit(path) { |file| file.replace("one", "1") } }
    with_rename(refuse(/\.tmp to/)) { assert_raises(Errno::EACCES, &change) }
    assert_equal "one\n", bytes(path)
    assert_empty leftovers
    error = with_rename(refuse(/\.tmp to|\.old to/)) { assert_raises(EditError, &change) }
    assert_includes error.message, leftovers.first
    assert_equal "one\n", bytes(File.join(@dir, leftovers.first))
  end

  def test_a_copy_that_cannot_be_deleted_does_not_fail_the_edit
    path = file_with("one\n")
    held = nil
    hold = lambda do |_call, from, to, real|
      raise Errno::EACCES, to if held.nil? && !to.end_with?(".old")

      real.call(from, to).tap { held ||= File.open(to, "rb") if to.end_with?(".old") }
    end
    with_rename(hold) { Text.edit(path) { |file| file.replace("one", "1") } }
    assert_equal "1\n", bytes(path)
  ensure
    held&.close
  end

  def test_a_refused_replace_keeps_the_mode
    path = file_with("one\n")
    File.chmod(0o444, path)
    before = File.stat(path).mode
    File.open(path, "rb") do
      Text.edit(path) { |file| file.replace("one", "1") }
    rescue Errno::EACCES
      assert_equal "one\n", bytes(path)
    end
    assert_equal before.to_s(8), File.stat(path).mode.to_s(8)
  ensure
    File.chmod(0o644, path)
  end

  def test_a_file_with_a_long_name_can_be_edited
    path = file_with("one\n", "n" * 230)
    Text.edit(path) { |file| file.replace("one", "1") }
    assert_equal "1\n", bytes(path)
  end

  def test_write_does_not_read_a_file_it_does_not_know
    path = file_with("one\n")
    reads = []
    trace = TracePoint.new(:c_call) { |call| reads << call.method_id if call.method_id == :binread }
    trace.enable { Text.write(path, "1\n") }
    assert_empty reads, "an unreadable file must be replaceable"
  end

  def test_a_failed_backup_leaves_no_file_behind
    a, b = two_files
    missing = File.join(@dir, "folder.txt")
    Dir.mkdir(missing)
    assert_raises(SystemCallError) { ClaudeRuby::Transaction.new({ a => "1\n", missing => "2\n", b => "3\n" }).commit }
    assert_equal ["one\n", "two\n"], [bytes(a), bytes(b)]
    assert_empty leftovers
  end

  def test_edit_all_refuses_a_path_given_twice
    path = file_with("one\n")
    assert_raises(ArgumentError) { Text.edit_all(path, path) { flunk } }
  end

  def test_unchanged_text_is_not_written
    path = file_with("one\n")
    past = Time.at(0)
    File.utime(past, past, path)
    Text.edit(path) { |file| file.replace("one", "one") }
    assert_equal past, File.mtime(path)
  end

  def test_crlf_file_is_refused
    path = file_with("one\r\ntwo\r\n")
    error = assert_raises(EditError) { Text.edit(path) { |file| file.replace("two", "2") } }
    assert_match(/git ls-files --eol/, error.message)
    assert_equal "one\r\ntwo\r\n", bytes(path)
  end

  def test_create_makes_folders_and_refuses_existing_file
    path = File.join(@dir, "new", "deep", "b.md")
    Text.create(path, "x\r\n")
    assert_equal "x\n", bytes(path)
    assert_raises(EditError) { Text.create(path, "y\n") }
  end

  def test_crlf_argument_keeps_the_newlines_of_the_file
    path = file_with("one\r\n  two\r\nthree\r\n")
    Text.edit(path, crlf: :keep) do |file|
      refute_includes file.text, "\r"
      file.replace_line("two", "2\n3")
    end
    assert_equal "one\r\n  2\r\n  3\r\nthree\r\n", bytes(path)
  end

  def test_crlf_setting_of_the_nearest_folder_counts
    file_with("text:\n  crlf: keep\n", ".claude_rb.yml")
    Dir.mkdir(File.join(@dir, "sub"))
    path = file_with("one\r\n", "sub/a.txt")
    Text.edit(path) { |file| file.replace("one", "1") }
    assert_equal "1\r\n", bytes(path)
  end

  def test_crlf_argument_wins_over_the_setting
    file_with("text:\n  crlf: keep\n", ".claude_rb.yml")
    path = file_with("one\r\n")
    assert_raises(EditError) { Text.edit(path, crlf: :refuse) { |file| file.replace("one", "1") } }
    assert_equal "one\r\n", bytes(path)
  end

  def test_mixed_newlines_are_refused_also_with_keep
    ["one\r\ntwo\n", "one\r\ntwo\rthree\r\n"].each do |text|
      path = file_with(text)
      error = assert_raises(EditError) { Text.edit(path, crlf: :keep) { |file| file.replace("one", "1") } }
      assert_match(/mixes/, error.message)
      assert_equal text, bytes(path)
    end
  end

  def test_an_unknown_crlf_mode_is_refused
    path = file_with("one\r\n")
    error = assert_raises(ArgumentError) { Text.edit(path, crlf: :convert) { |file| file.replace("one", "1") } }
    assert_equal "Unknown crlf mode convert; use one of refuse, keep.", error.message
  end

  def test_an_lf_file_stays_lf_with_keep
    path = file_with("one\n")
    Text.edit(path, crlf: :keep) { |file| file.replace("one", "1\r\n2") }
    assert_equal "1\n2\n", bytes(path)
  end

  def test_an_edit_keeps_the_mode_of_the_file
    path = file_with("echo one\n")
    [0o755, 0o444].each do |mode|
      File.chmod(mode, path)
      before = File.stat(path).mode
      Text.edit(path) { |file| file.insert_after("echo ", "a") }
      assert_equal before.to_s(8), File.stat(path).mode.to_s(8)
    end
  ensure
    File.chmod(0o644, path)
  end

  # Windows lets only some users make links, and Ruby then raises Errno::EACCES or NotImplementedError.
  def link_to(target)
    File.join(@dir, "link.txt").tap { |link| File.symlink(target, link) }
  rescue Errno::EACCES, NotImplementedError
    nil
  end

  def test_an_edit_through_a_link_changes_its_target
    path = file_with("one\n")
    return assert(Gem.win_platform?, "links must work here") unless (link = link_to(path))

    Text.edit(link) { |file| file.replace("one", "two") }
    assert File.symlink?(link), "the link must stay"
    assert_equal "two\n", bytes(path)
    assert_raises(ArgumentError, "one file, named twice") { Text.edit_all(path, link) { |files| files[link].replace("two", "2") } }
  end

  def test_write_converts_crlf
    path = File.join(@dir, "c.md")
    Text.write(path, "a\r\nb\r\n")
    assert_equal "a\nb\n", bytes(path)
  end

  def test_write_keeps_crlf_when_asked
    path = File.join(@dir, "c.txt")
    Text.write(path, "a\r\nb\r\n", crlf: :keep)
    assert_equal "a\r\nb\r\n", bytes(path)
    assert_raises(ArgumentError) { Text.write(path, "a\n", crlf: :convert) }
  end

  def test_byte_order_mark_is_kept
    path = file_with("\uFEFFhello\n")
    Text.edit(path) { |file| file.replace("hello", "bye") }
    assert_equal "\uFEFFbye\n", bytes(path)
  end

  def test_non_ascii_text_matches
    path = file_with("café — ü\n")
    Text.edit(path) { |file| file.replace("café", "Café") }
    assert_equal "Café — ü\n", bytes(path)
  end

  def test_git_bash_path_is_converted
    assert_equal "C:/work/x", ClaudeRuby::Path.from("/c/work/x")
    assert_equal "/tmp/x", ClaudeRuby::Path.from("/tmp/x")
    assert_equal "C:/work/x", ClaudeRuby::Path.from("C:/work/x")
  end

  def test_replace_line_keeps_the_line_indentation
    path = file_with("list:\n    - old item\nend\n")
    Text.edit(path) { |file| file.replace_line("- old item", "- new item") }
    assert_equal "list:\n    - new item\nend\n", bytes(path)
  end

  def test_replace_line_indents_every_line_and_keeps_relative_indentation
    path = file_with("  - old\n")
    Text.edit(path) { |file| file.replace_line("- old", "- first\n  - nested\n\n- second\n") }
    assert_equal "  - first\n    - nested\n\n  - second\n", bytes(path)
  end

  def test_replace_line_ignores_blanks_around_the_anchor
    path = file_with("\t  value = 1  \n")
    Text.edit(path) { |file| file.replace_line("  value = 1", "value = 2") }
    assert_equal "\t  value = 2\n", bytes(path)
  end

  def test_replace_line_does_not_match_part_of_a_line
    path = file_with("value = 10\n")
    assert_raises(EditError) { Text.edit(path) { |file| file.replace_line("value = 1", "value = 2") } }
  end

  def test_replace_line_counts_matches
    path = file_with("  x\n    x\n")
    Text.edit(path) { |file| file.replace_line("x", "y", count: 2) }
    assert_equal "  y\n    y\n", bytes(path)
  end

  def test_replace_line_refuses_a_newline_in_the_anchor
    path = file_with("a\nb\n")
    assert_raises(ArgumentError) { Text.edit(path) { |file| file.replace_line("a\nb", "c") } }
  end

  def test_assert_lf_names_file_with_cr
    good = file_with("a\n", "good.txt")
    bad = file_with("a\r\n", "bad.txt")
    Text.lf!(good)
    error = assert_raises(EditError) { Text.lf!(good, bad) }
    assert_match(/bad\.txt/, error.message)
    refute_match(/good\.txt/, error.message)
  end

  # A thread that reads a file during the search adds a path to the table.
  def test_a_read_during_the_search_for_a_file_does_not_fail
    Dir.mktmpdir do |dir|
      one, two, three = %w[1 2 3].map { |name| File.join(dir, name, "same.md").tap { |path| ClaudeRuby::Text.write(path, "x\n") } }
      identical = File.method(:identical?)
      ClaudeRuby::Text.read(one)
      File.define_singleton_method(:identical?) { |*paths| ClaudeRuby::ReadLog.read(three, "x\n") && identical.call(*paths) }
      assert_nil ClaudeRuby::ReadLog.seen(two)
    ensure
      File.define_singleton_method(:identical?, identical) if identical
    end
  end
end
