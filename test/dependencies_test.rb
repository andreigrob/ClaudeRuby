require "minitest/autorun"
require "set"
require "claude_rb"

# The gemspec declares every gem that lib/ and exe/ require, and each loads at its declared version.
class DependenciesTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__) #: String
  SPEC = Gem::Specification.load(File.join(ROOT, "claude_rb.gemspec")) #: Gem::Specification
  REQUIRE = /^\s*require "([a-z_]+)"/ #: Regexp
  # The gem behind a feature whose name differs from it.
  GEM_OF_FEATURE = { "yaml" => "psych" }.freeze #: Hash[String, String]
  FEATURE_OF_GEM = GEM_OF_FEATURE.invert.freeze #: Hash[String, String]

  # The gems the code requires, by name: O(n) in the size of the source files.
  # @rbs return: Set[String]
  def required_gems
    Dir[File.join(ROOT, "{lib/**/*.rb,exe/*}")]
      .flat_map { |path| ClaudeRuby::Text.read(path).scan(REQUIRE).flatten }
      .map { |feature| GEM_OF_FEATURE.fetch(feature, feature) }
      .reject { |name| name == SPEC.name }
      .to_set
  end

  def test_gemspec_declares_every_required_gem
    assert_equal required_gems, SPEC.runtime_dependencies.map(&:name).to_set,
                 "the gemspec declares exactly the gems that lib/ and exe/ require"
  end

  def test_each_dependency_loads_the_declared_version
    SPEC.runtime_dependencies.each do |dependency|
      require FEATURE_OF_GEM.fetch(dependency.name, dependency.name)
      loaded = Gem.loaded_specs.fetch(dependency.name)
      assert dependency.requirement.satisfied_by?(loaded.version),
             "#{dependency.name} loads the declared version, not the default gem: #{loaded.version} for #{dependency.requirement}"
    end
  end
end
