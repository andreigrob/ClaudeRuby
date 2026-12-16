module ClaudeRuby
  module Uml
    # A Mermaid classDiagram reduced to what a design review needs: types, public member signatures,
    # directed edges ("from depends on to"), the layers and the stated exceptions.
    class Diagram
      Edge = Data.define(:from, :to, :kind)
      Layer = Data.define(:name, :types)

      # Each relation arrow: its kind, and whether the left side depends on the right side.
      ARROWS = {
        "<|--" => [:inheritance, false], "--|>" => [:inheritance, true],
        "<|.." => [:realization, false], "..|>" => [:realization, true],
        "*--" => [:composition, true], "--*" => [:composition, false],
        "o--" => [:aggregation, true], "--o" => [:aggregation, false],
        "-->" => [:association, true], "<--" => [:association, false],
        "..>" => [:dependency, true], "<.." => [:dependency, false]
      }.freeze
      NAME = /[A-Za-z_][\w.]*(?:~[^~]*~)?/
      CARDINALITY = /(?:"[^"]*"\s*)?/
      RELATION = /\A(#{NAME})\s*#{CARDINALITY}(#{Regexp.union(ARROWS.keys.sort_by { -_1.size })})\s*#{CARDINALITY}(#{NAME})\s*(?::.*)?\z/
      CLASS_START = /\Aclass\s+(#{NAME})\s*(\{)?\s*\z/
      MEMBER_LINE = /\A(#{NAME})\s*:\s*(.+)\z/
      ALLOW = /\A%%\s*allow\s+(members|dependencies|duplicates)(?:\s+(#{NAME}))?\s*:\s*\S/
      LAYER = /\A%%\s*layer\s+(#{NAME})\s*:\s*(.+)\z/
      PRIVATE_MARKERS = %w[- # ~].freeze
      CLASSIFIERS = /[$*]/

      # layers: in declaration order, the top layer first.
      # members: the public member signatures of each type, without marker or classifier.
      attr_reader :types, :members, :edges, :layers

      def self.class_diagram?(source)
        source.lstrip.start_with?("classDiagram")
      end

      def self.parse(source)
        new.tap { |diagram| diagram.read(source) }
      end

      def initialize
        @types = []
        @members = Hash.new { |hash, type| hash[type] = [] }
        @edges = []
        @layers = []
        @allowed = []
      end

      def allowed?(rule, type = nil)
        @allowed.include?([rule, type])
      end

      # O(n) in the number of lines.
      def read(source)
        open_class = nil
        source.each_line(chomp: true).map(&:strip).each do |line|
          next if line.empty? || line == "classDiagram"
          next open_class = nil if open_class && line == "}"
          next add_member(open_class, line) if open_class

          open_class = read_line(line)
        end
      end

      private

      # Returns the type whose member block the line opens, or nil.
      def read_line(line)
        if (allow = ALLOW.match(line)) then @allowed << [allow[1].to_sym, allow[2] && type_name(allow[2])]
        elsif (layer = LAYER.match(line)) then add_layer(*layer.captures)
        elsif (relation = RELATION.match(line)) then add_edge(*relation.captures)
        elsif (start = CLASS_START.match(line)) then return add_type(start[1]).then { start[2] && _1 }
        elsif (member = MEMBER_LINE.match(line)) then add_member(add_type(member[1]), member[2])
        end
        nil
      end

      def add_layer(name, list)
        @layers << Layer.new(name: name, types: list.split(",").map { type_name(_1.strip) }.uniq)
      end

      def add_edge(left, arrow, right)
        kind, left_depends = ARROWS.fetch(arrow)
        from, to = left_depends ? [left, right] : [right, left]
        @edges << Edge.new(from: add_type(from), to: add_type(to), kind: kind)
      end

      def add_type(name)
        type_name(name).tap { |type| @types << type unless @types.include?(type) }
      end

      def type_name(name)
        name.sub(/~[^~]*~\z/, "")
      end

      def add_member(type, line)
        return if PRIVATE_MARKERS.include?(line[0]) || line.start_with?("%%")

        @members[type] << line.delete_prefix("+").gsub(CLASSIFIERS, "").squeeze(" ").strip
      end
    end
  end
end
