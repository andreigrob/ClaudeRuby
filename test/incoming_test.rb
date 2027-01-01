require "minitest/autorun"
require "claude_rb"

# The rule alone; sync_merge_test.rb shows what a refused change does to a folder.
class IncomingTest < Minitest::Test
  FILE = "100644"

  def allow?(path, *entries, mode: FILE) = ClaudeRuby::Incoming.new(entries).allow?(mode, path)

  def test_only_what_is_below_a_folder_is_allowed
    ["items/x.md", "items/a/b/x.md", "in/box/x"].each { |path| assert allow?(path, "items", "in/box"), path }
    ["items", "items.md", "items-2/x", "Items/x", "a/items/x", "in/x", "in/box2/x"].each { |path| refute allow?(path, "items", "in/box"), path }
  end

  def test_a_refused_name_counts_at_every_depth_in_any_letter_case_and_as_a_whole
    entries = ["items", "!RULES.md", "!.tool"]
    ["items/RULES.md", "items/a/rules.MD", "items/RULES.md/x", "items/.Tool/a/x"].each { |path| refute allow?(path, *entries), path }
    ["items/RULES.md.txt", "items/MY-RULES.md", "items/tool/x", "items/.tools"].each { |path| assert allow?(path, *entries), path }
  end

  def test_a_name_that_a_system_can_read_as_another_is_refused
    names = ["RULES~1.MD", "a~2/x", "../RULES.md", "./x", "RULES.md.", "RULES.md ", "a /x", "a\rb", "a\\b", "RULES.md:x", "RU\u200DLES.md"]
    names.each { |name| refute allow?("items/#{name}", "items"), name.inspect }
    ["~x", "a~", "a~b.md", ".x", "..x", "a b.md", "Gr\u00FC\u00DFe.md", "[a] (b), c+d=e#1.md"].each { |name| assert allow?("items/#{name}", "items"), name.inspect }
  end

  def test_only_plain_files_and_deletions_are_allowed
    { "100755" => true, "000000" => true, "120000" => false, "160000" => false }.each { |mode, allowed| assert_equal allowed, allow?("items/x", "items", mode:), mode }
  end

  def test_a_path_that_is_not_utf_8_is_refused
    ["items/\xFF", "items/rul\xFFes.md"].each { |path| refute allow?(path, "items", "!rules.md"), path.inspect }
  end

  def test_a_refused_name_counts_in_each_form_of_its_accents
    names = ["caf\u00E9.md", "cafe\u0301.md", "CAF\u00C9.md", "CAFE\u0301.md"]
    names.product(names) { |refused, name| refute allow?("items/#{name}", "items", "!#{refused}"), [refused, name].inspect }
    assert allow?("items/cafe.md", "items", "!caf\u00E9.md")
  end

  def test_an_entry_of_another_form_is_refused
    ["", ".", "..", "/items", "items/", "items//x", "items/../a", "items/.", "items\\x", "items ", "items~1", "!", "!x.", "!a/b", "!.."].each do |entry|
      assert_includes assert_raises(ArgumentError, entry) { ClaudeRuby::Incoming.new(["ok", entry]) }.message, entry.inspect
    end
    [".hidden", "..a/b", "a b", "!.tool"].each { |entry| assert ClaudeRuby::Incoming.new(["ok", entry]) }
    assert_includes assert_raises(ArgumentError) { ClaudeRuby::Incoming.new(["!RULES.md"]) }.message, "beside !RULES.md"
  end
end
