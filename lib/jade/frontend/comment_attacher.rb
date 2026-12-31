module Jade
  module Frontend
    module CommentAttacher
      extend self

      SKIP_FIELDS = %i[range symbol id leading_comments trailing_comments dangling_comments].freeze

      CONTAINERS = [
        AST::Module, AST::Body, AST::CaseOfBranch, AST::TypeDeclaration,
      ].freeze

      def attach(ast, comments, source)
        return ast if comments.empty?

        collect_nodes(ast)
          .reject { |n| n.range.nil? }
          .then { Anchors.from_nodes(it, root: ast) }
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
            before_dots?(comment, next_node, source)
          nil

        elsif ends_block?(comment, next_node, source)
          enclosing_block(comment, anchors)
            &.then { CommentEntry::Dangling.new(node_id: it.id, comment:) }

        elsif continues_variant?(before, comment, source)
          CommentEntry::Dangling.new(node_id: before.id, comment:)

        elsif (body = body_above_branch(comment, next_node, anchors, source))
          CommentEntry::Dangling.new(node_id: body.id, comment:)

        elsif next_node
          CommentEntry::Leading.new(node_id: next_node.id, comment:)

        else
          CommentEntry::Dangling.new(node_id: anchors.root.id, comment:)
        end
      end

      def enclosing_block(comment, anchors)
        smallest_enclosing(comment.range.begin, anchors.by_begin)
          &.then { last_body(it, comment.range.begin) || it }
      end

      def body_above_branch(comment, next_node, anchors, source)
        return unless next_node.is_a?(AST::CaseOfBranch)
        return unless column(comment, source) > column(next_node, source)

        smallest_enclosing(comment.range.begin, anchors.by_begin)
          .then { last_body(it, comment.range.begin) }
      end

      def continues_variant?(before, comment, source)
        before.is_a?(AST::VariantDeclaration) &&
          source
            .text
            .byteslice(before.range.end...comment.range.begin)
            .match?(/\A(\s*\))?[ \t]*(#.*)?\n([ \t]+#.*\n)*[ \t]+\z/)
      end

      def last_body(node, pos)
        case node
        in AST::FunctionDeclaration | AST::Lambda then [node.body]
        in AST::IfThenElse then [node.if_branch, node.else_branch]
        in AST::CaseOf then node.branches.map(&:body)
        else []
        end
          .select { it.range.end <= pos }
          .last
      end

      def column(anchor, source)
        anchor.range.begin - line_start(anchor.range.begin, source)
      end

      def ends_line?(node, comment, source)
        source
          .text
          .byteslice(node.range.end...comment.range.begin)
          .match?(/\A(\(\.\.\))?[ \t,)\]}]*\z/)
      end

      def starts_block?(comment, source)
        source
          .text
          .byteslice(line_start(comment.range.begin, source)...comment.range.begin)
          .match?(/(\A|[(\[{]|\bthen|\belse)[ \t]*\z/)
      end

      def ends_block?(comment, next_node, source)
        text_between(comment, next_node, source)
          .match?(/\A(\s|#.*$)*([)\]}]|(end|else)\b)/)
      end

      def before_dots?(comment, next_node, source)
        text_between(comment, next_node, source)
          .match?(/\A(\s|#.*$)*\.\./)
      end

      def text_between(comment, next_node, source)
        source
          .text
          .byteslice(comment.range.end...next_node&.range&.begin)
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
          .bsearch_index { |n| n.range.begin > pos }
          .then { sorted_nodes[...it] }
          .reverse_each
          .find { |n| n.range.cover?(pos) }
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

      Anchors = Data.define(:root, :by_begin, :by_end) do
        # Outermost first, so `x = f(y)` anchors on the Assign rather
        # than the pattern nested inside it.
        def self.from_nodes(nodes, root:)
          new(
            root:,
            by_begin: nodes
              .each_with_index
              .sort_by { |n, depth| [n.range.begin, -n.range.size, depth] }
              .map(&:first),
            by_end: nodes
              .reject { |n| CONTAINERS.any? { n.is_a?(it) } }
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
