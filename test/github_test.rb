require "minitest/autorun"
require "json"
require "rbconfig"
require "tmpdir"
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

    def json(*args, input: nil) = JSON.parse(run(*args, input:))
  end

  def test_watch_uses_the_host_that_gh_uses
    previous = ENV.fetch("GH_HOST", nil)
    urls = [nil, "git.example.com"].map do |host|
      ENV["GH_HOST"] = host
      gh = FakeGh.new(ClaudeRuby::Gh::Error.new("timed out", status: 8))
      ClaudeRuby::Watch.new("o/r", 7, gh:).wait(:state, timeout: "1m")
      gh.calls.flatten.grep(%r{/o/r/pull/7})
    end
    assert_equal [["https://github.com/o/r/pull/7"], ["https://git.example.com/o/r/pull/7"]], urls
  ensure
    ENV["GH_HOST"] = previous
  end

  def test_draft_rules_come_from_the_settings_unless_the_call_names_them
    Dir.mktmpdir do |dir|
      path = File.join(dir, "draft.md")
      ClaudeRuby::Text.write(path, "Title\n\nI wrote TODO.\n")
      assert_equal %i[first_person placeholder], ClaudeRuby::Draft.read(path).findings.map(&:rule).sort
      ClaudeRuby::Text.write(File.join(dir, ".claude_rb.yml"), "draft:\n  rules: [placeholder]\n")
      assert_equal [:placeholder], ClaudeRuby::Draft.read(path).findings.map(&:rule)
      assert_equal [:placeholder], ClaudeRuby::Draft::Post.read(path).body.findings.map(&:rule)
      assert_equal [:first_person], ClaudeRuby::Draft.read(path, rules: [:first_person]).findings.map(&:rule)
      ClaudeRuby::Text.write(File.join(dir, ".claude_rb.yml"), "draft:\n  rules: [spelling]\n")
      error = assert_raises(ArgumentError) { ClaudeRuby::Draft.read(path) }
      assert_match(/Unknown draft rule spelling; use one of .*placeholder/, error.message)
    end
  end

# One item of a REST search for pull requests; merged_at is nil while the pull request is not merged.
def found(repo, number, created, state: "closed", merged_at: "2026-12-21T09:00:00Z")
  { "repository_url" => "https://api.github.com/repos/#{repo}", "number" => number, "title" => "t#{number}", "state" => state,
    "html_url" => "https://github.com/#{repo}/pull/#{number}", "created_at" => created, "pull_request" => { "merged_at" => merged_at } }
end

def test_search_lists_the_pull_requests_of_one_utc_day_in_creation_order
  items = [found("o/b", 9, "2026-12-20T15:00:00Z"), found("o/a", 3, "2026-12-20T01:00:00Z", state: "open", merged_at: nil),
           found("o/c", 5, "2026-12-20T20:00:00Z", merged_at: nil)]
  gh = FakeGh.new(JSON.generate("items" => items))
  prs = ClaudeRuby::PR.search(author: "me", created: Date.new(2026, 12, 20), gh:)
  assert_equal [["o/a", 3, "open"], ["o/b", 9, "merged"], ["o/c", 5, "closed"]], prs.map { |pr| [pr.repo, pr.number, pr.state] }
  assert_equal "https://github.com/o/a/pull/3", prs.first.url
  assert_equal ["api", "-X", "GET", "search/issues", "-f", "q=is:pr author:me created:2026-12-20", "-f", "per_page=100"],
               gh.calls.first[0], "the whole call: its query and the limit of 100 results"
end

def test_search_requires_a_date
  error = assert_raises(ArgumentError) { ClaudeRuby::PR.search(author: "me", created: "2026-12-20", gh: FakeGh.new) }
  assert_match(/Date/, error.message)
