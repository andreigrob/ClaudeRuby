require_relative "lib/claude_rb/version"

Gem::Specification.new do |spec|
  spec.name = "claude_rb"
  spec.version = ClaudeRuby::VERSION
  spec.summary = "Safe text edits, Mermaid design checks, commit-message checks and GitHub drafts for coding agents."
  spec.description = "ClaudeRuby gives a coding agent safe file edits (exact anchors, unchanged newlines, all or nothing), " \
                     "a Mermaid class-diagram review (cycles, layers, duplicates, size limits), " \
                     "commit-message rules and a git hook, and GitHub drafts that are checked before gh sends them."
  spec.authors = ["andreigrob"]
  spec.license = "MIT"
  spec.homepage = "https://github.com/andreigrob/ClaudeRuby"
  spec.metadata = {
    "source_code_uri" => spec.homepage,
    "changelog_uri" => "#{spec.homepage}/blob/main/CHANGELOG.md",
    "rubygems_mfa_required" => "true"
  }
  spec.required_ruby_version = ">= 4.0"
  spec.files = Dir["lib/**/*.rb", "sig/**/*.rbs", "exe/*", "README.md", "CLAUDE_README.md", "CHANGELOG.md", "LICENSE"]
  spec.bindir = "exe"
  spec.executables = ["claude_rb"]
  spec.extra_rdoc_files = ["README.md", "CLAUDE_README.md"]

  # The libraries lib/ requires, at the versions it is tested with, not Ruby's default copies.
  spec.add_dependency "date", ">= 3.7"
  spec.add_dependency "digest", "~> 3.3"
  spec.add_dependency "fileutils", "~> 1.8", ">= 1.8.2"
  spec.add_dependency "json", "~> 3.3"
  spec.add_dependency "psych", "~> 5.5"
  spec.add_dependency "time", ">= 0.5"
  spec.add_dependency "tmpdir", ">= 0.3.2"
end
