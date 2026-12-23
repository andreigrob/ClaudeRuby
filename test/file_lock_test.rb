require "minitest/autorun"
require "rbconfig"
require "tmpdir"
require "claude_rb"
require_relative "stand_in"

# Several processes, threads and other programs that change the same files: no change is lost.
class FileLockTest < Minitest::Test
  include StandIn

  Text = ClaudeRuby::Text
  EditError = ClaudeRuby::EditError
  LIB = File.expand_path("../lib", __dir__)

  ADD_LINES = <<~'RUBY'
    path, name, count = ARGV
    count.to_i.times { |i| ClaudeRuby::Text.edit(path) { |file| file.insert_before("end\n", "#{name}-#{i}\n") } }
  RUBY
  EDIT_BOTH = <<~'RUBY'
    15.times do
      ClaudeRuby::Text.edit_all(*ARGV) { |files| files.each_value { |file| file.insert_before("end\n", "x\n") } }
    end
  RUBY
  CREATE = <<~'RUBY'
    path, name = ARGV
    begin
      ClaudeRuby::Text.create(path, "#{name}\n")
    rescue ClaudeRuby::EditError
      exit 3
    end
  RUBY
  HOLD = <<~'RUBY'
    ClaudeRuby::Text.edit(ARGV[0]) do |_file|
      $stdout.puts "holding"
      $stdout.flush
      sleep
    end
  RUBY

  def setup
    @dir = Dir.mktmpdir
    @path = file_with("end\n")
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def file_with(text, name = "a.txt")
    File.join(@dir, name).tap { |path| File.binwrite(path, text) }
  end

  def command(code, *args)
    script = File.join(@dir, "session-#{code.hash.abs}.rb")
    File.binwrite(script, code) unless File.exist?(script)
    [RbConfig.ruby, "-I", LIB, "-rclaude_rb", script, *args]
  end

  # Starts one process per argument list at the same time, and returns their exit statuses.
  def run_sessions(code, argument_lists)
    pids = argument_lists.map { |args| Process.spawn(*command(code, *args)) }
    pids.map { |pid| Process.wait2(pid).last.exitstatus }
  end

  # Yields while another process is inside an edit of @path, then kills that process.
  def while_another_session_edits
    IO.popen(command(HOLD, @path)) do |session|
      assert_equal "holding", session.gets.to_s.chomp
      yield
    ensure
      Process.kill(:KILL, session.pid)
    end
  end

  def lock_timeout(seconds)
    file_with("text:\n  lock_timeout: #{seconds}\n", ".claude_rb.yml")
  end

  def leftovers = Dir.children(@dir).grep(/claude_rb-/)

  def test_edits_of_several_sessions_are_all_kept
    statuses = run_sessions(ADD_LINES, (1..8).map { |n| [@path, "s#{n}", "25"] })
    expected = (1..8).flat_map { |n| (0...25).map { |i| "s#{n}-#{i}" } }
    assert_equal [0], statuses.uniq
    assert_equal expected.sort, File.readlines(@path, chomp: true).tap(&:pop).sort, "every line of every session must be there"
    assert_empty leftovers
  end

  def test_groups_in_opposite_order_do_not_block_each_other
    other = file_with("end\n", "b.txt")
    assert_equal [0], run_sessions(EDIT_BOTH, [[@path, other], [other, @path]] * 2).uniq
    assert_equal [61, 61], [@path, other].map { |path| File.readlines(path).size }
  end

  def test_threads_wait_for_each_other
    8.times.map { |n| Thread.new { Text.edit(@path) { |file| file.insert_before("end\n", "#{n}\n").tap { sleep 0.01 } } } }.each(&:join)
    assert_equal 9, File.readlines(@path).size
  end

  def test_one_session_creates_a_file
    path = File.join(@dir, "new", "file.txt")
    statuses = run_sessions(CREATE, (1..8).map { |n| [path, "s#{n}"] })
    assert_equal [0] + [3] * 7, statuses.sort
    assert_equal "s#{statuses.index(0) + 1}\n", File.binread(path), "the file must hold the text of the session that succeeded"
  end

  def test_a_locked_file_is_refused_after_the_time_limit
    lock_timeout(1)
    while_another_session_edits do
      [-> { Text.edit(@path) { flunk "must not run" } }, -> { Text.write(@path, "new\n") }, -> { Text.create(@path, "new\n") }].each do |change|
        error = assert_raises(EditError) { change.call }
        assert_includes error.message, "a.txt: another edit holds it for more than 1 s"
      end
    end
    assert_equal "end\n", File.binread(@path)
  end

  def test_a_killed_session_releases_its_file
    lock_timeout(5)
    while_another_session_edits { nil }
    Text.edit(@path) { |file| file.replace("end", "done") }
    assert_equal "done\n", File.binread(@path)
  end

  def test_a_change_without_the_lock_is_kept_and_the_edit_refused
    error = assert_raises(EditError) do
      Text.edit(@path) do |file|
        file.replace("end", "mine")
        File.binwrite(@path, "theirs\n")
      end
    end
    assert_match(/a\.txt: changed by another program .*run the edit again/i, error.message)
    assert_equal "theirs\n", File.binread(@path)
    assert_empty leftovers
  end

  def test_a_change_of_one_file_refuses_the_group
    other = file_with("end\n", "b.txt")
    assert_raises(EditError) do
      Text.edit_all(@path, other) do |files|
        files.each_value { |file| file.replace("end", "mine") }
        File.binwrite(other, "theirs\n")
      end
    end
    assert_equal ["end\n", "theirs\n"], [@path, other].map { |path| File.binread(path) }
  end

  def test_a_file_removed_during_the_edit_is_not_written_again
    assert_raises(EditError) do
      Text.edit(@path) do |file|
        file.replace("end", "mine")
        File.delete(@path)
      end
    end
    refute File.exist?(@path)
  end

  def test_an_edit_inside_an_edit_of_the_same_file_does_not_wait
    error = assert_raises(EditError) do
      Text.edit(@path) do |outer|
        Text.edit(@path) { |inner| inner.replace("end", "inner") }
        outer.replace("end", "outer")
      end
    end
    assert_match(/changed by another program/, error.message)
    assert_equal "inner\n", File.binread(@path)
  end

  # Other names of one file: relative, and on Windows with a dot at the end, with a long-path prefix, in other case,
  # through the share of the drive (where this user may use it) and by its short name.
  def other_names(path)
    FileUtils.mkdir_p(File.join(@dir, "x"))
    names = [File.join(@dir, ".", "x", "..", File.basename(path))]
    return names unless Gem.win_platform?

    full = File.realpath(path)
    names + ["#{path}.", "//?/#{full}", full.swapcase, "//localhost/#{full.sub(":", "$")}", File.join(@dir, "ALONGN~1.TXT")]
      .select { |name| File.exist?(name) }
  end

  def test_every_name_of_a_file_has_one_lock_and_keeps_its_name
    path = file_with("end\n", "a long name.txt")
    other_names(path).each do |name|
      assert_equal ClaudeRuby::Path.identity(path), ClaudeRuby::Path.identity(name), name
      Text.edit(name) { |file| file.insert_before("end\n", "x\n") }
      assert Dir.children(@dir).any? { |child| child.casecmp?("a long name.txt") }, "after an edit through #{name}"
    end
    assert_equal other_names(path).size + 1, File.readlines(path).size
  end

  def test_every_name_of_a_folder_gives_the_same_lock
    folder = File.join(@dir, "a long folder")
    FileUtils.mkdir_p(File.join(folder, "x"))
    path = file_with("end\n", "a long folder/a.txt")
    names = [File.join(folder, "x", "..", "a.txt")]
    names += ["#{folder}./a.txt", File.join(@dir, "ALONGF~1", "a.txt")].select { |name| File.exist?(name) }
    names.each { |name| assert_equal ClaudeRuby::Path.identity(path), ClaudeRuby::Path.identity(name), name }
  end

  # A cancelled edit leaves the whole group as it was, or changed as a whole, and no other file.
  def test_a_cancelled_group_edit_is_done_or_not_done
    cancel = Class.new(StandardError)
    paths = %w[1 2 3].map { |name| file_with("old\n", name) }
    40.times do |round|
      paths.each { |path| File.binwrite(path, "old\n") }
      editing = Queue.new
      edit = Thread.new do
        Text.edit_all(*paths) { |files| files.each_value { |file| file.replace("old", "new") }; editing << 1 }
      rescue cancel
        nil
      end
      editing.pop
      sleep round * 0.0005
      edit.raise(cancel)
      edit.join
      assert_equal 1, paths.map { |path| File.binread(path) }.uniq.size, "round #{round}: half of the group is changed"
      assert_empty leftovers
    end
  end

  def test_a_name_that_starts_with_a_tilde_is_an_ordinary_name
    path = Dir.chdir(@dir) { "~$notes.txt".tap { |name| Text.create(name, "a\n") } }
    assert_equal "a\n", File.binread(File.join(@dir, path))
  end

  def test_a_change_of_an_unedited_file_refuses_the_group
    other = file_with("two\n", "b.txt")
    assert_raises(EditError) do
      Text.edit_all(@path, other) do |files|
        files[@path].replace("end", files[other].text.chomp)
        File.binwrite(other, "theirs\n")
      end
    end
    assert_equal ["end\n", "theirs\n"], [@path, other].map { |path| File.binread(path) }
  end

  def test_the_time_limit_holds_for_a_whole_group
    lock_timeout(1)
    other = file_with("end\n", "b.txt")
    ready = Queue.new
    holders = { @path => 0.7, other => 1.5 }.map { |path, time| Thread.new { Text.edit(path) { ready << path; sleep time } } }
    2.times { ready.pop }
    assert_raises(EditError) { Text.edit_all(@path, other) { flunk "must not run" } }
    holders.each(&:join)
  end

  def test_a_reader_never_finds_the_file_missing
    session = Process.spawn(*command(ADD_LINES, @path, "s", "40"))
    reads = 0
    until Process.wait(session, Process::WNOHANG)
      assert_match(/end\n\z/, Text.read(@path))
      reads += 1
    end
    assert_operator reads, :>, 10
    assert_equal 41, File.readlines(@path).size, "the reader must not stop an edit"
  end

  def test_write_refuses_text_from_an_old_read
    text = Text.read(@path)
    File.binwrite(@path, "theirs\n")
    error = assert_raises(EditError) { Text.write(@path, text + "mine\n") }
    assert_match(/a\.txt: changed since this process read it/, error.message)
    assert_equal "theirs\n", File.binread(@path)
  end

  def test_an_edit_does_not_make_an_old_read_current
    text = Text.read(@path)
    File.binwrite(@path, "theirs\n")
    Text.edit(@path) { |file| file.insert_after("theirs\n", "more\n") }
    assert_raises(EditError) { Text.write(@path, text) }
    assert_equal "theirs\nmore\n", File.binread(@path)
  end

  def test_reading_lines_does_not_make_an_old_read_current
    text = Text.read(@path)
    File.binwrite(@path, "theirs\n")
    Text.lines(@path, 1..1)
    assert_raises(EditError) { Text.write(@path, text) }
  end

  def test_write_refuses_text_from_old_lines
    text = Text.lines(@path, 1..)
    File.binwrite(@path, "theirs\n")
    assert_raises(EditError) { Text.write(@path, text) }
  end

  def test_another_name_in_other_case_is_another_file_where_the_system_says_so
    Text.read(@path)
    other = file_with("other\n", "A.TXT")
    return assert_equal("other\n", File.binread(@path)) if File.identical?(@path, other)

    Text.write(other, "new\n")
    assert_equal "new\n", File.binread(other)
  end

  def test_write_accepts_a_new_read_and_own_changes
    text = Text.read(@path)
    Text.write(@path, "#{text}1\n")
    Text.write(@path, "#{text}3\n")
    File.binwrite(@path, "theirs\n")
    Text.write(@path, "#{Text.read(@path)}mine\n")
    assert_equal "theirs\nmine\n", File.binread(@path)
  end

  def test_write_refuses_to_drop_an_edit_of_the_same_process
    text = Text.read(@path)
    Thread.new { Text.edit(@path) { |file| file.insert_after("end\n", "edit\n") } }.join
    assert_raises(EditError) { Text.write(@path, text) }
    assert_equal "end\nedit\n", File.binread(@path)
  end

  def test_write_refuses_an_old_read_after_the_folder_was_made_again
    path = file_with("old\n", "x/state.txt".tap { FileUtils.mkdir_p(File.join(@dir, "x")) })
    text = Text.read(path)
    File.rename(File.join(@dir, "x"), File.join(@dir, "y"))
    FileUtils.mkdir_p(File.join(@dir, "x"))
    File.binwrite(path, "theirs\n")
    assert_raises(EditError) { Text.write(path, text) }
  end

  def test_a_read_does_not_count_for_a_file_of_the_same_name_in_another_folder
    paths = %w[x y].map { |folder| FileUtils.mkdir_p(File.join(@dir, folder)) && file_with("#{folder}\n", "#{folder}/a.txt") }
    Text.read(paths.first)
    Text.write(paths.last, "new\n")
    assert_equal "new\n", File.binread(paths.last)
  end

  # Such as the root folders of two disks: the lock is shared, and nothing else.
  def test_two_files_with_one_lock_name_are_two_files
    paths = %w[x y].map { |folder| FileUtils.mkdir_p(File.join(@dir, folder)) && file_with("#{folder}\n", "#{folder}/a.txt") }
    with_method(ClaudeRuby::Path, :identity, ->(_path) { "one name" }) do
      Text.edit_all(*paths) { |files| files.each_value { |file| file.replace("\n", "1\n") } }
      text = paths.map { |path| Text.read(path) }.first
      Text.write(paths.first, "#{text}2\n")
    end
    assert_equal ["x1\n2\n", "y1\n"], paths.map { |path| File.binread(path) }
  end

  def test_write_refuses_an_old_read_under_each_name
    path = file_with("end\n", "a long name.txt")
    other_names(path).each do |name|
      text = Text.read(path)
      File.binwrite(path, "theirs #{name.hash}\n")
      assert_raises(EditError, name) { Text.write(name, text) }
    end
  end

  def test_a_group_refuses_two_names_of_one_file
    path = file_with("end\n", "a long name.txt")
    other_names(path).each { |name| assert_raises(ArgumentError, name) { Text.edit_all(path, name) { flunk "must not run" } } }
  end

  def test_write_replaces_a_file_that_was_never_read
    Text.write(@path, "first\n")
    File.binwrite(@path, "a tool's output\n")
    Text.write(@path, "second\n")
    assert_equal "second\n", File.binread(@path)
  end
end
