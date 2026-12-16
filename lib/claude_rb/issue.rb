require_relative "gh"
require_relative "draft"

module ClaudeRuby
  # Files an issue from a clean draft.
  module Issue
    Filed = Data.define(:number, :url, :missing_labels)

    # Creates the issue, then adds each label. A label that GitHub refuses (for example, without
    # triage permission) is returned in missing_labels, so the caller can report it.
    def self.file(repo, title, draft, labels: [], gh: Gh.new)
      Draft.new(title, rules: draft.rules).clean!
      url = gh.run("issue", "create", "--repo", repo, "--title", title, "--body-file", "-", input: draft.clean!.text).strip
      number = url[/\d+\z/].to_i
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
