require "minitest/autorun"
require "claude_rb"

# Every method in lib/ has a signature, and the API reference in both READMEs is generated from them.
class TypesTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__) #: String
  DEF = /^\s*def (self\.)?([\w!?]+)/ #: Regexp
  TYPE_LINE = /^\s*(#: |# @rbs )/ #: Regexp

  # Each def with the line above it: O(n) in the size of lib/.
  #: () -> Array[[String, String, String]]
  def defs_with_line_above
    Dir[File.join(ROOT, "lib/**/*.rb")].flat_map do |path|
      lines = ClaudeRuby::Text.read(path).lines
      lines.each_index.select { |i| lines[i].match?(DEF) }.map { |i| [path, lines[i], i.zero? ? "" : lines[i - 1]] }
    end
  end

  def test_every_method_has_a_signature
    unsigned = defs_with_line_above.reject { |_, _, above| above.match?(TYPE_LINE) }
    assert_empty unsigned.map { |path, line, _| "#{File.basename(path)}: #{line.strip}" },
                 "every def in lib/ has a #: signature on the line above it"
  end

  def test_readme_regions_are_current
    generated = ClaudeRuby::Signatures.markdown(ClaudeRuby::Signatures.scan(ROOT))
    %w[README.md CLAUDE_README.md].each do |name|
      region = ClaudeRuby::Text.read(File.join(ROOT, name))[ClaudeRuby::Signatures::REGION]
      assert region == generated, "the API reference in #{name} matches the signatures in lib/; run rake docs"
    end
  end
end
