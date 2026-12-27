require "minitest/autorun"
require_relative "push_sandbox"

# The check `reviews` of a push: which reports it needs, and which edits of a change ask for new ones.
class ReviewCheckTest < Minitest::Test
  include PushSandbox

  def test_a_change_needs_every_review_and_the_answers
    assert_refused("no review by first", "no review by second", "no answers") { reviewed.run }
    change = review(push.change, %w[first answers])
    message = assert_refused("no review by second", change) { reviewed.run }
    refute_includes message, "by first"
    review(change, %w[second])
    assert_equal git("rev-parse", "HEAD"), reviewed.run
  end

  def test_a_file_that_is_only_announced_does_not_change_the_id
    change = push.change
    ClaudeRuby::Text.write(File.join(@folder, "announced.md"), "Later.\n")
    git("add", "-N", "announced.md")
    assert_equal change, push.change
  end

  def test_attributes_that_are_not_committed_do_not_change_the_id
    change = push.change
    write(".gitattributes", "*.md -diff\n")
    assert_equal change, push.change, "of the work tree"
    File.delete(File.join(@folder, ".gitattributes"))
    ClaudeRuby::Text.write(File.join(@dir, "attributes"), "*.md -diff\n")
    git("config", "core.attributesFile", File.join(@dir, "attributes"))
    assert_equal change, push.change, "of the user"
  end

  def test_reviews_without_answers_are_refused
    review(push.change, REVIEWERS)
    assert_refused("no answers to its reviews") { reviewed.run }
  end

  def test_an_empty_report_does_not_count
    change = review
    ClaudeRuby::Text.write(File.join(@reviews, change, "second.md"), "\n")
    assert_refused("no review by second") { reviewed.run }
  end

  def test_the_id_of_the_staged_change_is_that_of_its_commit
    write("a.md", "one\nthree\n")
    git("add", "-A")
    review
    git("commit", "-q", "-m", "Reviewed")
    assert_equal git("rev-parse", "HEAD"), reviewed.run
  end

  def test_a_staged_change_does_not_replace_the_review_of_the_commits
    review
    write("a.md", "one\nthree\n")
    git("add", "-A")
    assert_equal git("rev-parse", "HEAD"), reviewed.run, "the push sends the commits, which are reviewed"
  end

  def test_a_changed_line_needs_new_reviews
    review
    commit_file("a.md", "one\nthree\n")
    assert_refused("no review by first") { reviewed.run }
  end

  def test_a_change_of_whitespace_needs_new_reviews
    review
    commit_file("a.md", "one\n  two\n")
    assert_refused("no review by first") { reviewed.run }
  end

  def test_a_changed_binary_file_needs_new_reviews
    File.binwrite(File.join(@folder, "x.bin"), "\0one")
    git("add", "-A")
    git("commit", "-q", "-m", "Binary")
    review
    File.binwrite(File.join(@folder, "x.bin"), "\0two")
    git("commit", "-q", "-a", "--amend", "-m", "Binary")
    assert_refused("no review by first") { reviewed.run }
  end

  def test_a_change_of_newlines_needs_new_reviews
    commit_bytes("run.sh", "a\nb\n")
    review
    commit_bytes("run.sh", "a\r\nb\r\n")
    assert_refused("no review by first") { reviewed.run }
  end

  def test_a_carriage_return_does_not_hide_later_files
    commit_bytes("b.txt", "x\r+y\n")
    review
    commit_bytes("z.rb", "never reviewed\n")
    assert_refused("no review by first") { reviewed.run }
  end

  def test_a_change_after_a_nul_byte_needs_new_reviews
    commit_file(".gitattributes", "*.dat diff\n")
    commit_bytes("x.dat", "k\0one\n")
    review
    commit_bytes("x.dat", "k\0two\n")
    assert_refused("no review by first") { reviewed.run }
  end

  def test_a_line_that_looks_like_a_header_of_the_patch_counts
    %w[index Binary\ files].each do |word|
      commit_bytes("x.md", "#{word} one\n")
      review
      commit_bytes("x.md", "#{word} two\n")
      assert_refused("no review by first") { reviewed.run }
    end
  end

  def test_the_end_of_a_file_without_a_newline_counts
    commit_bytes("x.md", "a\n")
    review
    commit_bytes("x.md", "a")
    assert_refused("no review by first") { reviewed.run }
  end

  def test_a_changed_file_mode_needs_new_reviews
    review
    git("update-index", "--chmod=+x", "a.md")
    git("commit", "-q", "-m", "Mode")
    assert_refused("no review by first") { reviewed.run }
  end

  def test_the_mode_of_a_changed_file_counts
    ids = %w[100644 120000].map do |mode|
      git("read-tree", "HEAD")
      %w[old new].map do |text|
        blob = ClaudeRuby::Command.capture("git", "hash-object", "-w", "--stdin", chdir: @folder, input: text).strip
        git("update-index", "--add", "--cacheinfo", "#{mode},#{blob},link")
        git("commit-tree", git("write-tree"), "-p", "HEAD", "-m", text)
      end.then do |base, change|
        git("update-ref", "refs/remotes/backup/main", base)
        git("read-tree", change)
        git("update-ref", "refs/heads/topic", base)
        push.change
      end
    end
    refute_equal(*ids)
  end

  def test_the_reviews_hold_after_another_message_and_a_merge_of_the_base
    review
    git("commit", "-q", "--amend", "-m", "Another message")
    move_base("b.md", "x\n")
    git("merge", "-q", "backup/main")
    assert_equal git("rev-parse", "HEAD"), reviewed.run
  end

  def test_the_reviews_hold_after_a_rebase_that_moves_the_changed_lines
    commit_file("long.md", (1..30).map { |number| "#{number}\n" }.join)
    git("push", "-q", "backup", "topic:main")
    commit_file("long.md", (1..30).map { |number| number == 25 ? "changed\n" : "#{number}\n" }.join)
    review
    move_base("long.md", "new\n#{(1..30).map { |number| "#{number}\n" }.join}")
    git("rebase", "-q", "backup/main")
    assert_equal git("rev-parse", "HEAD"), reviewed.run
  end

  def test_the_id_does_not_depend_on_the_settings_of_the_user
    commit_file("lines.md", "a\na\nb\nb\na\na\n") # two diffs of this text are the shortest: one per algorithm
    commit_file("far.md", "1\n\n3\n4\n5\n6\n7\n8\n9\n\n11\n12\n")
    write("order", "x.bin\n")
    git("push", "-q", "backup", "topic:main")
    write("far.md", "one\n\n3\n4\n5\n6\n7\n8\n9\n\n11\ntwelve\n") # two hunks, with blank lines between the changes
    write("lines.md", "a\nb\na\nc\nb\nc\n")
    File.binwrite(File.join(@folder, "x.bin"), "\0one")
    git("add", "-A")
    change = push.change
    { "diff.context" => "0", "diff.noprefix" => "true", "diff.algorithm" => "histogram", "core.abbrev" => "5", "color.ui" => "always",
      "diff.suppressBlankEmpty" => "true", "diff.interHunkContext" => "20", "diff.orderFile" => "order", "diff.indentHeuristic" => "false" }.each do |name, value|
      git("config", name, value)
      assert_equal change, push.change, name
    end
    git("commit", "-q", "-m", "Reviewed")
    review(change)
    assert_equal git("rev-parse", "HEAD"), reviewed.run, "the commits with every setting"
  end

  def test_a_branch_that_changes_nothing_needs_no_review
    git("reset", "-q", "--hard", "backup/main")
    assert_equal git("rev-parse", "HEAD"), reviewed.run
    assert_includes assert_raises(ClaudeRuby::Push::Error) { push.change }.message, "changes nothing"
  end

  def test_a_reviewer_cannot_stand_for_the_answers_or_for_another_reviewer
    [%w[answers], %w[Answers], %w[first First], %w[Bob\ Smith]].each do |reviewers|
      assert_raises(ClaudeRuby::Reviews::Error, reviewers.inspect) { push(checks: [:reviews], reviewers:, review_folder: @reviews) }
    end
    assert push(checks: [:reviews], reviewers: %w[jane.doe], review_folder: @reviews)
  end

  def test_the_check_of_reviews_names_a_missing_setting
    assert_includes assert_raises(ArgumentError) { push(checks: [:reviews], review_folder: @reviews) }.message, "push: reviewers:"
    assert_includes assert_raises(ArgumentError) { push(checks: [:reviews], reviewers: REVIEWERS) }.message, "push: review_folder:"
    assert_equal "Unknown push check spelling; use one of secrets, private, reviews.", assert_raises(ArgumentError) { push(checks: [:spelling]) }.message
  end

  def test_a_pattern_finds_the_reports_in_one_of_several_folders
    change = push.change
    REVIEWERS.each { |name| ClaudeRuby::Text.write(File.join(@dir, "items/7/reviews", change, "#{name}.md"), "Nothing found.\n") }
    FileUtils.mkdir_p(File.join(@dir, "items/6/reviews"))
    pattern = "../items/*/reviews" # relative to the clone
    message = assert_refused("no answers") { reviewed(review_folder: pattern).run }
    assert_includes message, "items/7/reviews/#{change}/answers.md"
    ClaudeRuby::Text.write(File.join(@dir, "items/7/reviews", change, "answers.md"), "None.\n")
    assert reviewed(review_folder: pattern).run
  end

  def test_a_folder_whose_name_looks_like_a_pattern_is_taken_by_its_name
    @reviews = File.join(@dir, "re[v]iews")
    review
    assert reviewed.run
  end

  def test_a_pattern_without_a_folder_names_what_is_missing
    FileUtils.mkdir_p(File.join(@dir, "items"))
    message = assert_refused("no review by first") { reviewed(review_folder: "../items/*/reviews").run }
    assert_includes message, "items/*/reviews/#{push.change}/first.md"
  end

  def test_a_pattern_can_name_the_folder_itself_too
    review
    assert reviewed(review_folder: "../{,items/*/}reviews").run
  end
end
