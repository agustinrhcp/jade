require 'jade/capabilities/dictionary'
require 'jade/capabilities/function_nodes'
require 'jade/codegen/helpers'

module Jade
  module Capabilities
    module Dispatch
      extend self

      def nodes(entry, registry)
        call_nodes(entry, registry) + method_nodes(entry, registry)
      end

      private

      def method_nodes(entry, registry)
        entry
          .implementations
          .each_value
          .flat_map { |impl| impl.functions.map { |name, target| [impl, name, target] } }
          .select { |_, _, target| target.is_a?(Symbol::ValueRef) }
          .map do |impl, name, target|
            Capabilities
              .contributions(Capabilities.key_for(target), registry)
              .then { [Dictionary.method_key(impl, name), it] }
          end
      end

      def call_nodes(entry, registry)
        return [] if FunctionNodes.blind?(entry)

        declarations(entry).flat_map do |declaration|
          case declaration
          in AST::FunctionDeclaration(body:, symbol:)
            [[Capabilities.key_for(symbol), calls(body, passed_in(symbol, registry), registry)]]

          in AST::Implementation(functions:)
            functions.map { implementation_calls(it, declaration, registry) }

          else
            []
          end
        end
      end

      def declarations(entry)
        case entry.ast
        in AST::Module(body:) then body.expressions
        in AST::Body(expressions:) then expressions
        in nil then []
        end
      end

      def implementation_calls(node, declaration, registry)
        implementation = declaration.symbol

        owner =
          case node.fn
          in AST::Lambda then Capabilities.key_for(implementation.functions.fetch(node.name))
          else Dictionary.method_key(implementation, node.name)
          end

        method_passed_in(declaration, node.name, registry)
          .then { [owner, calls(node.fn, it, registry)] }
      end

      def passed_in(symbol, registry)
        Codegen::Helpers
          .dict_constraints(symbol, registry)
          .to_set { [it.interface, it.type.id] }
          .then { |taken| ->(marker) { taken.include?([marker.interface, marker.type.id]) } }
      end

      def method_passed_in(declaration, name, registry)
        registry
          .lookup(declaration.symbol.interface)
          .functions
          .find { it.name == name }
          .constraints
          .then { it.any? && !generic?(declaration.applied_type) }
          .then { |takes_all| ->(_marker) { takes_all } }
      end

      def generic?(type)
        type.is_a?(AST::TypeVar) || children(type).any? { generic?(it) }
      end

      def calls(node, passed_in, registry)
        case node
        in AST::FunctionCall(
          callee: AST::VariableReference | AST::QualifiedAccess => callee,
          args:,
          dictionaries:,
        )
          charge(callee.symbol, dictionaries, passed_in, registry) +
            args.flat_map { calls(it, passed_in, registry) }

        in AST::VariableReference | AST::QualifiedAccess
          charge(node.symbol, node.dictionaries, passed_in, registry)

        else
          children(node).flat_map { calls(it, passed_in, registry) }
        end
      end

      def children(node)
        (node.members - AST::Node::BOILERPLATE_FIELDS)
          .flat_map { Array(node.public_send(it)) }
          .grep(AST::Node)
      end

      def charge(symbol, dictionaries, passed_in, registry)
        case symbol.is_a?(Symbol::ValueRef) ? registry.lookup(symbol) : symbol
        in Symbol::InterfaceFunction(interface:, name:)
          Dictionary.chosen(dictionaries.first, interface.qname, name, passed_in, registry) +
            handed_over(dictionaries.drop(1), passed_in, registry)

        else
          handed_over(dictionaries, passed_in, registry)
        end
      end

      def handed_over(dictionaries, passed_in, registry)
        dictionaries
          .compact
          .flat_map { Dictionary.chosen(it, it.interface, nil, passed_in, registry) }
      end
    end
  end
end
