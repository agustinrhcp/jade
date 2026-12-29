module Jade
  module Frontend
    module SemanticAnalysis
      module ImplementationFunction
        extend self
        extend Helper

        def analyze(node, registry, scope, entry)
          node => AST::ImplementationFunction(fn:)

          Result
            .combine(node, scope:, fn: analyze_node(fn, registry, scope, entry))
            .add_errors(generic_port_errors(node, registry, entry))
        end

        private

        def generic_port_errors(node, registry, entry)
          return [] unless node.fn.is_a?(AST::VariableReference)

          case entry.lookup_value(node.fn.name)&.then { registry.lookup(it.to_ref) }
          in Symbol::InteropFunction(name:, constraints: [_, *])
            [Error::GenericPortImplementation.new(entry.name, node.fn.range, port: name, fn_name: node.name)]

          else
            []
          end
        end
      end
    end
  end
end
