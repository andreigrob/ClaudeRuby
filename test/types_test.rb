require "minitest/autorun"
require "claude_rb"

# Every method in lib/ has a signature, and the guide's signatures are the ones in lib/.
class TypesTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__) #: String
  GUIDE = ClaudeRuby::Text.read(File.join(ROOT, "CLAUDE_README.md")) #: String
  SIGNATURES = GUIDE[/^## Types\n.*?^```rbs\n(.*?)^```\n/m, 1].to_s #: String
  SIGNATURE = /^(\w+)\.(\S+): (.*)$/ #: Regexp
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

  def test_the_guide_lists_signatures
    refute_empty SIGNATURES.scan(SIGNATURE), "the Types section of the guide lists signatures in an rbs block"
  end

  def test_each_guide_signature_is_the_one_in_lib
    SIGNATURES.scan(SIGNATURE).each do |owner, name, type|
      source = ClaudeRuby::Text.read(File.join(ROOT, "lib", "claude_rb", "#{owner.downcase}.rb"))
      above_method = /^ *#: #{Regexp.escape(type)}\n *def self\.#{Regexp.escape(name)}[(\s]/
      assert source.match?(above_method), "the guide's signature of #{owner}.#{name} is the one above its method in lib/"
    end
  end
end
