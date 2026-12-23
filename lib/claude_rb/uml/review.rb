module ClaudeRuby
  module Uml
    # Design rules for an elegant class diagram: no dependency cycles, and soft size limits per type.
    # The number of types is not limited: many small types are fine when they make the code more elegant.
    # Layers (`%% layer <Name>: <Type>, <Type>`, top first) make dependencies point down.
    # A method declared by types that share no base type is written twice (DRY); fields are not compared.
    # A `%% allow <rule> [Type]: <reason>` line accepts a limit breach; cycles and layer findings cannot be allowed.
    # `%% allow duplicates <method>: <reason>` accepts a duplicate method.
    module Review
      LIMITS = { members: 7, dependencies: 4 }.freeze #: Hash[Symbol, Integer]
      STRUCTURAL_KINDS = %i[inheritance realization].freeze #: Array[Symbol]

      # `limits` replaces the named LIMITS. O(V + E) time and space.
      #: (Diagram diagram, ?Hash[Symbol, Integer] limits) -> Array[String]
      def self.findings(diagram, limits = {})
        Config.choice(limits.keys, LIMITS.keys, "diagram limit")
        most = LIMITS.merge(limits)
        cycle_findings(diagram) + layer_findings(diagram) + member_findings(diagram, most.fetch(:members)) +
          dependency_findings(diagram, most.fetch(:dependencies)) +
          duplicate_findings(diagram)
      end

      #: (Diagram diagram) -> Array[String]
      def self.cycle_findings(diagram)
        graph = Hash.new { |hash, type| hash[type] = [] }
        diagram.edges.each { |edge| graph[edge.from] << edge.to }
        StronglyConnected.components(diagram.types, graph).filter_map do |component|
          next unless component.size > 1 || graph[component.first].include?(component.first)

          "dependency cycle among #{component.sort.join(', ')}"
        end
      end

      # A type depends only on types of its own layer or of a lower one; types in no layer are not checked.
      # O(L + E) time, L layered types and E edges.
      #: (Diagram diagram) -> Array[String]
      def self.layer_findings(diagram)
        rank, duplicates = layer_ranks(diagram.layers)
        upward = diagram.edges.filter_map do |edge|
          from, to = rank[edge.from], rank[edge.to]
          next unless from && to && from > to

          "#{edge.from} (layer #{diagram.layers[from].name}) depends on #{edge.to} " \
            "(layer #{diagram.layers[to].name}), a higher layer"
        end
        duplicates + upward
      end

      # Returns the rank of each layered type (0 is the top layer), and a finding for each type in two layers.
      #: (Array[Diagram::Layer] layers) -> [Hash[String, Integer], Array[String]]
      def self.layer_ranks(layers)
        rank = {} #: Hash[String, Integer]
        duplicates = [] #: Array[String]
        layers.each_with_index do |layer, index|
          layer.types.each do |type|
            next rank[type] = index unless rank.key?(type)

            duplicates << "#{type} is in layers #{layers[rank[type]].name} and #{layer.name}"
          end
        end
        [rank, duplicates]
      end

      #: (Diagram diagram, ?Integer limit) -> Array[String]
      def self.member_findings(diagram, limit = LIMITS.fetch(:members))
        diagram.members.filter_map do |type, signatures|
          count = signatures.size
          next if count <= limit || diagram.allowed?(:members, type)

          "#{type} has #{count} public members (limit #{limit})"
        end
      end

      # Inheritance and interface realization are not counted: a type may extend and implement freely.
      #: (Diagram diagram, ?Integer limit) -> Array[String]
      def self.dependency_findings(diagram, limit = LIMITS.fetch(:dependencies))
        targets = Hash.new { |hash, type| hash[type] = [] }
        diagram.edges.each { |edge| targets[edge.from] |= [edge.to] unless STRUCTURAL_KINDS.include?(edge.kind) }
        targets.filter_map do |type, dependencies|
          next if dependencies.size <= limit || diagram.allowed?(:dependencies, type)

          "#{type} depends on #{dependencies.size} types (limit #{limit})"
        end
      end

      # A method signature declared by types of two or more inheritance families. O(M + E α(V)) time,
      # M member signatures and E edges; union-find over inheritance and realization.
      #: (Diagram diagram) -> Array[String]
      def self.duplicate_findings(diagram)
        family = Families.new(diagram.edges.select { STRUCTURAL_KINDS.include?(_1.kind) })
        declarers = Hash.new { |hash, signature| hash[signature] = [] }
        diagram.members.each { |type, signatures| signatures.grep(/\(/).uniq.each { declarers[_1] << type } }
        declarers.filter_map do |signature, types|
          next if types.map { family.root(_1) }.uniq.size < 2 || diagram.allowed?(:duplicates, signature[/\A[^(]*/].strip)

          *others, last = types.sort
          "#{signature} is declared by #{others.join(', ')} and #{last}, which share no base type"
        end
      end

      # Union-find with path halving: types joined by an edge belong to one family.
      class Families
        #: (Array[Diagram::Edge] edges) -> void
        def initialize(edges)
          @parent = {} #: Hash[String, String]
          edges.each { |edge| join(edge.from, edge.to) }
        end

        # A root is a type with no parent entry.
        #: (String type) -> String
        def root(type)
          while @parent.key?(type)
            @parent[type] = @parent.fetch(@parent[type], @parent[type])
            type = @parent[type]
          end
          type
        end

        private

        #: (String left, String right) -> void
        def join(left, right)
          left, right = root(left), root(right)
          @parent[left] = right unless left == right
        end
      end

      # Tarjan's strongly connected components (depth-first search with low links). O(V + E).
      module StronglyConnected
        #: (Array[String] nodes, Hash[String, Array[String]] graph) -> Array[Array[String]]
        def self.components(nodes, graph)
          state = { index: {}, low: {}, stack: [], on_stack: {}, next_index: 0, components: [] } #: Hash[Symbol, untyped]
          nodes.each { |node| visit(node, graph, state) unless state[:index].key?(node) }
          state[:components]
        end

        #: (String node, Hash[String, Array[String]] graph, Hash[Symbol, untyped] state) -> void
        def self.visit(node, graph, state)
          state[:index][node] = state[:low][node] = state[:next_index]
          state[:next_index] += 1
          state[:stack].push(node)
          state[:on_stack][node] = true
          graph[node].each do |successor|
            if !state[:index].key?(successor)
              visit(successor, graph, state)
              state[:low][node] = [state[:low][node], state[:low][successor]].min
            elsif state[:on_stack][successor]
              state[:low][node] = [state[:low][node], state[:index][successor]].min
            end
          end
          close_component(node, state) if state[:low][node] == state[:index][node]
        end

        #: (String root, Hash[Symbol, untyped] state) -> void
        def self.close_component(root, state)
          component = [] #: Array[String]
          loop do
            node = state[:stack].pop
            state[:on_stack][node] = false
            component << node
            break if node == root
          end
          state[:components] << component
        end
      end
    end
  end
end
