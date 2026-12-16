# ClaudeRuby

Ruby helpers for coding agents such as Claude Code: safe file edits, Mermaid design checks, commit-message checks, and GitHub drafts that are checked before they are sent.

```sh
gem install claude_rb
```

The gem is `claude_rb`, the module is `ClaudeRuby`. (The name `claude_ruby` is too close to the existing `claude-ruby` gem, which is not related.)

```ruby
require "claude_rb"

ClaudeRuby::Text.edit("CHANGELOG.md") { |file| file.replace("## Unreleased", "## 1.0.0") }
puts ClaudeRuby::Uml.check(["docs/design.md"])     # renders and reviews every Mermaid diagram
puts ClaudeRuby::Draft.read("pr-body.md").findings # first person, attribution lines, placeholders
```

| Part | What it does |
|---|---|
| `Text`, `Buffer` | Edits a file with exact anchors and literal replacements, writes LF only, and writes all changes at once or none. |
| `Uml` | Renders Mermaid diagrams with the Mermaid CLI, and reviews class diagrams: cycles, layers, duplicate methods, size limits. |
| `Words`, `Commit` | Text rules and commit-message rules, with the `claude_rb commit-msg` git hook. |
| `Draft`, `PR`, `Issue`, `Gh` | Checks GitHub text before `gh` sends it, reads pull request bodies back, and handles review threads. |

The full guide for agents, with every rule and example, is [CLAUDE_README.md](CLAUDE_README.md). Load it into an agent's instructions; in Claude Code, add `@path/to/CLAUDE_README.md` to `CLAUDE.md`.

Requirements: Ruby 4.0 or later; the `gh` CLI for the GitHub classes; the Mermaid CLI (`npm install -g @mermaid-js/mermaid-cli`) for `Uml`.

[Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [MIT License](LICENSE)
