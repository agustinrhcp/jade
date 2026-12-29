module Jade
  module Capabilities
    module Dictionary
      extend self

      Candidates = Data.define(:interface, :function)

      NONE_PASSED_IN = ->(_marker) { false }

      Method = Data.define(:module_name, :interface, :type, :function) do
        def first = module_name

        def to_s
          "#{interface.split('.').last}(#{type}).#{function}"
        end
      end

      def codecs(port, registry)
        [*port.decoders&.values, *port.encoders]
          .grep(Symbol::Implementation)
          .flat_map { whole(it, NONE_PASSED_IN, registry) }
      end

      def expand(candidates, graph, visible)
        graph
          .implementations
          .fetch(candidates.interface, [])
          .select { visible.include?(it.module_name) }
          .flat_map { run(it, candidates.function, NONE_PASSED_IN, graph.registry) }
      end

      def method_key(implementation, function)
        Method[
          implementation.module_name,
          implementation.interface.qname,
          implementation.type.qname,
          function,
        ]
      end

      def chosen(dictionary, interface, function, passed_in, registry)
        case dictionary
        in Symbol::Implementation => impl
          run(impl, function, passed_in, registry)

        in Type::Constraint => marker if passed_in.(marker)
          []

        in Type::Constraint | nil
          [[:edge, Candidates[interface, function]]]
        end
      end

      private

      def run(implementation, function, passed_in, registry)
        return whole(implementation, passed_in, registry) unless function

        method(implementation, function, passed_in, registry)
      end

      def whole(implementation, passed_in, registry)
        implementation
          .functions
          .keys
          .flat_map { method(implementation, it, passed_in, registry) }
          .then { it + dependencies(implementation, passed_in, registry) }
          .uniq
      end

      def method(implementation, function, passed_in, registry)
        case implementation.functions[function]
        in Symbol::ValueRef
          [[:edge, method_key(implementation, function)]]

        in Symbol::DerivedFunction(body:)
          named_functions(body, registry) + dependencies(implementation, passed_in, registry)

        in Symbol::StdlibImplementation(body:)
          implementation
            .functions
            .reject { |_, sibling| sibling.is_a?(Symbol::StdlibImplementation) }
            .keys
            .flat_map { method(implementation, it, passed_in, registry) }
            .then { it + named_functions(body, registry) }

        in Symbol::StdlibFunction | String | nil
          dependencies(implementation, passed_in, registry)
        end
      end

      def dependencies(implementation, passed_in, registry)
        (implementation.deps + open_constraints(implementation))
          .uniq
          .flat_map { chosen(it, it.interface, nil, passed_in, registry) }
      end

      def open_constraints(implementation)
        implementation
          .constraints
          .grep(Type::Constraint)
          .select { it.type.is_a?(Type::Var) }
      end

      def named_functions(body, registry)
        case body
        in [:fn, String => name, *]
          name
            .split('.')
            .then { |*path, function| [path.join('.'), function] }
            .then { Capabilities.contributions(it, registry) }

        in Array
          body.flat_map { named_functions(it, registry) }

        else
          []
        end
      end
    end
  end
end
