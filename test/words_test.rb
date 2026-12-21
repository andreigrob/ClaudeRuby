require "minitest/autorun"
require "claude_rb"

class WordsTest < Minitest::Test
  def findings(text, rules: ClaudeRuby::Words::RULES.keys)
    ClaudeRuby::Words.findings(text, rules:).map { |finding| [finding.rule, finding.line, finding.excerpt] }
  end

  def test_finds_first_person_words_by_line
    assert_equal [[:first_person, 1, "I"], [:first_person, 3, "our"]], findings("I fixed it.\nThe fix works.\nSee our notes.")
  end

  def test_ignores_code_spans_and_fenced_blocks
    assert_empty findings("Set `I` and `we` here.\n```ruby\nwe = I + my\n```\n")
  end

  def test_reads_i_slash_o_as_a_term
    assert_empty findings("The I/O layer stays.")
  end

  def test_finds_attribution_lines
    assert_equal [[:attribution, 3, "Co-Authored-By:"]], findings("fix: x\n\nCo-Authored-By: Someone <a@b.c>")
  end

ATTRIBUTION_LINES = [
  "Assisted-by: Claude",
  "Generated-By: a tool",
  "AI-Assisted: yes",
  "  co-authored-by: Someone <a@b.c>",
  "Made with Claude",
  "Written using Claude Code",
  "Reviewed by Someone <noreply@anthropic.com>",
].freeze

def test_finds_every_form_of_attribution
  ATTRIBUTION_LINES.each do |line|
    assert_equal [:attribution], findings(line).map(&:first), "an attribution line must be found: #{line}"
  end
end

def test_keeps_sign_off_and_plain_mentions
  assert_empty findings("Signed-off-by: Someone <a@b.c>\n\nThe Claude API returns JSON.")
end

  def test_finds_placeholders
    assert_equal [[:placeholder, 1, "#FOLLOWUP"]], findings("Follow-up: #FOLLOWUP")
    assert_equal [[:placeholder, 1, "{{core-tests}}"]], findings("Results: {{core-tests}}")
    assert_empty findings("A map: `{{key}}`, and a block { x }.\n```\n{{value}}\n```")
  end

  def test_checks_only_the_named_rules
    assert_empty findings("I left a TODO.", rules: [])
    assert_equal [[:placeholder, 1, "TODO"]], findings("I left a TODO.", rules: [:placeholder])
  end
end
