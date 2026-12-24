require "minitest/autorun"
require "tmpdir"
require "claude_rb"

class ReviewsTest < Minitest::Test
  CHANGE = "a1" * 32

  def setup
    @dir = Dir.mktmpdir
    @reviews = ClaudeRuby::Reviews.new(@dir)
  end

  def teardown = FileUtils.remove_entry(@dir)

  def assert_refused(text, *arguments)
    assert_includes assert_raises(ClaudeRuby::Reviews::Error) { @reviews.save(*arguments) }.message, text
    assert_empty Dir.children(@dir)
  end

  def test_keeps_the_latest_report_of_a_reviewer
    @reviews.save(CHANGE, "first", "Old.\n")
    path = @reviews.save(CHANGE, "first", "New.\n")
    assert_equal [File.join(@dir, CHANGE, "first.md"), "New.\n"], [path, ClaudeRuby::Text.read(path)]
    assert_equal 1, @reviews.missing(CHANGE, ["first"]).size, "only the answers are missing"
  end

  def test_a_new_report_needs_new_answers_and_the_old_ones_stay
    @reviews.save(CHANGE, "first", "Old.\n")
    answers = File.join(@dir, CHANGE, "answers.md")
    ClaudeRuby::Text.write(answers, "Answer.\n")
    @reviews.save(CHANGE, "first", "Old.\n")
    assert_empty @reviews.missing(CHANGE, ["first"]), "the same report again"
    @reviews.save(CHANGE, "first", "New finding.\n")
    assert_equal 1, @reviews.missing(CHANGE, ["first"]).size
    assert_equal ["Answer.\n"], Dir[File.join(@dir, CHANGE, "answers-*.old")].map { |path| ClaudeRuby::Text.read(path) }
  end

  def test_two_reviewers_who_save_at_once_wait_for_each_other
    answers = File.join(@dir, CHANGE, "answers.md")
    ClaudeRuby::Text.write(answers, "Answer.\n")
    saving = nil
    ClaudeRuby::FileLock.hold([answers]) do
      saving = Thread.new { @reviews.save(CHANGE, "first", "Finding.\n") }
      refute saving.join(0.3), "the answers are held by another reviewer"
      assert File.file?(answers)
    end
    saving.join
    refute File.exist?(answers)
  end

  def test_refuses_a_text_that_is_not_a_change_id
    assert_refused("claude_rb change FOLDER", "../../x", "first", "Text.\n")
  end

  def test_refuses_a_name_that_leaves_the_folder_or_takes_the_place_of_the_answers
    assert_refused("cannot name a reviewer", CHANGE, "../x", "Text.\n")
    assert_refused("cannot name a reviewer", CHANGE, "answers", "Text.\n")
  end

  def test_letter_case_does_not_matter_on_any_computer
    @reviews.save(CHANGE.upcase, "First", "Nothing found.\n")
    assert_equal [[CHANGE], ["first.md"]], [Dir.children(@dir), Dir.children(File.join(@dir, CHANGE))]
    assert_equal 1, @reviews.missing(CHANGE, ["FIRST"]).size, "only the answers are missing"
  end

  def test_refuses_an_empty_report
    assert_refused("is empty", CHANGE, "first", " \n")
  end

  def test_refuses_a_name_that_windows_keeps_for_a_device
    %w[nul CON com1 lpt9.old].each { |name| assert_refused("cannot name a reviewer", CHANGE, name, "Nothing found.\n") }
    assert File.file?(@reviews.save(CHANGE, "conrad", "Nothing found.\n"))
  end

  def test_a_report_in_another_encoding_counts
    folder = File.join(@dir, CHANGE)
    FileUtils.mkdir_p(folder)
    %w[first answers].each { |name| File.binwrite(File.join(folder, "#{name}.md"), "Caf\xE9\n".b) }
    assert_empty @reviews.missing(CHANGE, ["first"])
  end
end
