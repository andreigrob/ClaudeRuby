require "minitest/autorun"
require "tmpdir"
require "claude_rb"

class OriginalsTest < Minitest::Test
  def setup
    @dir = Dir.mktmpdir
    %w[a.md b/c.md].each { |name| write(name, "old\n") }
    Dir.mkdir(at("empty"))
    @originals = ClaudeRuby::Originals.new(at("work"), at("store"), %w[a.md b b/c.md empty new.md])
  end

  def teardown = FileUtils.rm_rf(@dir)

  def at(name) = File.join(@dir, name == "store" || name.start_with?("store/", "work") ? name : "work/#{name}")

  def write(name, text) = ClaudeRuby::Text.create(at(name), text)

  def texts = Dir.glob("**/*", base: at("work")).sort.to_h { |name| [name, File.file?(at(name)) ? File.binread(at(name)) : nil] }

  OLD = { "a.md" => "old\n", "b" => nil, "b/c.md" => "old\n", "empty" => nil }.freeze

  def test_an_unchanged_folder_stays_as_it_is
    assert_empty(@originals.restore { flunk "nothing has changed" })
    assert_equal OLD, texts
  end

  def test_changed_added_and_removed_files_and_folders_go_back
    FileUtils.rm_rf([at("a.md"), at("b"), at("empty")])
    write("a.md/inner.md", "new\n")
    File.delete(at("a.md/inner.md"))
    write("b", "new\n")
    write("new.md", "new\n")
    assert_empty(@originals.restore { |paths| paths })
    assert_equal OLD, texts
  end

  def test_a_file_that_the_block_does_not_know_is_moved_and_named
    File.binwrite(at("a.md"), "mine\n")
    assert_equal ["a.md"], @originals.restore { [] }
    assert_equal [OLD, "mine\n"], [texts, File.binread(at("store/found/a.md"))]
  end

  def test_a_file_that_cannot_go_back_is_named_and_the_others_go_back
    File.delete(at("a.md"))
    write("a.md/mine.md", "mine\n")
    File.delete(at("b/c.md"))
    assert_equal ["a.md"], @originals.restore { |paths| paths }
    assert_equal ["mine\n", "old\n", "old\n"], [at("a.md/mine.md"), at("b/c.md"), at("store/old/a.md")].map { |file| File.binread(file) }
  end

  def test_a_changed_mode_goes_back
    skip "Windows has no executable bit" if Gem.win_platform?
    File.chmod(0o755, at("a.md"))
    assert_empty(@originals.restore { |paths| paths })
    assert_equal 0o644, File.stat(at("a.md")).mode & 0o777
  end

  def test_a_file_that_cannot_be_moved_away_is_not_replaced
    File.binwrite(at("a.md"), "mine\n")
    File.binwrite(at("store/found"), "in the way\n")
    File.delete(at("b/c.md"))
    assert_equal ["a.md"], @originals.restore { [] }
    assert_equal ["mine\n", "old\n", "old\n"], [at("a.md"), at("store/old/a.md"), at("b/c.md")].map { |file| File.binread(file) }
  end

  # As a program does that opens the file without sharing it.
  def test_a_file_that_cannot_be_read_does_not_stop_the_others
    File.delete(at("a.md"))
    compare = FileUtils.method(:compare_file)
    FileUtils.define_singleton_method(:compare_file) { |*| raise Errno::EACCES }
    @originals.restore { [] }
    assert_equal "old\n", File.binread(at("a.md"))
  ensure
    FileUtils.define_singleton_method(:compare_file, compare)
  end

  def test_a_file_of_the_change_that_is_held_is_moved_with_the_text_that_is_saved_meanwhile
    File.binwrite(at("a.md"), "new\n")
    delete = File.method(:delete)
    held = at("a.md")
    File.define_singleton_method(:delete) { |*| File.binwrite(held, "mine\n") && raise(Errno::EACCES) }
    assert_equal ["a.md"], @originals.restore { |paths| paths }
    assert_equal ["old\n", "mine\n"], [at("a.md"), at("store/found/a.md")].map { |file| File.binread(file) }
  ensure
    File.define_singleton_method(:delete, delete)
  end

  def test_a_text_that_is_saved_while_other_files_are_asked_for_is_moved
    %w[a.md b/c.md].each { |name| File.binwrite(at(name), "new\n") }
    left = @originals.restore { |paths| paths.tap { File.binwrite(at("a.md"), "mine\n") } }
    assert_equal ["a.md"], left
    assert_equal [OLD, "mine\n"], [texts, File.binread(at("store/found/a.md"))]
  end

  def test_a_file_that_appears_while_a_move_waits_is_not_replaced
    File.delete(at("a.md"))
    move = FileUtils.method(:mv)
    appears = at("a.md")
    FileUtils.define_singleton_method(:mv) do |*paths|
      define_singleton_method(:mv, move)
      File.binwrite(appears, "mine\n")
      raise Errno::EACCES
    end
    assert_equal ["a.md"], @originals.restore { |paths| paths }
    assert_equal ["mine\n", "old\n"], [at("a.md"), at("store/old/a.md")].map { |file| File.binread(file) }
  ensure
    FileUtils.define_singleton_method(:mv, move)
  end
end