end

  def body(text) = JSON.generate("body" => text)

  def check_event(type, conclusion = "failure")
    JSON.generate("type" => type, "data" => { "api_url" => "https://api.github.com/x", "conclusion" => conclusion }) + "\n"
  end

  def test_wait_returns_the_event_by_name
    gh = FakeGh.new(check_event("com.github.pull_request.check_suite.status.changed.v1"))
    event = ClaudeRuby::Watch.new("o/r", 7, gh:).wait(:review, :checks, timeout: "30m")
    assert_equal ClaudeRuby::Watch::Event.new(:checks, "https://api.github.com/x", "failure"), event
  end

  def test_wait_listens_to_the_named_events_on_the_pull_request
    gh = FakeGh.new(check_event("com.github.pull_request.review.submitted.v1", nil))
    ClaudeRuby::Watch.new("o/r", 7, gh:).wait(:review, :checks, timeout: "30m")
    assert_equal [%w[event listen --resource https://github.com/o/r/pull/7 --event
                     com.github.pull_request.review.submitted.v1,com.github.pull_request.check_suite.status.changed.v1
                     --timeout 30m], nil], gh.calls.first
  end

  def test_wait_returns_nil_when_the_timeout_ends_it
    gh = FakeGh.new(ClaudeRuby::Gh::Error.new("timed out", status: 8))
    assert_nil ClaudeRuby::Watch.new("o/r", 7, gh:).wait(:state, timeout: "1m")
  end

  def test_wait_raises_other_gh_errors
    gh = FakeGh.new(ClaudeRuby::Gh::Error.new("not found", status: 1))
    assert_raises(ClaudeRuby::Gh::Error) { ClaudeRuby::Watch.new("o/r", 7, gh:).wait(:state, timeout: "1m") }
  end

  def test_wait_refuses_an_unknown_event_and_sends_nothing
    gh = FakeGh.new
    error = assert_raises(ArgumentError) { ClaudeRuby::Watch.new("o/r", 7, gh:).wait(:comment, timeout: "1m") }
    assert_match(/Unknown event :comment; known: review, state, head, conflict, checks/, error.message)
    assert_empty gh.calls
  end

  def wait_on(reply, timeout: "1m") = ClaudeRuby::Watch.new("o/r", 7, gh: FakeGh.new(reply)).wait(:state, timeout:)

  def test_wait_reports_output_that_is_not_an_event
    ["", "not json\n", "[1]\n"].each do |output|
      error = assert_raises(ClaudeRuby::Gh::Error) { wait_on(output) }
      assert_equal "gh event listen printed no event: #{output.strip.inspect}; update gh, or read the pull request instead.", error.message
    end
  end

  def test_wait_reports_an_event_type_it_does_not_know
    error = assert_raises(ClaudeRuby::Gh::Error) { wait_on(%({"type":"com.other"}\n)) }
    assert_equal %(gh sent the event type "com.other", which Watch does not know; name only the events to wait for, or update claude_rb.), error.message
  end

  def test_wait_reads_an_event_whose_data_is_null
    event = wait_on(%({"type":"com.github.pull_request.state.changed.v1","data":null}\n))
    assert_equal ClaudeRuby::Watch::Event.new(:state, nil, nil), event
  end

  def test_wait_passes_a_timeout_in_seconds
    gh = FakeGh.new(check_event("com.github.pull_request.state.changed.v1"))
    ClaudeRuby::Watch.new("o/r", 7, gh:).wait(:state, timeout: 30)
    assert_equal "30", gh.calls.first[0].last
  end

  def test_wait_refuses_a_timeout_of_another_type_and_sends_nothing
    gh = FakeGh.new
    assert_raises(ArgumentError) { ClaudeRuby::Watch.new("o/r", 7, gh:).wait(:state, timeout: nil) }
    assert_empty gh.calls
  end

  def test_gh_error_carries_the_exit_status
    gh = ClaudeRuby::Gh.new([RbConfig.ruby, "-e", "exit 8"])
    assert_equal 8, assert_raises(ClaudeRuby::Gh::Error) { gh.run("x") }.status
  end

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

  def post(body = "Body.") = ClaudeRuby::Draft::Post.new(title: "Proposal: one table", body: ClaudeRuby::Draft.new(body))

  def test_issue_reads_the_body_back_and_reports_labels_it_could_not_add
    gh = FakeGh.new("https://github.com/o/r/issues/42\n", body("Body.\n"), "", ClaudeRuby::Gh::Error.new("no permission"))
    filed = ClaudeRuby::Issue.file("o/r", post, labels: %w[docs P2], gh:)
    assert_equal [42, "https://github.com/o/r/issues/42", ["P2"]], [filed.number, filed.url, filed.missing_labels]
    assert_equal "Body.", gh.calls.first.last
    assert_equal %w[api repos/o/r/issues/42], gh.calls[1].first
  end

  def test_issue_raises_when_github_stored_another_body
    gh = FakeGh.new("https://github.com/o/r/issues/42\n", body("Body.\r\n"))
    assert_raises(ClaudeRuby::Gh::Error) { ClaudeRuby::Issue.file("o/r", post, gh:) }
  end

  def test_issue_checks_the_title
    bad = ClaudeRuby::Draft::Post.new(title: "TODO title", body: ClaudeRuby::Draft.new("Body."))
    assert_raises(ClaudeRuby::Draft::Error) { ClaudeRuby::Issue.file("o/r", bad, gh: FakeGh.new) }
  end

  def comment_reply(text) = JSON.generate("id" => 9, "html_url" => "https://github.com/o/r/issues/42#issuecomment-9", "body" => text)

  def test_issue_comment_sends_lf_and_returns_the_comment
    gh = FakeGh.new(comment_reply("Two more tests.\n"))
    comment = ClaudeRuby::Issue.comment("o/r", 42, ClaudeRuby::Draft.new("Two more tests.\r\n"), gh:)
    assert_equal [9, "https://github.com/o/r/issues/42#issuecomment-9"], [comment.id, comment.url]
    args, input = gh.calls.first
    assert_equal %w[api repos/o/r/issues/42/comments -X POST -F body=@-], args
    assert_equal "Two more tests.\n", input
  end

  def test_issue_comment_raises_when_github_stored_another_body
    gh = FakeGh.new(comment_reply("Two more tests.\r\n"))
    assert_raises(ClaudeRuby::Gh::Error) { ClaudeRuby::Issue.comment("o/r", 42, ClaudeRuby::Draft.new("Two more tests.\n"), gh:) }
  end

  def test_issue_comment_sends_nothing_for_a_draft_with_findings
    gh = FakeGh.new
    assert_raises(ClaudeRuby::Draft::Error) { ClaudeRuby::Issue.comment("o/r", 42, ClaudeRuby::Draft.new("Results: {{results}}"), gh:) }
    assert_empty gh.calls
  end

  # One item of the REST answer for an issue, which writes the state in lower case.
  def issue_found(number, title, state = "open") = { "number" => number, "title" => title, "state" => state, "html_url" => "https://github.com/o/r/issues/#{number}" }

  def test_issue_search_merges_the_terms_without_duplicates_in_number_order
    gh = FakeGh.new(JSON.generate("items" => [issue_found(9, "b", "closed"), issue_found(3, "a")]), JSON.generate("items" => [issue_found(3, "a"), issue_found(6, "c").merge("pull_request" => {})]))
    found = ClaudeRuby::Issue.search("o/r", ["Dispose", "read-only OR frozen"], gh:)
    assert_equal [[3, "OPEN"], [9, "CLOSED"]], found.map { |issue| [issue.number, issue.state] }, "each issue once, by number, and no pull request"
    assert_equal "https://github.com/o/r/issues/3", found.first.url
    assert_equal ["api", "-X", "GET", "search/issues", "-f", "q=( read-only OR frozen ) repo:o/r is:issue", "-f", "advanced_search=true", "-f", "per_page=100"],
                 gh.calls.last[0], "the whole call: its query and the limit of 100 results per term"
  end

  def test_issue_search_refuses_no_terms_and_sends_nothing
    gh = FakeGh.new
    assert_raises(ArgumentError) { ClaudeRuby::Issue.search("o/r", [], gh:) }
    assert_empty gh.calls
  end

  def test_issue_unfiled_keeps_the_posts_whose_title_was_not_filed
    pull_request = issue_found(6, "Second proposal").merge("pull_request" => { "merged_at" => nil })
    gh = FakeGh.new(JSON.generate([issue_found(5, "Proposal: one table"), pull_request]))
    other = ClaudeRuby::Draft::Post.new(title: "Second proposal", body: ClaudeRuby::Draft.new("Body."))
    unfiled = ClaudeRuby::Issue.unfiled("o/r", [post, other], author: "me", gh:)
    assert_equal ["Second proposal"], unfiled.map(&:title), "only drafts whose title no issue has; a pull request is no issue"
    assert_equal ["api", "-X", "GET", "--paginate", "repos/o/r/issues", "-f", "creator=me", "-f", "state=all", "-f", "per_page=100"],
                 gh.calls.first[0], "the whole call: all pages, and state=all, without which REST lists only open issues"
  end

  def test_pr_open_sends_lf_and_reads_the_body_back
    gh = FakeGh.new("https://github.com/o/r/pull/7\n", body("Fixes #6.\n"), body("Fixes #6.\n"))
    pr = ClaudeRuby::PR.open("o/r", base: "main", head: "me:topic", post: post("Fixes #6.\r\n"), gh:)
    assert_equal "Fixes #6.\n", pr.body
    args, input = gh.calls.first
    assert_equal %w[pr create --repo o/r --base main --head me:topic], args.first(8)
    assert_equal "Fixes #6.\n", input
    assert_respond_to pr, :number, "PR.open must return a PR that names the created pull request"
    assert_equal 7, pr.number
  end

  def test_pr_open_raises_when_github_stored_another_body
    gh = FakeGh.new("https://github.com/o/r/pull/7\n", body("Fixes #6.\r\n"))
    assert_raises(ClaudeRuby::Gh::Error) { ClaudeRuby::PR.open("o/r", base: "main", head: "me:topic", post: post("Fixes #6."), gh:) }
  end

  def test_draft_turns_crlf_into_lf
    assert_equal "a\nb\n", ClaudeRuby::Draft.new("a\r\nb\r\n").text
  end

  def test_fill_replaces_each_placeholder_literally
    draft = ClaudeRuby::Draft.new("Fixes #<issue>. See #<issue>.").fill("#<issue>", '#6580 \1', count: 2)
    assert_equal 'Fixes #6580 \1. See #6580 \1.', draft.text
  end

  def test_fill_needs_the_exact_count
    error = assert_raises(ClaudeRuby::Draft::Error) { ClaudeRuby::Draft.new("Fixes #<issue>.").fill("#<isue>", "#1") }
    assert_match(/expected 1 of "#<isue>" in the draft, found 0/, error.message)
  end

  def test_post_read_takes_the_title_from_the_first_line
    Dir.mktmpdir do |dir|
      { "# Heading" => "Heading", "Title: Labelled" => "Labelled", "Plain" => "Plain" }.each do |first, title|
        path = File.join(dir, "post.md")
        ClaudeRuby::Text.write(path, "#{first}\r\n\r\n\r\nBody line.\r\n")
        read = ClaudeRuby::Draft::Post.read(path)
        assert_equal [title, "Body line.\n"], [read.title, read.body.text]
      end
    end
  end

  def test_a_crlf_source_file_reaches_github_as_lf
    Dir.mktmpdir do |dir|
      path = File.join(dir, "pr.md")
      File.binwrite(path, "Title: docs: one table\r\n\r\nFixes #<issue>.\r\nSee #<issue>.\r\n")
      post = ClaudeRuby::Draft::Post.read(path)
      post = post.with(body: post.body.fill("#<issue>", "#6580", count: 2))
      gh = FakeGh.new("https://github.com/o/r/pull/7\n", body("Fixes #6580.\nSee #6580.\n"))
      ClaudeRuby::PR.open("o/r", base: "main", head: "me:topic", post:, gh:)
      args, input = gh.calls.first
      assert_equal ["docs: one table", "Fixes #6580.\nSee #6580.\n", 0], [args[args.index("--title") + 1], input, input.count("\r")]
    end
  end

  def test_gh_sends_its_input_with_lf
    count_cr = ClaudeRuby::Gh.new([RbConfig.ruby, "-e", "print STDIN.binmode.read.count(%Q(\\r))"])
    assert_equal "0", count_cr.run(input: "a\r\nb\n")
  end
end
