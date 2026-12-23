require "minitest/autorun"
require "claude_rb"

class SecretsTest < Minitest::Test
  # One sample per rule, built from parts so that no scanner takes this file for a leak.
  SAMPLES = {
    github_token: "ghp_#{'a1' * 18}",
    anthropic_key: "sk-ant-#{'a1' * 12}",
    aws_key: "AKIA#{'A1' * 8}",
    google_key: "AIza#{'a' * 35}",
    slack_token: "xoxb-#{'1' * 12}",
    rubygems_key: "rubygems_#{'a1' * 24}",
    json_web_token: ["eyJ#{'a' * 12}", "eyJ#{'b' * 12}", "c" * 12].join("."),
    private_key: "-----BEGIN RSA #{'PRIVATE'} KEY-----",
    url_password: "https://user:#{'x' * 6}@host.example",
    password: "password=#{'Abc'}12345"
  }.freeze

  def rules(text) = ClaudeRuby::Secrets.findings(text).map(&:rule)

  def test_every_rule_has_a_sample
    assert_equal ClaudeRuby::Secrets::RULES.keys, SAMPLES.keys
  end

  SAMPLES.each do |rule, sample|
    define_method(:"test_finds_#{rule}") { assert_equal [rule], rules("text #{sample} text\n") }
  end

  def test_names_the_line_also_in_a_code_block
    finding = ClaudeRuby::Secrets.findings("```\nx\n#{SAMPLES[:aws_key]}\n```\n").first
    assert_equal 3, finding.line
  end

  def test_a_finding_does_not_hold_the_value
    refute_includes ClaudeRuby::Secrets.findings(SAMPLES[:github_token]).inspect, SAMPLES[:github_token]
  end

  def test_passes_prose_and_placeholders
    text = <<~'TEXT'
      The password: required, at least 12 characters.
      curl -d password=<password1> -d secret=$SECRET1234 -d api_key={{key12345}}
      https://host.example:8080/path
    TEXT
    assert_empty rules(text)
  end
end
