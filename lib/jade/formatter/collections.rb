module Jade
  module Formatter
    # All share the open-sep-close shape, delegated to `format_delimited`.

    module Tuple
      extend self
      extend Helper

      def format(node, indent:, source:)
        node => AST::Tuple(items:, trailing_comma:)

        format_delimited(
          format_items(items, source:),
          '(', ')', trailing_comma, indent,
          dangling: format_dangling_comments(node, 1, source),
        )
      end
    end

    module List
      extend self
      extend Helper

      def format(node, indent:, source:, open: false)
        node => AST::List(items:, trailing_comma:)

        format_delimited(
          format_items(items, source:),
          '[', ']', trailing_comma || open, indent,
          dangling: format_dangling_comments(node, 1, source),
        )
      end
    end

    module RecordLiteral
      extend self
      extend Helper

      def format(node, indent:, source:, open: false)
        node => AST::RecordLiteral(fields:, trailing_comma:)

        format_delimited(
          format_items(fields, source:),
          '{', '}', trailing_comma || open, indent, pad: ' ',
          dangling: format_dangling_comments(node, 1, source),
        )
      end
    end

    module RecordUpdate
      extend self
      extend Helper

      def format(node, indent:, source:)
        node => AST::RecordUpdate(base:, fields:, trailing_comma:)

        format_delimited(
          format_items(fields, source:),
          "{ #{format_node(base, source:)} |",
          '}', trailing_comma, indent, pad: ' ',
          dangling: format_dangling_comments(node, 1, source),
        )
      end
    end

    module RecordField
      extend self
      extend Helper

      def format(node, indent:, source:)
        "#{node.key}: #{format_node(node.value, source:)}"
          .then(&and_indent(indent))
      end
    end
  end
end
