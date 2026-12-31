module Jade
  module Formatter
    # Mixin for per-node formatter modules. Provides:
    #   - INDENT, LINE_LIMIT constants
    #   - `format_node(node, indent:, source:)` — top-level dispatcher
    #     that prepends leading comments and appends a trailing one.
    #   - `and_indent(n)` — prefixes every line of a string with N levels of
    #     indent, leaving blank lines untouched.
    #   - `too_long?(line, indent)` — width check against LINE_LIMIT.
    #   - `format_delimited(...)` — the open/items/close pattern used by
    #     Tuple, List, and a few callers.
    #   - `format_pattern`, `format_type`, `format_exposing` — sibling
    #     walks delegated to their own modules.
    module Helper
      Item = Data.define(:text, :comment, :commented?)

      def format_node(node, indent: 0, source: nil)
        leading  = format_leading_comments(node, indent, source)
        trailing = format_trailing_comment(node)

        dispatch_for(node)
          .format(node, indent:, source:)
          .then { leading + it + trailing }
      end

      def dispatch_for(node)
        case node
        in AST::Module                       then ModuleNode
        in AST::Body                         then Body
        in AST::FunctionDeclaration          then FunctionDeclaration
        in AST::FunctionDeclarationParam     then FunctionDeclarationParam
        in AST::TypeDeclaration              then TypeDeclaration
        in AST::VariantDeclaration           then VariantDeclaration
        in AST::StructDeclaration            then StructDeclaration
        in AST::TypeAliasDeclaration         then TypeAliasDeclaration
        in AST::ImportDeclaration            then ImportDeclaration
        in AST::InteropImportDeclaration     then InteropImportDeclaration
        in AST::InteropFunction              then InteropFunction
        in AST::CapabilityName               then CapabilityName
        in AST::InterfaceDeclaration         then InterfaceDeclaration
        in AST::InterfaceFunctionDecl        then InterfaceFunctionDecl
        in AST::Assign                       then Assign
        in AST::Bind                         then Bind
        in AST::Implementation               then Implementation
        in AST::ImplementationFunction       then ImplementationFunction
        in AST::IfThenElse                   then IfThenElse
        in AST::CaseOf                       then CaseOf
        in AST::CaseOfBranch                 then CaseOfBranch
        in AST::Lambda                       then Lambda
        in AST::InfixApplication             then InfixApplication
        in AST::FunctionCall                 then FunctionCall
        in AST::KeyedCall                    then KeyedCall
        in AST::Placeholder                  then Placeholder
        in AST::MemberAccess                 then MemberAccess
        in AST::QualifiedAccess              then QualifiedAccess
        in AST::RecordAccess                 then RecordAccess
        in AST::RecordAccessSugar            then RecordAccessSugar
        in AST::RecordUpdateSugar            then RecordUpdateSugar
        in AST::Grouping                     then Grouping
        in AST::Tuple                        then Tuple
        in AST::List                         then List
        in AST::RecordLiteral                then RecordLiteral
        in AST::RecordField                  then RecordField
        in AST::RecordUpdate                 then RecordUpdate
        in AST::VariableReference            then VariableReference
        in AST::ConstructorReference         then ConstructorReference
        in AST::CurriedConstructor           then CurriedConstructor
        in AST::CharLiteral                  then CharLiteral
        in AST::Literal                      then Literal
        end
      end

      def and_indent(indent)
        ->(str) {
          prefix = INDENT * indent
          str.lines.map { |line| line == "\n" ? line : "#{prefix}#{line}" }.join
        }
      end

      def too_long?(line, indent)
        (INDENT * indent).length + line.length > LINE_LIMIT
      end

      # The blank line between blocks is load-bearing: collapsing it turns
      # a section banner into the next declaration's doc comment.
      def format_leading_comments(node, indent, source = nil)
        return "" if node.leading_comments.empty?

        leading_comment_blocks(node, source)
          .map { |block| block.map { it.value.then(&and_indent(indent)) }.join("\n") }
          .join("\n\n")
          .then { it + "\n" }
      end

      def leading_comment_blocks(node, source)
        source ? node.leading_comment_groups(source) : [node.leading_comments]
      end

      def format_trailing_comment(node)
        return "" if node.trailing_comments.empty?

        " #{node.trailing_comments.first.value}"
      end

      def commented?(node)
        [node.leading_comments, node.trailing_comments].any?(&:any?)
      end

      def format_items(nodes, source:)
        nodes.map do |node|
          format_node(node.with(trailing_comments: []), source:)
            .then { Item[it, format_trailing_comment(node), commented?(node)] }
        end
      end

      def join_inline(items)
        items.map(&:text).join(', ')
      end

      def join_lines(items, indent, last_comma: ',')
        items
          .each_with_index
          .map { |item, i| [item, i == items.size - 1 ? last_comma : ','] }
          .map { |item, comma| "#{item.text}#{comma}#{item.comment}" }
          .map(&and_indent(indent))
          .join("\n")
      end

      # Inline when it fits, has no trailing-comma hint and no comment;
      # one item per line otherwise.
      def format_delimited(items, open, close, trailing_comma, indent, pad: '')
        inline = "#{open}#{pad}#{join_inline(items)}#{pad}#{close}"

        if trailing_comma ||
            items.any?(&:commented?) ||
            too_long?(inline, indent)
          "#{open}\n#{join_lines(items, 1)}\n#{close}".then(&and_indent(indent))
        else
          inline.then(&and_indent(indent))
        end
      end

      def format_pattern(node, source: nil)
        Pattern.format(node, source:)
      end

      # A record body past one field goes multi-line, so a `type alias` over a
      # record breaks the same way as the `struct` beside it.
      def format_record_declaration(header, body, indent, source:)
        case body
        in AST::TypeRecord(fields:, row_var:) if multiline_record?(fields)
          open_brace = row_var ? "{ #{row_var.name} |" : "{"
          fields_str = fields
            .map { |key, type| format_field_type(key, type, source:) }
            .then { join_lines(it, indent + 1, last_comma: '') }

          and_indent(indent)
            .call("#{header} #{open_brace}")
            .then { "#{it}\n#{fields_str}\n#{INDENT * indent}}" }

        else
          "#{header} #{format_type(body)}".then(&and_indent(indent))
        end
      end

      def format_with_block(header, functions, indent, source:)
        [
          header.then(&and_indent(indent)),
          format_items(functions, source:)
            .then { join_lines(it, indent + 1, last_comma: '') },
          "end".then(&and_indent(indent)),
        ].join("\n")
      end

      def multiline_record?(fields)
        fields.size > 1 || fields.each_value.any? { commented?(it) }
      end

      def format_field_type(key, type, source:)
        Item[
          format_leading_comments(type, 0, source) +
            "#{key}: #{format_type(type)}",
          format_trailing_comment(type),
          commented?(type),
        ]
      end

      def format_type(node)
        Type.format(node)
      end

      def format_type_atom(node)
        Type.format_atom(node)
      end

      def format_exposing(node, indent: 0)
        Exposing.format(node, indent:)
      end
    end
  end
end
