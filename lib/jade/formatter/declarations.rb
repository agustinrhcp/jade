module Jade
  module Formatter
    # Top-level declaration nodes other than `def` (which lives in its
    # own file because of the signature break logic).

    module TypeDeclaration
      extend self
      extend Helper

      def format(node, indent:, source:)
        node => AST::TypeDeclaration(name:, type_params:, variants:)

        params_str = type_params.empty? ?
          "" :
          "(#{type_params.map(&:name).join(', ')})"
        header = "type #{name}#{params_str}"

        if one_line?(variants)
          "#{header} = #{format_node(variants.first, source:)}"
            .then(&and_indent(indent))
        else
          variants
            .map.with_index { |v, i| format_variant(v, i, source) }
            .map(&and_indent(1))
            .then { [header, *it].join("\n") }
            .then(&and_indent(indent))
        end
      end

      private

      def one_line?(variants)
        variants in [{ leading_comments: [], dangling_comments: [] }]
      end

      def format_variant(variant, index, source)
        format_node(variant.with(leading_comments: []), source:)
          .then { "#{index.zero? ? '=' : '|'} #{it}" }
          .then { format_leading_comments(variant, 0, source) + it + "\n" }
          .then { it + format_dangling_comments(variant, 0, source) }
          .chomp
      end
    end

    module VariantDeclaration
      extend self
      extend Helper

      def format(node, indent:, source:)
        node => AST::VariantDeclaration(name:, args:)

        case args
        in nil | []
          name

        in [AST::TypeRecord(fields:, row_var: nil)]
          fields
            .map { |k, v| "#{k}: #{format_type(v)}" }
            .join(', ')
            .then { "#{name}(#{it})" }

        else
          args
            .map { format_type(it) }
            .join(', ')
            .then { "#{name}(#{it})" }
        end
      end
    end

    module StructDeclaration
      extend self
      extend Helper

      def format(node, indent:, source:)
        node => AST::StructDeclaration(name:, type_params:, record_type:)

        params_str = type_params.empty? ?
          "" :
          "(#{type_params.map(&:name).join(', ')})"
        header = "struct #{name}#{params_str} ="

        format_record_declaration(header, record_type, indent, source:)
      end
    end

    module TypeAliasDeclaration
      extend self
      extend Helper

      def format(node, indent:, source:)
        node => AST::TypeAliasDeclaration(name:, type_params:, body_type:)

        params_str = type_params.empty? ?
          "" :
          "(#{type_params.map(&:name).join(', ')})"

        "type alias #{name}#{params_str} ="
          .then { format_record_declaration(it, body_type, indent, source:) }
      end
    end

    module ImportDeclaration
      extend self
      extend Helper

      def format(node, indent:, source:)
        node => AST::ImportDeclaration(module_name:, as:, exposing:)

        parts = ["import #{module_name}"]
        parts << "as #{as.as}#{format_trailing_comment(as)}" if as
        unless exposing in AST::ExposeNone | nil
          parts << format_exposing(exposing, source:)
        end

        parts.join(' ').then(&and_indent(indent))
      end
    end

    module InteropImportDeclaration
      extend self
      extend Helper

      def format(node, indent:, source:)
        node => AST::InteropImportDeclaration(module: interop_module)

        "uses #{interop_module.name} with"
          .then { format_with_block(it, node, indent, source:) }
      end
    end

    module InterfaceDeclaration
      extend self
      extend Helper

      def format(node, indent:, source:)
        node => AST::InterfaceDeclaration(name:, type_param:)

        "interface #{name}(#{type_param.name}) with"
          .then { format_with_block(it, node, indent, source:) }
      end
    end

    module Implementation
      extend self
      extend Helper

      def format(node, indent:, source:)
        node => AST::Implementation(interface:, applied_type:, extends:)

        extends_str = extends.empty? ? "" : " extends #{extends.join(', ')}"
        header = "implements #{interface}(#{format_type(applied_type)})" \
          "#{extends_str} with"

        format_with_block(header, node, indent, source:)
      end
    end

    module ImplementationFunction
      extend self
      extend Helper

      def format(node, indent:, source:)
        node => AST::ImplementationFunction(name:, fn:)

        "#{name}: #{format_node(fn, source:)}".then(&and_indent(indent))
      end
    end
  end
end
