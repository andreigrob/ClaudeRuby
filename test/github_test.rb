require "minitest/autorun"
require "json"
require "claude_rb"

class GithubTest < Minitest::Test
  # Stands in for gh: answers each call with the next canned reply (a String, or an exception to raise).
  class FakeGh
    attr_reader :calls

    def initialize(*replies)
      @replies = replies
      @calls = []
    end

    def run(*args, input: nil)
      @calls << [args, input]
      reply = @replies.shift
      raise reply if reply.is_a?(Exception)

      reply
    end

    def json(*args) = JSON.parse(run(*args))
  end

  def body(text) = JSON.generate("body" => text)

  def test_draft_lists_every_finding
    error = assert_raises(ClaudeRuby::Draft::Error) { ClaudeRuby::Draft.new("We fixed it.\nSee #FOLLOWUP.").clean! }
    assert_equal "line 1: first person (We)\nline 2: placeholder (#FOLLOWUP)", error.message
  end

  def test_draft_checks_only_its_rules
    assert ClaudeRuby::Draft.new("Co-Authored-By: A", rules: %i[first_person placeholder]).clean!
  end

  def test_preview_shows_the_removed_and_added_lines_and_sends_nothing
    gh = FakeGh.new(body("Title\nOld line\n"))
    preview = ClaudeRuby::PR.new("o/r", 7, gh:).preview(ClaudeRuby::Draft.new("Title\nNew line\n"))
    assert_equal [["Old line"], ["New line"]], [preview.removed, preview.added]
    assert_equal [[%w[api repos/o/r/pulls/7], nil]], gh.calls
  end

  def test_update_sends_the_body_and_reads_it_back
    gh = FakeGh.new("{}", body("New body\n"))
    assert_equal "New body\n", ClaudeRuby::PR.new("o/r", 7, gh:).update(ClaudeRuby::Draft.new("New body"))
    assert_equal [%w[api repos/o/r/pulls/7 -X PATCH -F body=@-], "New body"], gh.calls.first
  end

  def test_update_raises_when_the_body_read_back_differs
    gh = FakeGh.new("{}", body("Old body"))
    assert_raises(ClaudeRuby::Gh::Error) { ClaudeRuby::PR.new("o/r", 7, gh:).update(ClaudeRuby::Draft.new("New body")) }
  end

  def test_update_refuses_a_draft_with_findings_and_sends_nothing
    gh = FakeGh.new
    assert_raises(ClaudeRuby::Draft::Error) { ClaudeRuby::PR.new("o/r", 7, gh:).update(ClaudeRuby::Draft.new("I changed it")) }
    assert_empty gh.calls
  end

  def test_threads_read_the_review_threads
    node = { "id" => "T1", "isResolved" => false, "path" => "a.rb", "line" => 3, "comments" => { "nodes" => [{ "body" => "Rename it." }] } }
    gh = FakeGh.new(JSON.generate("data" => { "repository" => { "pullRequest" => { "reviewThreads" => { "nodes" => [node] } } } }))
    thread = ClaudeRuby::PR.new("o/r", 7, gh:).threads.first
    assert_equal ["T1", "a.rb", 3, "Rename it.", false], [thread.id, thread.path, thread.line, thread.body, thread.resolved]
    assert_includes gh.calls.first.first, "owner=o"
  end

  def test_reply_and_resolve_name_the_thread
    gh = FakeGh.new("{}", "{}")
    pr = ClaudeRuby::PR.new("o/r", 7, gh:)
    thread = ClaudeRuby::PR::Thread.new("T1", "a.rb", 3, "Rename it.", false)
    pr.reply(thread, ClaudeRuby::Draft.new("Fixed in abc1234."))
    pr.resolve(thread)
    assert_equal [["id=T1", "body=Fixed in abc1234."], ["id=T1"]], gh.calls.map { |args, _| args.grep(/\A(?:id|body)=/) }
  end

  def test_issue_reports_labels_it_could_not_add
    gh = FakeGh.new("https://github.com/o/r/issues/42\n", "", ClaudeRuby::Gh::Error.new("no permission"))
    filed = ClaudeRuby::Issue.file("o/r", "Proposal: one table", ClaudeRuby::Draft.new("Body."), labels: %w[docs P2], gh:)
    assert_equal [42, "https://github.com/o/r/issues/42", ["P2"]], [filed.number, filed.url, filed.missing_labels]
    assert_equal "Body.", gh.calls.first.last
  end

  def test_issue_checks_the_title
    assert_raises(ClaudeRuby::Draft::Error) { ClaudeRuby::Issue.file("o/r", "TODO title", ClaudeRuby::Draft.new("Body."), gh: FakeGh.new) }
  end
end
