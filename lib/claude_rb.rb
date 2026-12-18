# ClaudeRuby: safe text edits, Mermaid design checks, commit-message checks and GitHub drafts.
# `require "claude_rb"` loads every part; `require "claude_rb/text"` (or uml, commit, pr, issue, watch) loads one.
require_relative "claude_rb/version"
require_relative "claude_rb/text"
require_relative "claude_rb/uml"
require_relative "claude_rb/words"
require_relative "claude_rb/commit"
require_relative "claude_rb/gh"
require_relative "claude_rb/draft"
require_relative "claude_rb/pr"
require_relative "claude_rb/issue"
require_relative "claude_rb/watch"
