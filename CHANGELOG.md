# Changelog

## 0.1.1

- `Buffer` refuses an anchor that is not a String or Regexp, such as the `nil` that `text[/pattern/]` returns when nothing matches. It raises `ArgumentError` with the file name, instead of a `TypeError` from inside `String#scan`.

## 0.1.0

First release.

- `ClaudeRuby::Text` and `Buffer`: file edits with exact anchors, literal replacements, LF only, and all changes written at once or not at all.
- `ClaudeRuby::Uml`: renders Mermaid diagrams with the Mermaid CLI, and reviews class diagrams for dependency cycles, dependencies on a higher layer, methods declared by unrelated types, and size limits.
- `ClaudeRuby::Words` and `Commit`: text rules (first person, attribution lines, placeholders) and commit-message rules, with the `claude_rb commit-msg` git hook.
- `ClaudeRuby::Draft`, `PR`, `Issue` and `Gh`: GitHub drafts that are checked before `gh` sends them, pull request body updates that are read back, and review threads.
- `CLAUDE_README.md`: the guide for agents, tested against the code.
