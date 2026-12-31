module Jade
  module Formatter
    # Simple leaf nodes: each is at most a one-liner of formatting logic.
    # Grouped here so the per-node directory doesn't drown in trivia.

    module VariableReference
      extend self
      extend Helper

      def format(node, indent:, source:)
        node.name.then(&and_indent(indent))
      end
    end

    module ConstructorReference
      extend self
      extend Helper

      def format(node, indent:, source:)
        node.name.then(&and_indent(indent))
      end
    end

    module CurriedConstructor
      extend self
      extend Helper

      def format(node, indent:, source:)
        "^#{node.name}".then(&and_indent(indent))
      end
    end

    module CharLiteral
      extend self
      extend Helper

      def format(node, indent:, source:)
        "'#{node.value}'".then(&and_indent(indent))
      end
    end

    module Literal
      extend self
      extend Helper

      def format(node, indent:, source:)
        case node.value
        in Integer | Float then node.value.to_s
        in TrueClass       then "True"
        in FalseClass      then "False"
        in String          then node.value.inspect
        end
          .then(&and_indent(indent))
      end
    end

    module Placeholder
      extend self
      extend Helper

      def format(node, indent:, source:)
        "_".then(&and_indent(indent))
      end
    end

    module RecordAccessSugar
      extend self
      extend Helper

      def format(node, indent:, source:)
        ".#{node.field_key}".then(&and_indent(indent))
      end
    end

    module RecordUpdateSugar
      extend self
      extend Helper

      def format(node, indent:, source:)
        ".#{node.field_key}=".then(&and_indent(indent))
      end
    end

    module Grouping
      extend self
      extend Helper

      def format(node, indent:, source:)
        dangling = format_dangling_comments(node, 1, source)

        if commented?(node.expression) || !dangling.empty?
          format_node(node.expression, indent: 1, source:)
            .then { "(\n#{it}\n#{dangling})" }
            .then(&and_indent(indent))
        else
          "(#{format_node(node.expression, source:)})"
            .then(&and_indent(indent))
        end
      end
    end

    module FunctionDeclarationParam
      extend self
      extend Helper

      def format(node, indent:, source:)
        "#{node.name}: #{format_type(node.type)}"
      end
    end

    module InteropFunction
      extend self
      extend Helper

      def format(node, indent:, source:)
        "#{node.name}#{format_tags(node.tags)} : #{format_type(node.type)}"
      end

      private

      def format_tags(tags)
        return '' if tags.empty?

        tags
          .map { format_node(it) }
          .then { it.one? ? " as #{it.first}" : " as (#{it.join(', ')})" }
      end
    end

    module InterfaceFunctionDecl
      extend self
      extend Helper

      def format(node, indent:, source:)
        "#{node.name} : #{format_type(node.type)}#{constraints_clause(node)}"
          .then(&and_indent(indent))
      end

      def constraints_clause(node)
        return '' if node.constraints.empty?

        node
          .constraints
          .map { "#{it.interface}(#{it.type_param.name})" }
          .join(', ')
          .then { " with #{it}" }
      end
    end
  end
end
