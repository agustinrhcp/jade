module Jade
  module Codegen
    module Transforms
      module CurriedConstructor
        extend self
        extend Helpers

        def try_for(node, registry)
          case unwrap(node)
          in [
            [_, _, *] => names,
            AST::FunctionCall(callee: AST::ConstructorReference(symbol:), args:),
          ] if names == args.map { it.is_a?(AST::VariableReference) && it.name }
            registry
              .lookup(symbol)
              .then { "Jade::Runtime.curry(::#{to_qualified(it.qualified_name)}, #{names.length})" }

          else
            nil
          end
        end

        private

        def unwrap(node)
          case node
          in AST::Lambda(
            params: [AST::Pattern::Binding(name:)],
            body: AST::Body(expressions: [inner]),
          )
            unwrap(inner) => [names, body]
            [[name, *names], body]

          else
            [[], node]
          end
        end
      end
    end
  end
end
