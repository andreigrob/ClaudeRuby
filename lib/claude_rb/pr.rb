require "date"
require_relative "gh"
require_relative "draft"

module ClaudeRuby
  # A pull request: its body and its review threads. Nothing is sent before `update`, `reply` or `resolve`.
  class PR
    # @rbs skip
    Thread = Data.define(:id, :path, :line, :body, :resolved)
    # @rbs skip
    Preview = Data.define(:text, :removed, :added)
    # @rbs skip
    Found = Data.define(:repo, :number, :title, :state, :url)

    THREADS = <<~GRAPHQL #: String
      query($owner: String!, $name: String!, $number: Int!) {
        repository(owner: $owner, name: $name) {
          pullRequest(number: $number) {
            reviewThreads(first: 100) {
              nodes { id isResolved path line comments(first: 1) { nodes { body } } }
            }
          }
        }
      }
    GRAPHQL
    REPLY = "mutation($id: ID!, $body: String!) { addPullRequestReviewThreadReply(input: {pullRequestReviewThreadId: $id, body: $body}) { comment { id } } }" #: String
    RESOLVE = "mutation($id: ID!) { resolveReviewThread(input: {threadId: $id}) { thread { isResolved } } }" #: String

    attr_reader :repo #: String
    attr_reader :number #: Integer

    # Opens a pull request from head into base with a clean post, reads the body back, and returns the PR.
    # Raises Gh::Error when GitHub stored a different body.
    #: (String repo, base: String, head: String, post: Draft::Post, ?gh: Gh) -> PR
    def self.open(repo, base:, head:, post:, gh: Gh.new)
      Draft.new(post.title, rules: post.body.rules).clean!
      url = gh.run("pr", "create", "--repo", repo, "--base", base, "--head", head, "--title", post.title, "--body-file", "-",
                   input: post.body.clean!.text).strip
      pr = new(repo, url[/\d+\z/].to_i, gh:)
      raise Gh::Error, "The body of #{url} differs from the draft as stored; read it there, and send the draft again with `update`." unless post.body.stored_as?(pr.body)

      pr
    end

    # The pull requests that `author` created on the UTC day `created` (a Date), oldest first.
    # One REST search, of its first 100 results; GitHub search reads the date in UTC. O(n log n) for n results.
    # REST, not `gh search prs`: that one also asks through GraphQL, which some hosts and sessions refuse.
    #: (author: String, created: Date, ?gh: Gh) -> Array[Found]
    def self.search(author:, created:, gh: Gh.new)
      raise ArgumentError, "created must be a Date, not #{created.class}." unless created.is_a?(Date)

      found = gh.json("api", "-X", "GET", "search/issues", "-f", "q=is:pr author:#{author} created:#{created.iso8601}",
                      "-f", "per_page=100").fetch("items")
      # REST calls a merged pull request closed and gives the time of the merge; Found keeps the merged of gh search prs.
      found.sort_by { |item| item["created_at"] }.map do |item|
        Found.new(repo: item["repository_url"].split("/").last(2).join("/"), number: item["number"], title: item["title"],
                  state: item.dig("pull_request", "merged_at") ? "merged" : item["state"], url: item["html_url"])
      end
    end

    #: (String repo, Integer number, ?gh: Gh) -> void
    def initialize(repo, number, gh: Gh.new)
      @repo = repo
      @number = number
      @gh = gh
    end

    #: () -> String
    def body = @gh.json("api", path).fetch("body").to_s

    # The full new text, and the lines it removes from and adds to the live body. O(n) time in lines.
    #: (Draft draft) -> Preview
    def preview(draft)
      old, new = body.lines(chomp: true), draft.text.lines(chomp: true)
      Preview.new(draft.text, old - new, new - old)
    end

    # Sends a clean draft as the body, reads the body back, and raises Gh::Error if it differs.
    #: (Draft draft) -> String
    def update(draft)
      @gh.run("api", path, "-X", "PATCH", "-F", "body=@-", input: draft.clean!.text)
      sent = body
      raise Gh::Error, "The body of #{@repo}##{@number} differs from the draft after the update; read it on GitHub before another update." unless draft.stored_as?(sent)

      sent
    end

    #: () -> Array[Thread]
    def threads
      data = @gh.json("api", "graphql", "-f", "query=#{THREADS}", "-f", "owner=#{owner}", "-f", "name=#{name}", "-F", "number=#{@number}")
      data.dig("data", "repository", "pullRequest", "reviewThreads", "nodes").map do |node|
        Thread.new(node["id"], node["path"], node["line"], node.dig("comments", "nodes", 0, "body").to_s, node["isResolved"])
      end
    end

    #: (Thread thread, Draft draft) -> String
    def reply(thread, draft)
      @gh.run("api", "graphql", "-f", "query=#{REPLY}", "-f", "id=#{thread.id}", "-f", "body=#{draft.clean!.text}")
    end

    #: (Thread thread) -> String
    def resolve(thread)
      @gh.run("api", "graphql", "-f", "query=#{RESOLVE}", "-f", "id=#{thread.id}")
    end

    private

    #: () -> String
    def path = "repos/#{@repo}/pulls/#{@number}"
    #: () -> String?
    def owner = @repo.split("/").first
    #: () -> String?
    def name = @repo.split("/").last
  end
end
