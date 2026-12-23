require_relative "gh"
require_relative "draft"

module ClaudeRuby
  # Files an issue from a clean draft, and proves that GitHub stored the text as sent.
  module Issue
    # @rbs skip
    Filed = Data.define(:number, :url, :missing_labels)
    # @rbs skip
    Comment = Data.define(:id, :url)
    # @rbs skip
    Found = Data.define(:number, :title, :state, :url)

    # Creates the issue, reads its body back, then adds each label. Raises Gh::Error when the stored
    # body differs from the draft. A label that GitHub refuses (for example, without triage
    # permission) is returned in missing_labels, so the caller can report it.
    #: (String repo, Draft::Post post, ?labels: Array[String], ?gh: Gh) -> Filed
    def self.file(repo, post, labels: [], gh: Gh.new)
      Draft.new(post.title, rules: post.body.rules).clean!
      url = gh.run("issue", "create", "--repo", repo, "--title", post.title, "--body-file", "-", input: post.body.clean!.text).strip
      number = url[/\d+\z/].to_i
      stored = gh.json("api", "repos/#{repo}/issues/#{number}").fetch("body").to_s
      raise Gh::Error, "The body of #{url} differs from the draft as stored; read it there, and correct it." unless post.body.stored_as?(stored)

      Filed.new(number, url, labels.reject { |label| labeled?(gh, repo, number, label) })
    end

    # Posts a clean draft as a comment on an issue or pull request, then reads the stored body from the
    # reply. Raises Draft::Error for a draft with findings (nothing is sent), and Gh::Error when the
    # stored body differs from the draft. O(n) time in the body length.
    #: (String repo, Integer number, Draft draft, ?gh: Gh) -> Comment
    def self.comment(repo, number, draft, gh: Gh.new)
      posted = gh.json("api", "repos/#{repo}/issues/#{number}/comments", "-X", "POST", "-F", "body=@-", input: draft.clean!.text)
      raise Gh::Error, "The comment #{posted["html_url"]} differs from the draft as stored; read it there, and correct it." unless draft.stored_as?(posted.fetch("body").to_s)

      Comment.new(posted.fetch("id"), posted.fetch("html_url"))
    end

    # Lists the issues, open and closed, that match any of the search terms, each once, by number.
    # One gh call per term; O(k·m) time for k terms of at most m results.
    #: (String repo, Array[String] terms, ?gh: Gh) -> Array[Found]
    def self.search(repo, terms, gh: Gh.new)
      raise ArgumentError, "Give at least one search term." if terms.empty?

      found = terms.flat_map do |term|
        gh.json("issue", "list", "--repo", repo, "--state", "all", "--search", term, "--json", "number,title,state,url", "--limit", "100")
      end
      found.to_h { |item| [item["number"], item] }.values.sort_by { |item| item["number"] }.map do |item|
        Found.new(number: item["number"], title: item["title"], state: item["state"], url: item["url"])
      end
    end

    # Returns the posts whose title matches no issue that the author filed, open or closed.
    # One gh call; O(n + m) time for n posts and m filed issues (a Set of titles).
    #: (String repo, Array[Draft::Post] posts, author: String, ?gh: Gh) -> Array[Draft::Post]
    def self.unfiled(repo, posts, author:, gh: Gh.new)
      filed = gh.json("issue", "list", "--repo", repo, "--author", author, "--state", "all", "--json", "title", "--limit", "1000")
                .to_set { |item| item["title"] }
      posts.reject { |post| filed.include?(post.title) }
    end

    #: (Gh gh, String repo, Integer number, String label) -> bool
    def self.labeled?(gh, repo, number, label)
      gh.run("issue", "edit", number.to_s, "--repo", repo, "--add-label", label)
      true
    rescue Gh::Error
      false
    end
    private_class_method :labeled?
  end
end
