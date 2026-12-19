require "minitest/autorun"
require "open3"
require "rbconfig"
require "tmpdir"
require "claude_rb"

# Runs every ruby block of the "Using Ruby" section of CLAUDE_README.md, so the guide cannot drift from Ruby.
class ClaudeReadmeTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  LIBRARY = File.join(ROOT, "lib")
  SECTION = /^## Using Ruby\n(.*?)^## (?!#)/m
  RUBY_BLOCK = /^```ruby\n(.*?)^```\n/m
  FIXTURES = {
    "CHANGELOG.md" => "## 1.2.3\n\nText.\n\n## 1.2.2\n",
    "rules.md" => "- Types:\n  - build objects with constructors.\n",
    "data.json" => %({"items": [{"name": "a", "size": 2}]}\n),
    "config.yml" => "name: demo\n",
    "table.csv" => "name,count\na,2\nb,3\n",
    "events.jsonl" => %({"type": "tool_use"}\n{"type": "text"}\n{"type": "tool_use"}\n)
  }.freeze
  EXPECTED_OUTPUT = [
    "- Types:\n  - build objects with constructors;\n  - use a factory function when it implements a design pattern.\n",
    "a(b)\na\\(b\\)\n",
    "", "", "demo\n", "5\n", "2\n", "-2: --version\n+2: --verbose\n"
  ].freeze

  def examples
    section = ClaudeRuby::Text.read(File.join(ROOT, "CLAUDE_README.md"))[SECTION, 1]
    section.scan(RUBY_BLOCK).flatten
  end

  def run_example(code)
    Dir.mktmpdir do |dir|
      FIXTURES.each { |name, text| ClaudeRuby::Text.write(File.join(dir, name), text) }
      output, error, status = Open3.capture3({ "RUBYLIB" => LIBRARY }, RbConfig.ruby, "-e", code, chdir: dir)
      yield output, error, status, dir
    end
  end

  def test_every_example_runs_and_prints_its_result
    assert_equal EXPECTED_OUTPUT.size, examples.size, "Update EXPECTED_OUTPUT when an example is added or removed."
    examples.zip(EXPECTED_OUTPUT).each_with_index do |(code, expected), index|
      run_example(code) do |output, error, status|
        assert status.success?, "Example #{index + 1} failed:\n#{error}"
        assert_equal expected, output, "Example #{index + 1} printed something else."
      end
    end
  end

  def test_changelog_example_raises_the_patch_numbers
    run_example(examples.find { |code| code.include?("CHANGELOG.md") }) do |_output, _error, _status, dir|
      assert_equal "## 1.2.4\n\nText.\n\n## 1.2.3\n", ClaudeRuby::Text.read(File.join(dir, "CHANGELOG.md"))
    end
  end
end
