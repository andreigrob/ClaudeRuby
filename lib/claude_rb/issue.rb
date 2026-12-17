require_relative "gh"
require_relative "draft"

module ClaudeRuby
  # Files an issue from a clean draft, and proves that GitHub stored the text as sent.
  module Issue
    Filed = Data.define(:number, :url, :missing_labels)

    # Creates the issue, reads its body back, then adds each label. Raises Gh::Error when the stored
    # body differs from the draft. A label that GitHub refuses (for example, without triage
    # permission) is returned in missing_labels, so the caller can report it.
    def self.file(repo, post, labels: [], gh: Gh.new)
      Draft.new(post.title, rules: post.body.rules).clean!
      url = gh.run("issue", "create", "--repo", repo, "--title", post.title, "--body-file", "-", input: post.body.clean!.text).strip
      number = url[/\d+\z/].to_i
      stored = gh.json("api", "repos/#{repo}/issues/#{number}").fetch("body").to_s
      raise Gh::Error, "The body of #{url} differs from the draft as stored." unless post.body.stored_as?(stored)

      Filed.new(number, url, labels.reject { |label| labeled?(gh, repo, number, label) })
    end

    def self.labeled?(gh, repo, number, label)
      gh.run("issue", "edit", number.to_s, "--repo", repo, "--add-label", label)
      true
    rescue Gh::Error
      false
    end
    private_class_method :labeled?
  end
end
