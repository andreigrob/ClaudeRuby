module ClaudeRuby
  module Uml
    # Mermaid 13 reads Markdown in some labels, so `List[T](size)` renders as "ListT" with a link.
    # Measured in Chromium with Mermaid 13.0.0: every label of a state diagram (transition, description,
    # note), and a flowchart Markdown string ("`…`"); class, sequence and other flowchart labels stay text.
    # Writing `[` and `]` as `#91;` and `#93;` keeps the text. The check reads the source, because the
    # Mermaid CLI bundles Mermaid 12.4.1, which does not show the link.
    module Labels
      MARKDOWN_LINK = /\[[^\]\n]*\]\([^)\n]+\)/ #: Regexp
      STATE_DIAGRAM = /\A\s*stateDiagram/ #: Regexp
      MARKDOWN_STRING = /"`([^`]*)`"/ #: Regexp

      # One finding per line whose Markdown text has a link; an empty target, as in `List[T]()`,
      # renders as text. O(n) time in the source length.
      #: (String source) -> Array[String]
      def self.findings(source)
        state = STATE_DIAGRAM.match?(source)
        source.each_line.with_index(1).filter_map do |line, number|
          markdown = state ? line : line.scan(MARKDOWN_STRING).flatten.join("\n")
          next unless (link = MARKDOWN_LINK.match(markdown))

          "line #{number}: #{link[0]} renders as a link in Mermaid 13; write [ and ] as #91; and #93;"
        end
      end
    end
  end
end
