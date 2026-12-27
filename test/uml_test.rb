require "minitest/autorun"
require "tmpdir"
require "claude_rb"

class UmlTest < Minitest::Test
  # Stands in for mmdc, so most tests need no browser: a diagram that contains BROKEN fails.
  module FakeRenderer
    def self.render(source)
      raise ClaudeRuby::Uml::RenderError, "Parse error" if source.include?("BROKEN")
    end
  end

  VALID_CLASS = "classDiagram\n  Shape <|-- Circle\n"
  VALID_SEQUENCE = "sequenceDiagram\n  Client->>Server: request\n"
  BROKEN_SEQUENCE = "sequenceDiagram\n  A -x-x-> B: hi\n"

  def setup
    @dir = Dir.mktmpdir
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def file(name, text)
    path = File.join(@dir, name)
    ClaudeRuby::Text.write(path, text)
    path
  end

  def markdown(*diagrams)
    "# Design\n\n" + diagrams.map { |d| "```mermaid\n#{d}```\n\nText.\n\n" }.join
  end

  WIDE = "classDiagram\n  class A {\n#{(1..8).map { |n| "    +m#{n}()\n" }.join}  }\n#{(1..5).map { |n| "  A ..> B#{n}\n" }.join}"

  def limit_findings(**options)
    ClaudeRuby::Uml.check([file("wide.mmd", WIDE)], renderer: FakeRenderer, **options)
    []
  rescue ClaudeRuby::Uml::DesignError => error
    error.message.scan(/limit \d+/)
  end

  def test_limits_come_from_the_defaults_the_settings_or_the_argument
    assert_equal ["limit 7", "limit 4"], limit_findings
    file(".claude_rb.yml", "uml:\n  members: 8\n")
    assert_equal ["limit 4"], limit_findings
    file(".claude_rb.yml", "uml:\n  members: 8\n  dependencies: 5\n")
    assert_empty limit_findings
    assert_equal ["limit 6"], limit_findings(limits: { members: 6 })
  end

  def test_an_unknown_limit_is_refused
    error = assert_raises(ArgumentError) { limit_findings(limits: { types: 3 }) }
    assert_equal "Unknown diagram limit types; use one of members, dependencies.", error.message
  end

  def test_blocks_finds_none_in_plain_text
    assert_empty ClaudeRuby::Uml.blocks("# Title\n\n```ruby\nputs 1\n```\n")
  end

  def test_blocks_returns_each_mermaid_body_and_ignores_other_fences
    text = markdown(VALID_CLASS, VALID_SEQUENCE) + "```ruby\nputs 1\n```\n"
    assert_equal [VALID_CLASS, VALID_SEQUENCE], ClaudeRuby::Uml.blocks(text)
  end

  def test_blocks_removes_the_indentation_of_the_fence_and_keeps_the_rest
    ["   ", "      ", "\t"].each do |indentation|
      text = "1. Shapes:\n\n#{markdown(VALID_CLASS, VALID_SEQUENCE).gsub(/^(?=.)/, indentation)}"
      assert_equal [VALID_CLASS, VALID_SEQUENCE], ClaudeRuby::Uml.blocks(text), indentation.inspect
    end
  end

  def test_blocks_finds_indented_and_other_fences_in_order
    text = "- A:\n  ```mermaid\n  graph TD\n  ```\n\n```mermaid\n#{VALID_CLASS}```\n"
    assert_equal ["graph TD\n", VALID_CLASS], ClaudeRuby::Uml.blocks(text)
  end

  def test_blocks_keeps_lines_without_the_indentation_of_the_fence
    assert_equal ["graph TD\n\n  A --> B\n  B --> C\n"], ClaudeRuby::Uml.blocks("    ```mermaid\n    graph TD\n\n  A --> B\n      B --> C\n    ```\n")
    assert_equal ["\tmindmap\n\t\troot\n"], ClaudeRuby::Uml.blocks("    ```mermaid\n\tmindmap\n\t\troot\n    ```\n")
  end

  def test_blocks_ends_an_indented_fence_at_the_next_backticks
    ["", " ", "     ", "\t"].each do |indentation|
      assert_equal ["graph TD\n", VALID_CLASS], ClaudeRuby::Uml.blocks("  ```mermaid\n  graph TD\n#{indentation}```\n\n#{markdown(VALID_CLASS)}"), indentation.inspect
    end
  end

  def test_blocks_keeps_indented_backticks_in_a_fence_at_the_start_of_a_line
    assert_equal ["graph TD\n  ```\n  ```mermaid\n"], ClaudeRuby::Uml.blocks("```mermaid\ngraph TD\n  ```\n  ```mermaid\n```\n")
  end

  def test_blocks_finds_the_diagram_after_an_indented_fence_without_an_end
    ["", "  "].each do |indentation|
      text = "- A:\n\n  ```mermaid\n  graph TD\n\n#{markdown(VALID_CLASS).gsub(/^(?=.)/, indentation)}"
      assert_equal [VALID_CLASS], ClaudeRuby::Uml.blocks(text), indentation.inspect
    end
  end

  def test_blocks_accepts_blanks_after_the_backticks_and_no_final_newline
    ["  ```mermaid \t\n  A\n  ```\n", "  ```mermaid\n  A\n  ``` \t\n", "  ```mermaid\n  A\n  ```"].each do |text|
      assert_equal ["A\n"], ClaudeRuby::Uml.blocks(text), text.inspect
    end
  end

  def test_blocks_keeps_an_empty_diagram_at_the_end
    assert_equal [""], ClaudeRuby::Uml.blocks("```mermaid\n```")
  end

  def test_each_pattern_for_fences_searches_in_linear_time
    [ClaudeRuby::Uml::FLUSH_FENCE, ClaudeRuby::Uml::INDENTED_FENCE].each { |pattern| assert Regexp.linear_time?(pattern), pattern.inspect }
  end

  # Quadratic time takes more than ten seconds here, and linear time less than one.
  def test_blocks_takes_linear_time_for_open_fences_between_indented_ones
    text = "```mermaid\nA\n  ```mermaid\n  B\n  ```\n" * 8000
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    assert_equal 8000, ClaudeRuby::Uml.blocks(text).size
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - start, :<, 5
  end

  def test_check_reviews_an_indented_class_diagram
    path = file("a.md", "- Shapes:\n\n#{"```mermaid\nclassDiagram\n  A ..> B\n  B ..> A\n```\n".gsub(/^/, "  ")}")
    error = assert_raises(ClaudeRuby::Uml::DesignError) { ClaudeRuby::Uml.check([path], renderer: FakeRenderer) }
    assert_match(/a\.md, diagram 1: .*cycle/, error.message)
  end

  def test_run_names_an_indented_diagram_that_fails
    path = file("a.md", "- Shapes:\n\n  ```mermaid\n  BROKEN\n  ```\n")
    error = assert_raises(ClaudeRuby::Uml::RenderError) { ClaudeRuby::Uml.run([path], renderer: FakeRenderer) }
    assert_match(/a\.md, diagram 1: Parse error/, error.message)
  end

  def test_mmd_file_is_one_diagram
    path = file("a.mmd", VALID_CLASS)
    assert_equal [VALID_CLASS], ClaudeRuby::Uml.diagrams(path)
  end

  def test_run_counts_the_diagrams_of_all_files
    paths = [file("a.md", markdown(VALID_CLASS, VALID_SEQUENCE)), file("b.mmd", VALID_CLASS)]
    assert_equal 3, ClaudeRuby::Uml.run(paths, renderer: FakeRenderer)
  end

  def test_run_names_the_file_and_diagram_that_fails
    path = file("a.md", markdown(VALID_CLASS, "BROKEN\n"))
    error = assert_raises(ClaudeRuby::Uml::RenderError) { ClaudeRuby::Uml.run([path], renderer: FakeRenderer) }
    assert_match(/a\.md, diagram 2: Parse error/, error.message)
  end

  def parse(source)
    ClaudeRuby::Uml::Diagram.parse(source)
  end

  def findings(source)
    ClaudeRuby::Uml.review(source)
  end

  def class_diagram(*lines)
    "classDiagram\n" + lines.map { |line| "  #{line}\n" }.join
  end

  def test_parse_reads_each_arrow_as_from_depends_on_to
    diagram = parse(class_diagram("A <|-- B", "C --|> D", "E <|.. F", "G ..|> H", "I *-- J", "K --* L",
                                  "M o-- N", "O --o P", "Q --> R", "S <-- T", "U ..> V", "W <.. X", "Y -- Z"))
    expected = [%w[B A inheritance], %w[C D inheritance], %w[F E realization], %w[G H realization],
                %w[I J composition], %w[L K composition], %w[M N aggregation], %w[P O aggregation],
                %w[Q R association], %w[T S association], %w[U V dependency], %w[X W dependency]]
    assert_equal expected, diagram.edges.map { |edge| [edge.from, edge.to, edge.kind.to_s] }
  end

  def test_parse_reads_cardinalities_labels_and_generic_names
    diagram = parse(class_diagram(%q(Order "1" *-- "many" Line~T~ : contains)))
    assert_equal [%w[Order Line composition]], diagram.edges.map { |edge| [edge.from, edge.to, edge.kind.to_s] }
  end

  def test_parse_counts_only_public_members
    diagram = parse(class_diagram("class A {", "  +run()", "  name String", "  -secret", "  #guarded", "  ~shared", "}", "A : +stop()"))
    assert_equal 3, diagram.members["A"].size
  end

  def test_review_finds_a_cycle_of_three_types
    assert_equal ["dependency cycle among A, B, C"], findings(class_diagram("A --> B", "B ..> C", "C *-- A"))
  end

  def test_review_finds_a_self_dependency
    assert_equal ["dependency cycle among A"], findings(class_diagram("A --> A"))
  end

  def test_review_accepts_inheritance_without_cycles
    assert_empty findings(class_diagram("Shape <|-- Circle", "Shape <|-- Square", "Circle ..> Point", "Square ..> Point"))
  end

  def test_review_accepts_many_types
    assert_empty findings(class_diagram(*(1..12).map { |number| "class T#{number}" }))
  end

  def test_review_limits_public_members
    source = class_diagram("class A {", *(1..8).map { |number| "+m#{number}()" }, "}")
    assert_equal ["A has 8 public members (limit 7)"], findings(source)
  end

  def test_review_limits_outgoing_dependencies
    source = class_diagram(*%w[B C D E F].map { |type| "A ..> #{type}" })
    assert_equal ["A depends on 5 types (limit 4)"], findings(source)
  end

  def test_review_does_not_count_inheritance_or_realization_as_dependencies
    source = class_diagram("Base <|-- A", "IOne <|.. A", "A ..> B", "A ..> C", "A ..> D", "A ..> E")
    assert_empty findings(source)
  end

  def test_allow_line_accepts_a_limit_but_not_a_cycle
    source = class_diagram("%% allow dependencies A: facade over five parts", *%w[B C D E F].map { |type| "A ..> #{type}" }, "F --> A")
    assert_equal ["dependency cycle among A, F"], findings(source)
  end

  LAYERS = ["%% layer Cli: Command", "%% layer Review: Rules, Report~T~", "%% layer Model: Diagram"].freeze

  def test_parse_reads_layers_in_order
    layers = parse(class_diagram(*LAYERS)).layers
    assert_equal [["Cli", ["Command"]], ["Review", %w[Rules Report]], ["Model", ["Diagram"]]], layers.map { [_1.name, _1.types] }
  end

  def test_review_finds_a_dependency_on_a_higher_layer
    expected = ["Diagram (layer Model) depends on Rules (layer Review), a higher layer"]
    assert_equal expected, findings(class_diagram(*LAYERS, "Diagram ..> Rules"))
  end

  def test_review_accepts_dependencies_downward_and_within_a_layer
    assert_empty findings(class_diagram(*LAYERS, "Command ..> Rules", "Rules --> Report", "Command ..> Diagram"))
  end

  def test_review_ignores_types_in_no_layer
    assert_empty findings(class_diagram(*LAYERS, "Diagram ..> Helper", "Helper ..> Command"))
  end

  def test_review_finds_a_type_in_two_layers
    assert_equal ["Diagram is in layers Model and Storage"], findings(class_diagram(*LAYERS, "%% layer Storage: Diagram"))
  end

  def test_allow_line_does_not_accept_a_layer_finding
    source = class_diagram(*LAYERS, "%% allow dependencies Diagram: test", "Diagram ..> Command")
    assert_equal ["Diagram (layer Model) depends on Command (layer Cli), a higher layer"], findings(source)
  end

  def test_parse_normalizes_member_signatures
    diagram = parse(class_diagram("class A {", "+parse(source)$ Diagram", "+run()*", "name  String", "}"))
    assert_equal ["parse(source) Diagram", "run()", "name String"], diagram.members["A"]
  end

  def test_review_finds_a_method_declared_by_unrelated_types
    source = class_diagram("class A {", "+render(source)", "}", "class B {", "+render(source)", "}")
    assert_equal ["render(source) is declared by A and B, which share no base type"], findings(source)
  end

  def test_review_accepts_a_method_shared_through_inheritance
    source = class_diagram("Shape <|-- Circle", "IShape <|.. Square", "Shape ..|> IShape",
                           *%w[Shape IShape Circle Square].map { |type| "#{type} : +area() Number" })
    assert_empty findings(source)
  end

  def test_review_ignores_repeated_fields
    assert_empty findings(class_diagram("A : +name String", "B : +name String"))
  end

  def test_allow_line_accepts_a_duplicate_method
    source = class_diagram("%% allow duplicates render: two renderers by design", "A : +render(source)", "B : +render(source)")
    assert_empty findings(source)
  end

  def test_review_finds_a_label_that_renders_as_a_link
    source = "stateDiagram-v2\n    [*] --> Open : List[T]() or List[T](size)\n"
    assert_equal ["line 2: [T](size) renders as a link in Mermaid 13; write [ and ] as #91; and #93;"], findings(source)
  end

  def test_review_accepts_escaped_brackets_and_shapes
    source = "stateDiagram-v2\n    [*] --> Open : List#91;T#93;(size)\nflowchart LR\n    a[Start] --> b(Next)\n"
    assert_empty findings(source)
  end

  def test_review_finds_a_link_in_a_flowchart_markdown_string
    assert_equal ["line 2: [T](cap) renders as a link in Mermaid 13; write [ and ] as #91; and #93;"], findings("flowchart LR\n  a[\"`x[T](cap)`\"] --> b\n")
  end

  def test_review_leaves_class_sequence_and_plain_flowchart_labels
    sources = ["classDiagram\n  A <|-- B : x[T](cap)\n", "sequenceDiagram\n  A->>B: x[T](cap)\n", "flowchart LR\n  a[\"x[T](cap)\"] --> b\n"]
    assert_empty sources.flat_map { findings(_1) }
  end

  def test_check_names_the_file_and_diagram_of_each_finding
    path = file("a.md", markdown(VALID_CLASS, class_diagram("A --> B", "B --> A")))
    error = assert_raises(ClaudeRuby::Uml::DesignError) { ClaudeRuby::Uml.check([path], renderer: FakeRenderer) }
    assert_match(/a\.md, diagram 2: dependency cycle among A, B/, error.message)
  end

  def test_check_returns_the_count_when_all_pass
    path = file("a.md", markdown(VALID_CLASS, VALID_SEQUENCE))
    assert_equal 2, ClaudeRuby::Uml.check([path], renderer: FakeRenderer)
  end

  def test_mmdc_command_finds_the_cli_by_any_platform_name
    Dir.mktmpdir do |dir|
      file = File.join(dir, ClaudeRuby::Uml::Mmdc::NAMES.last)
      File.write(file, "")
      File.chmod(0o755, file)
      assert_equal file, ClaudeRuby::Uml::Mmdc.command(dir), "mmdc must be found under each name of NAMES"
    end
  end

  def test_mmdc_command_is_nil_when_the_cli_is_missing
    Dir.mktmpdir { |dir| assert_nil ClaudeRuby::Uml::Mmdc.command(dir) }
  end

  def test_mmdc_arguments_pass_a_puppeteer_config_only_when_given
    assert_equal %w[-q -i in -o out], ClaudeRuby::Uml::Mmdc.arguments("in", "out", nil)
    assert_equal %w[-q -i in -o out -p cfg.json], ClaudeRuby::Uml::Mmdc.arguments("in", "out", "cfg.json")
  end

  def test_real_mmdc_accepts_a_valid_diagram_and_rejects_a_broken_one
    assert ClaudeRuby::Uml::Mmdc.command, "mmdc is not on PATH; install it with #{ClaudeRuby::Uml::Mmdc::INSTALL}"
    path = file("a.md", markdown(VALID_CLASS, VALID_SEQUENCE))
    assert_equal 2, ClaudeRuby::Uml.run([path])
    broken = file("b.md", markdown(VALID_CLASS, BROKEN_SEQUENCE))
    error = assert_raises(ClaudeRuby::Uml::RenderError) { ClaudeRuby::Uml.run([broken]) }
    assert_match(/b\.md, diagram 2: Error: Parse error on line 2/, error.message)
  end
end
