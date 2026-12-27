require "minitest/autorun"
require "tmpdir"
require "claude_rb"

# The settings file: which one counts, which settings exist, and what a wrong one reports.
class ConfigTest < Minitest::Test
  Config = ClaudeRuby::Config
  GUIDE = ClaudeRuby::Text.read(File.expand_path("../CLAUDE_README.md", __dir__))[/^## Settings\n.*?(?=^## )/m].to_s
  DEFAULTS = {
    "commit" => { "rules" => ClaudeRuby::Commit::DEFAULT_RULES, "types" => [], "subject_limit" => ClaudeRuby::Commit::SUBJECT_LIMIT },
    "draft" => { "rules" => ClaudeRuby::Words::RULES.keys },
    "push" => { "base" => nil, "checks" => ClaudeRuby::Push::DEFAULT_CHECKS, "reviewers" => [], "review_folder" => nil },
    "sync" => { "message" => ClaudeRuby::Sync::DEFAULT_MESSAGE, "checks" => ClaudeRuby::Sync::DEFAULT_CHECKS, "remote" => Config::REMOTE_MODES.first },
    "text" => { "crlf" => Config::CRLF_MODES.first, "lock_timeout" => ClaudeRuby::FileLock::TIMEOUT },
    "uml" => ClaudeRuby::Uml::Review::LIMITS.transform_keys(&:to_s)
  }.freeze

  def setup
    @dir = Dir.mktmpdir
    @sub = File.join(@dir, "a", "b")
    FileUtils.mkdir_p(@sub)
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def settings(text, folder = @dir)
    File.join(folder, Config::FILE).tap { |path| ClaudeRuby::Text.write(path, text) }
  end

  def assert_refused(text, *parts)
    path = settings(text)
    error = assert_raises(ArgumentError, "must be refused: #{text}") { Config.for(@dir, "uml") }
    [path, *parts].each { |part| assert_includes error.message, part }
  end

  def test_without_a_file_there_are_no_settings
    assert_empty Config.for(File.join(@sub, "new.txt"), "uml")
  end

  def test_the_nearest_file_upwards_counts
    settings("uml:\n  members: 9\n")
    assert_equal({ "members" => 9 }, Config.for(File.join(@sub, "new.txt"), "uml"))
    settings("commit:\n  subject_limit: 50\n", File.dirname(@sub))
    assert_empty Config.for(@sub, "uml"), "the nearest file counts alone"
  end

  def test_an_unknown_section_or_setting_is_named_with_the_known_ones
    assert_refused("umll:\n  members: 9\n", "Unknown section umll", "commit, draft, push, sync, text, uml")
    assert_refused("uml:\n  member: 9\n", "Unknown setting member", "members, dependencies")
  end

  def test_a_value_of_another_kind_is_named_with_the_kind
    assert_refused("uml:\n  members: many\n", "`uml: members` must be a whole number above 0", '"many"')
    assert_refused("uml:\n  members: 0\n", "a whole number above 0")
    path = settings("text:\n  crlf: convert\n")
    error = assert_raises(ArgumentError) { Config.section(path, "text") }
    assert_includes error.message, "`text: crlf` must be refuse or keep"
    path = settings("commit:\n  rules: length\n")
    assert_includes assert_raises(ArgumentError) { Config.section(path, "commit") }.message, "a list of names"
  end

  def test_the_guide_lists_every_setting_with_its_default
    rows = GUIDE.scan(/^\| `(\w+): (\w+)` \| ([^|]*) \|/)
    expected = Config::SETTINGS.flat_map do |section, settings|
      settings.keys.map { |setting| [section, setting, Array(DEFAULTS.fetch(section).fetch(setting)).then { |names| names.empty? ? "none" : names.map { |name| "`#{name}`" }.join(", ") }] }
    end
    assert_equal expected, rows
  end

  def test_the_example_of_the_guide_is_valid_and_shows_every_section
    path = settings(GUIDE[/```yaml\n(.*?)```/m, 1].to_s)
    Config::SETTINGS.each_key { |name| refute_empty Config.section(path, name), name }
  end
end
