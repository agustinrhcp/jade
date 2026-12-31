module Jade
  module Formatter
    module InfixApplication
      extend self
      extend Helper

      def format(node, indent:, source:)
        node => AST::InfixApplication(left:, operator:, right:)

        case operator.value
        when '|>'
          format_pipe_chain(node, indent, source:)
        when '++'
          format_concat_chain(node, indent, source:)
        # Spelled tight, the way it is in a pattern. `0 .. n` is nobody's
        # idea of a range.
        when '..'
          "#{format_node(left, source:)}..#{format_node(right, source:)}"
            .then(&and_indent(indent))
        else
          "#{format_node(left, source:)} #{operator.value} #{format_node(right, source:)}"
            .then(&and_indent(indent))
        end
      end

      # `|>` chains of 3 or more arms always render as a ladder; the
      # vertical shape reads as "transform stage by stage". Two-arm
      # chains stay inline unless they bust the line budget.
      def format_pipe_chain(node, indent, source:)
        chain  = collect_chain(node, '|>')
        inline = chain.map { format_node(it, source:) }.join(' |> ')

        if chain.length > 2 ||
            chain.any? { commented?(it) } ||
            too_long?(inline, indent)
          format_ladder(chain, '|>', indent, source:)
        else
          inline.then(&and_indent(indent))
        end
      end

      # `++` chains stay inline when they fit, ladder when they don't.
      def format_concat_chain(node, indent, source:)
        chain  = collect_chain(node, '++')
        inline = chain.map { format_node(it, source:) }.join(' ++ ')

        if chain.any? { commented?(it) } || too_long?(inline, indent)
          format_ladder(chain, '++', indent, source:)
        else
          inline.then(&and_indent(indent))
        end
      end

      # Walk a left-associative chain and return the operands in order
      # (`a op b op c` → [a, b, c]).
      def collect_chain(node, op)
        case node
        in AST::InfixApplication(
          left:, operator: AST::InfixOperator(value: ^op) => operator, right:
        )
          *earlier, last = collect_chain(left, op)
          [
            *earlier,
            move_trailing_comments(from: left, to: last),
            move_leading_comments(from: operator, to: right),
          ]
        else
          [node]
        end
      end

      def move_trailing_comments(from:, to:)
        from.trailing_comments.empty? ?
          to :
          to.with(trailing_comments: from.trailing_comments)
      end

      def move_leading_comments(from:, to:)
        to.with(leading_comments: from.leading_comments + to.leading_comments)
      end

      # Emit a chain ladder: head on its own line, each subsequent
      # operand prefixed by `op` indented one level deeper.
      def format_ladder(chain, op, indent, source:)
        chain[1..]
          .map { format_rung(it, op, indent + 1, source:) }
          .then { [format_node(chain.first, indent:, source:), *it] }
          .join("\n")
      end

      def format_rung(operand, op, indent, source:)
        format_node(operand.with(leading_comments: []), source:)
          .then { continued(it, indent) }
          .then { "#{INDENT * indent}#{op} #{it}" }
          .then { format_leading_comments(operand, indent, source) + it }
      end

      # What follows an operand's first line belongs under the operator that
      # introduced it, not at column zero.
      def continued(operand, indent)
        operand
          .split("\n")
          .then { |(first, *rest)| [first, *rest.map(&and_indent(indent))] }
          .join("\n")
      end
    end
  end
end
