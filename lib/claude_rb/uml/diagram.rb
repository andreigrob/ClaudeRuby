module ClaudeRuby
  module Uml
    # A Mermaid classDiagram reduced to what a design review needs: types, public member signatures,
    # directed edges ("from depends on to"), the layers and the stated exceptions.
    class Diagram
      # @rbs skip
      Edge = Data.define(:from, :to, :kind)
      # @rbs skip
      Layer = Data.define(:name, :types)

      # Each relation arrow: its kind, and whether the left side depends on the right side.
      ARROWS = {
        "<|--" => [:inheritance, false], "--|>" => [:inheritance, true],
        "<|.." => [:realization, false], "..|>" => [:realization, true],
        "*--" => [:composition, true], "--*" => [:composition, false],
        "o--" => [:aggregation, true], "--o" => [:aggregation, false],
        "-->" => [:association, true], "<--" => [:association, false],
        "..>" => [:dependency, true], "<.." => [:dependency, false]
      }.freeze #: Hash[String, [Symbol, bool]]
      NAME = /[A-Za-z_][\w.]*(?:~[^~]*~)?/ #: Regexp
      CARDINALITY = /(?:"[^"]*"\s*)?/ #: Regexp
      RELATION = /\A(#{NAME})\s*#{CARDINALITY}(#{Regexp.union(ARROWS.keys.sort_by { -_1.size })})\s*#{CARDINALITY}(#{NAME})\s*(?::.*)?\z/ #: Regexp
      CLASS_START = /\Aclass\s+(#{NAME})\s*(\{)?\s*\z/ #: Regexp
      MEMBER_LINE = /\A(#{NAME})\s*:\s*(.+)\z/ #: Regexp
      ALLOW = /\A%%\s*allow\s+(members|dependencies|duplicates)(?:\s+(#{NAME}))?\s*:\s*\S/ #: Regexp
      LAYER = /\A%%\s*layer\s+(#{NAME})\s*:\s*(.+)\z/ #: Regexp
      PRIVATE_MARKERS = %w[- # ~].freeze #: Array[String]
      CLASSIFIERS = /[$*]/ #: Regexp

      # layers: in declaration order, the top layer first.
      # members: the public member signatures of each type, without marker or classifier.
      attr_reader :types #: Array[String]
      attr_reader :members #: Hash[String, Array[String]]
      attr_reader :edges #: Array[Edge]
      attr_reader :layers #: Array[Layer]

      #: (String source) -> bool
      def self.class_diagram?(source)
        source.lstrip.start_with?("classDiagram")
      end

      #: (String source) -> Diagram
      def self.parse(source)
        new.tap { |diagram| diagram.read(source) }
      end

      #: () -> void
      def initialize
        @types = []
        @members = Hash.new { |hash, type| hash[type] = [] }
        @edges = []
        @layers = []
        @allowed = [] #: Array[[Symbol, String?]]
      end

      #: (Symbol rule, ?String? type) -> bool
      def allowed?(rule, type = nil)
        @allowed.include?([rule, type])
      end

      # O(n) in the number of lines.
      #: (String source) -> void
      def read(source)
        open_class = nil #: String?
        source.each_line(chomp: true).map(&:strip).each do |line|
          next if line.empty? || line == "classDiagram"
          next open_class = nil if open_class && line == "}"
          next add_member(open_class, line) if open_class

          open_class = read_line(line)
        end
      end

      private

      # Returns the type whose member block the line opens, or nil.
      #: (String line) -> String?
      def read_line(line)
        if (allow = ALLOW.match(line)) then @allowed << [allow[1].to_sym, allow[2]&.then { type_name(_1) }]
        elsif (layer = LAYER.match(line)) then add_layer(layer[1].to_s, layer[2].to_s)
        elsif (relation = RELATION.match(line)) then add_edge(relation[1].to_s, relation[2].to_s, relation[3].to_s)
        elsif (start = CLASS_START.match(line)) then return add_type(start[1]).then { start[2] && _1 }
        elsif (member = MEMBER_LINE.match(line)) then add_member(add_type(member[1]), member[2])
        end
        nil
      end

      #: (String name, String list) -> void
      def add_layer(name, list)
        @layers << Layer.new(name: name, types: list.split(",").map { type_name(_1.strip) }.uniq)
      end

      #: (String left, String arrow, String right) -> void
      def add_edge(left, arrow, right)
        kind, left_depends = ARROWS.fetch(arrow)
        from, to = left_depends ? [left, right] : [right, left]
        @edges << Edge.new(from: add_type(from), to: add_type(to), kind: kind)
      end

      #: (String name) -> String
      def add_type(name)
        type_name(name).tap { |type| @types << type unless @types.include?(type) }
      end

      #: (String name) -> String
      def type_name(name)
        name.sub(/~[^~]*~\z/, "")
      end

      #: (String type, String line) -> void
      def add_member(type, line)
        return if PRIVATE_MARKERS.include?(line[0]) || line.start_with?("%%")

        @members[type] << line.delete_prefix("+").gsub(CLASSIFIERS, "").squeeze(" ").strip
      end
    end
  end
end
