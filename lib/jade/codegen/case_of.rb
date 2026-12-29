module Jade
  module Codegen
    module CaseOf
      extend self
      extend Helpers

      def generate(node, registry, &emit_body)
        if compiles_to_when?(node, registry)
          generate_when(node, registry, &emit_body)
        else
          generate_in(node, registry, &emit_body)
        end
      end

      private

      def generate_in(node, registry)
        node.branches
          .map { branch(in_header(it.pattern, registry), yield(it.body)) }
          .then { case_block(generate_node(node.expression, registry), it) }
      end

      def generate_when(node, registry)
        subject = generate_node(node.expression, registry)

        node.branches
          .map { when_branch(it.pattern, yield(it.body), subject, registry) }
          .then { case_block(subject, it + no_match(node, subject)) }
      end

      def when_branch(pattern, body, subject, registry)
        [*bindings(pattern, subject, registry), body]
          .join("\n")
          .then { branch(when_header(pattern, registry), it) }
      end

      def no_match(node, subject)
        return [] if ends_in_catch_all?(node)

        ["else ::Kernel.raise ::NoMatchingPatternError, #{subject}.inspect"]
      end

      def case_block(subject, branches)
        ["case #{subject}", *branches, "end"].join("\n")
      end

      def branch(header, body)
        Pretty.multiline?(body) \
          ? "#{header}\n#{Pretty.indent(body)}"
          : "#{header} #{body}"
      end

      def in_header(pattern, registry)
        "in #{generate_node(pattern, registry)} then"
      end

      def when_header(pattern, registry)
        case pattern
        in AST::Pattern::Binding | AST::Pattern::Wildcard
          "else"

        in AST::Pattern::Literal | AST::Pattern::Range
          "when #{generate_node(pattern, registry)} then"

        in AST::Pattern::Constructor
          "when #{Pattern::Constructor.class_name(pattern, registry)} then"
        end
      end

      def bindings(pattern, subject, registry)
        bound_readers(pattern, registry)
          .map { |reader, inner| "#{Names.local(inner.name)} = #{subject}#{reader}" }
      end

      def bound_readers(pattern, registry)
        readers(pattern, registry)
          .filter { |_, inner| inner.is_a?(AST::Pattern::Binding) }
      end

      def readers(pattern, registry)
        case pattern
        in AST::Pattern::Constructor
          Pattern::Constructor.readers(pattern, registry)

        in AST::Pattern::Binding
          [["", pattern]]

        in AST::Pattern::Wildcard | AST::Pattern::Literal | AST::Pattern::Range
          []
        end
      end

      def compiles_to_when?(node, registry)
        *leading, last = node.branches.map(&:pattern)

        leading.all? { testable?(it, registry) } &&
          (testable?(last, registry) || (leading.any? && catch_all?(last))) &&
          (variable_or_field?(node.expression) || !repeats_subject?(node, registry))
      end

      def testable?(pattern, registry)
        case pattern
        in AST::Pattern::Literal | AST::Pattern::Range
          true

        in AST::Pattern::Constructor
          readers(pattern, registry).all? { |_, inner| catch_all?(inner) }

        in AST::Pattern::Binding | AST::Pattern::Wildcard
          false

        in AST::Pattern::Record | AST::Pattern::Tuple | AST::Pattern::List
          false
        end
      end

      def catch_all?(pattern)
        pattern in AST::Pattern::Binding | AST::Pattern::Wildcard
      end

      def ends_in_catch_all?(node)
        catch_all?(node.branches.last.pattern)
      end

      def repeats_subject?(node, registry)
        !ends_in_catch_all?(node) ||
          node.branches.any? { bound_readers(it.pattern, registry).any? }
      end

      def variable_or_field?(expression)
        case expression
        in AST::VariableReference(symbol: Symbol::Variable)
          true

        in AST::RecordAccess(target:)
          variable_or_field?(target)

        else
          false
        end
      end
    end
  end
end
