module Jade
  module Formatter
    module Exposing
      extend self
      extend Helper

      def format(node, source:, indent: 0)
        case node
        in AST::ExposeAll
          "exposing (..)#{format_trailing_comment(node)}"

        in AST::ExposeNone | nil
          ""

        in AST::ExposeList(items:, trailing_comma:)
          format_delimited(
            arrange(items).map { build_item(it, source) },
            'exposing (', ')', trailing_comma, indent,
            dangling: format_dangling_comments(node, 1, source),
          ) + format_trailing_comment(node)
        end
      end

      def arrange(items)
        items.any? { commented?(it) } ? items : sort(items)
      end

      def build_item(node, source)
        Helper::Item[
          format_leading_comments(node, 0, source) + format_item(node),
          format_trailing_comment(node),
          commented?(node),
        ]
      end

      # Types and constructors first, then values — both alphabetised.
      def sort(items)
        items.sort_by do |item|
          case item
          in AST::ExposeType | AST::ExposeTypeExpand then [0, item.name]
          in AST::ExposeValue then [1, item.name]
          end
        end
      end

      def format_item(node)
        case node
        in AST::ExposeValue(name:)      then name
        in AST::ExposeType(name:)       then name
        in AST::ExposeTypeExpand(name:) then "#{name}(..)"
        in AST::ExposeAs(as:)           then as
        end
      end
    end
  end
end
