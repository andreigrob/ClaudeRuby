require_relative "text"
require_relative "config"
require_relative "uml/errors"
require_relative "uml/mmdc"
require_relative "uml/diagram"
require_relative "uml/review"
require_relative "uml/labels"

# Facade: renders Mermaid diagrams with the Mermaid CLI to prove that they parse,
# and reviews class diagrams for dependency cycles and size limits.
module ClaudeRuby
  module Uml
    # A fence at the start of a line ends at the next backticks at the start of a line.
    FLUSH_FENCE = /^```mermaid[ \t]*\n(.*?)^```[ \t]*$/m #: Regexp
    # An indented fence, as under a list item, ends at the next line of backticks, however deep. Its body has no other
    # opening line, so a fence without an end hides no later diagram. The blanks are matched before the lookahead, because
    # Ruby has no linear search for a lookahead with a repeat in it.
    INDENTED_FENCE = /^([ \t]+)```mermaid[ \t]*\n((?:[ \t]*+(?!```mermaid).*\n)*?)[ \t]*```[ \t]*$/ #: Regexp

    # The diagram bodies of the ```mermaid fences in Markdown text. The indentation of a fence is removed from each line
    # that starts with it. Indented fences are searched only between the others: one pattern for both would search the
    # rest of the text again after each match. O(n) in the text length.
    #: (String text) -> Array[String]
    def self.blocks(text)
      text.split(FLUSH_FENCE, -1).each_slice(2).flat_map { |between, body| indented_blocks(between.to_s) + [body].compact }
    end

    #: (String text) -> Array[String]
    def self.indented_blocks(text)
      text.scan(INDENTED_FENCE).map { |indentation, body| body.to_s.gsub(/^#{indentation}/, "") }
    end
    private_class_method :indented_blocks

    # A .mmd file is one diagram; any other file holds diagrams in ```mermaid fences.
    #: (String path) -> Array[String]
    def self.diagrams(path)
      text = ClaudeRuby::Text.read(path)
      File.extname(path) == ".mmd" ? [text] : blocks(text)
    end

    # Renders every diagram of every path, and returns how many were checked.
    # Raises RenderError naming the file and the diagram number on the first one that does not render.
    #: (Array[String] paths, ?renderer: _Renderer) -> Integer
    def self.run(paths, renderer: Mmdc)
      each_diagram(paths) { |path, number, source| render(path, number, source, renderer) }
    end

    # Renders every diagram, then reviews every class diagram. Returns how many diagrams were checked.
    # Raises DesignError with every finding, by file and diagram number. `limits` (members, dependencies) wins
    # over the section `uml:` in the `.claude_rb.yml` of each file, which wins over Review::LIMITS.
    #: (Array[String] paths, ?renderer: _Renderer, ?limits: Hash[Symbol, Integer]) -> Integer
    def self.check(paths, renderer: Mmdc, limits: {})
      findings = [] #: Array[String]
      count = each_diagram(paths) do |path, number, source|
        render(path, number, source, renderer)
        findings.concat(review(source, limits: limits_for(path).merge(limits)).map { |finding| "#{path}, diagram #{number}: #{finding}" })
      end
      raise DesignError, findings.join("\n") unless findings.empty?

      count
    end

    # The findings of one diagram: labels that render as links, for every diagram, and the design
    # review, for class diagrams.
    #: (String source, ?limits: Hash[Symbol, Integer]) -> Array[String]
    def self.review(source, limits: {})
      labels = Labels.findings(source)
      return labels unless Diagram.class_diagram?(source)

      labels + Review.findings(Diagram.parse(source), limits)
    end

    #: (String path) -> Hash[Symbol, Integer]
    def self.limits_for(path) = Config.for(path, "uml").transform_keys(&:to_sym)
    private_class_method :limits_for

    #: (Array[String] paths) { (String, Integer, String) -> void } -> Integer
    def self.each_diagram(paths)
      paths.flatten.sum do |path|
        diagrams(path).each.with_index(1) { |source, number| yield path, number, source }.size
      end
    end
    private_class_method :each_diagram

    #: (String path, Integer number, String source, _Renderer renderer) -> void
    def self.render(path, number, source, renderer)
      renderer.render(source)
    rescue RenderError => e
      raise RenderError, "#{path}, diagram #{number}: #{e.message}"
    end
    private_class_method :render
  end
end
