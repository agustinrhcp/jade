module Jade
  module Frontend
    module CommentAttacher
      extend self

      SKIP_FIELDS = %i[range symbol id leading_comments trailing_comments dangling_comments].freeze

      def attach(ast, comments, source)
        return ast if comments.empty?

        collect_nodes(ast)
          .reject { |n| n.range.nil? }
          .then { Anchors.from_nodes(it) }
          .then { build_map(comments, it, source) }
          .then { reattach(ast, it) }
      end

      private

      def collect_nodes(node)
        node
          .to_h
          .reject { |field, _| SKIP_FIELDS.include?(field) }
          .values
          .flat_map { walk_collect(it) }
          .then { [node, *it] }
      end

      def walk_collect(val)
        case val
        in AST::Node then collect_nodes(val)
        in Array     then val.flat_map { walk_collect(it) }
        in Hash      then walk_collect(val.values)
        else              []
        end
      end

      def build_map(comments, anchors, source)
        comments
          .filter_map { classify(it, anchors, source) }
          .group_by(&:node_id)
          .transform_values { CommentGroup.from_comments(it) }
      end

      def classify(comment, anchors, source)
        before    = last_node_ending_before(comment.range.begin, anchors)
        next_node = first_node_starting_after(comment.range.end, anchors)

        if before && ends_line?(before, comment, source)
          CommentEntry::Trailing.new(node_id: before.id, comment:)

        elsif !starts_block?(comment, source) ||
            (next_node && ends_block?(comment, next_node, source))
          nil

        elsif next_node
          CommentEntry::Leading.new(node_id: next_node.id, comment:)

        else
          enclosing = smallest_enclosing(comment.range.begin, anchors.by_begin)
          CommentEntry::Dangling.new(node_id: enclosing.id, comment:) if enclosing
        end
      end

      def ends_line?(node, comment, source)
        source
          .text
          .byteslice(node.range.end...comment.range.begin)
          .match?(/\A[ \t,)\]}]*\z/)
      end

      def starts_block?(comment, source)
        source
          .text
          .byteslice(line_start(comment.range.begin, source)...comment.range.begin)
          .match?(/(\A|[(\[{]|\bthen|\belse)[ \t]*\z/)
      end

      def ends_block?(comment, next_node, source)
        source
          .text
          .byteslice(comment.range.end...next_node.range.begin)
          .match?(/\A(\s|#.*$)*([)\]}]|(end|else)\b)/)
      end

      def line_start(pos, source)
        source.line_starts[(source.line_starts.bsearch_index { it > pos } || 0) - 1]
      end

      def last_node_ending_before(pos, anchors)
        anchors
          .by_end
          .bsearch_index { |n| n.range.end > pos }
          .then { anchors.by_end[(it || 0) - 1] if it != 0 }
      end

      def first_node_starting_after(pos, anchors)
        anchors
          .by_begin
          .bsearch_index { |n| n.range.begin >= pos }
          &.then { |from| anchors.by_begin[from..].find { renders_own_comments?(it) } }
      end

      # ModuleNode walks `body.expressions` directly, so a Body's own
      # leading comments reach no formatter and would be lost.
      def renders_own_comments?(node)
        !node.is_a?(AST::Body)
      end

      def smallest_enclosing(pos, sorted_nodes)
        sorted_nodes
          .select { |n| n.range.cover?(pos) }
          .min_by { |n| n.range.size }
      end

      def reattach(node, map)
        rebuilt_children = node
          .to_h
          .reject { |field, _| SKIP_FIELDS.include?(field) }
          .transform_values { walk_reattach(it, map) }

        node
          .with(
            **rebuilt_children,
            **((map[node.id]&.to_h || {}).transform_keys { :"#{it}_comments" }),
          )
      end

      def walk_reattach(val, map)
        case val
        in AST::Node then reattach(val, map)
        in Array     then val.map { walk_reattach(it, map) }
        in Hash      then val.transform_values { walk_reattach(it, map) }
        else              val
        end
      end

      Anchors = Data.define(:by_begin, :by_end) do
        # Outermost first, so `x = f(y)` anchors on the Assign rather
        # than the pattern nested inside it.
        def self.from_nodes(nodes)
          new(
            by_begin: nodes
              .each_with_index
              .sort_by { |n, depth| [n.range.begin, -n.range.size, depth] }
              .map(&:first),
            by_end: nodes
              .reject { it.is_a?(AST::Body) || it.is_a?(AST::CaseOfBranch) }
              .each_with_index
              .sort_by { |n, depth| [n.range.end, n.range.size, -depth] }
              .map(&:first),
          )
        end
      end

      module CommentEntry
        Leading  = Data.define(:node_id, :comment)
        Trailing = Data.define(:node_id, :comment)
        Dangling = Data.define(:node_id, :comment)
      end

      CommentGroup = Data.define(:leading, :trailing, :dangling) do
        def self.from_comments(entries)
          by_type = entries.group_by(&:class)
          new(
            leading:  (by_type[CommentEntry::Leading]  || []).map(&:comment),
            trailing: (by_type[CommentEntry::Trailing] || []).map(&:comment),
            dangling: (by_type[CommentEntry::Dangling] || []).map(&:comment),
          )
        end
      end
    end
  end
end
