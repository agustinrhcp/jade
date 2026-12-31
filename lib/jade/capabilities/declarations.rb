require 'jade/error'
require 'jade/capabilities'
require 'jade/capabilities/error/effect_in_pure_module'
require 'jade/capabilities/error/unknown_effects'
require 'jade/capabilities/error/unlisted_effect'
require 'jade/capabilities/error/unreached_effect'

module Jade
  module Capabilities
    module Declarations
      extend self

      Definition = Data.define(:key, :name, :span)

      def check(registry)
        registry
          .modules
          .each_value
          .select { declares?(it) }
          .then { it.empty? ? [registry, {}] : check_modules(it, registry) }
      end

      private

      def check_modules(entries, registry)
        visible = visible_entries(entries, registry)

        checked = entries
          .reject { registry.memory.find_uses(it.name, visible.fetch(it.name)) }
          .then { it.empty? ? registry : remember_errors(it, visible, Graph.from_registry(registry)) }

        entries
          .to_h { [it.name, checked.memory.find_uses(it.name, visible.fetch(it.name))] }
          .reject { |_, errors| errors.empty? }
          .then { [checked, it] }
      end

      def visible_entries(entries, registry)
        Visibility
          .by_module(registry)
          .slice(*entries.map(&:name))
          .transform_values { |names| names.map { registry.get(it) } }
      end

      def remember_errors(entries, visible, graph)
        entries
          .reduce(graph.registry.memory) do |memory, entry|
            memory.remember_uses(entry.name, visible.fetch(entry.name), errors_in(entry, graph))
          end
          .then { graph.registry.with(memory: it) }
      end

      def declares?(entry)
        entry.ast &&
          !entry.diagnostics.any_errors? &&
          (module_clause(entry) || functions(entry).any?(&:uses))
      end

      def module_clause(entry)
        case entry.ast
        in AST::Module(uses:) then uses
        in AST::Body then nil
        end
      end

      def expressions(entry)
        case entry.ast
        in AST::Module(body:) then body.expressions
        in AST::Body(expressions:) then expressions
        end
      end

      def functions(entry)
        expressions(entry).grep(AST::FunctionDeclaration)
      end

      def errors_in(entry, graph)
        function_errors(entry, graph) + module_errors(entry, graph)
      end

      def function_errors(entry, graph)
        functions(entry)
          .select(&:uses)
          .flat_map do |function|
            graph
              .reach([entry.name, function.name])
              .then { unlisted_errors(function, it, entry) + unreached_errors(function, it, entry) }
          end
      end

      def unlisted_errors(function, reach, entry)
        (reach.capabilities - listed(function).keys).map do |capability|
          Error::UnlistedEffect.new(
            entry.name,
            function.uses.range,
            function: function.name,
            capability:,
            route: route(reach, capability),
          )
        end
      end

      def unreached_errors(function, reach, entry)
        unless reach.complete
          return [unknown_effects_error(function.name, function.uses.range, entry)]
        end

        listed(function)
          .except(*reach.capabilities)
          .map do |capability, name|
            Error::UnreachedEffect.new(
              entry.name,
              name.range,
              function: function.name,
              capability:,
              candidates: reach.capabilities - listed(function).keys,
            )
          end
      end

      def listed(function)
        function.uses.names.to_h { [[*it.path, it.name].join('.'), it] }
      end

      def module_errors(entry, graph)
        return [] unless module_clause(entry)

        definitions(entry).flat_map { purity_errors(it, graph.reach(it.key), entry) }
      end

      def definitions(entry)
        expressions(entry).flat_map do |expression|
          case expression
          in AST::FunctionDeclaration(name:, range:, return_type:)
            [Definition[[entry.name, name], name, range.begin...return_type.range.end]]

          in AST::Implementation(functions:, symbol:)
            functions.map do |function|
              Dictionary
                .method_key(symbol, function.name)
                .then { Definition[it, it.to_s, function.range] }
            end

          else
            []
          end
        end
      end

      def purity_errors(definition, reach, entry)
        [
          *reach
            .capabilities
            .reject { reported_further_in?(reach, it, entry) }
            .map do |capability|
              Error::EffectInPureModule.new(
                entry.name,
                definition.span,
                function: definition.name,
                capability:,
                route: route(reach, capability),
              )
            end,
          *(reach.complete ? [] : [unknown_effects_error(definition.name, definition.span, entry)]),
        ]
      end

      def reported_further_in?(reach, capability, entry)
        reach
          .nearest(capability)
          .last
          .reject { compiled_lambda?(it) }
          .any? { it.first == entry.name }
      end

      def unknown_effects_error(name, span, entry)
        Error::UnknownEffects.new(entry.name, span, function: name)
      end

      def route(reach, capability)
        reach.nearest(capability) => [atom, path]

        path
          .reject { compiled_lambda?(it) }
          .map { it.is_a?(Dictionary::Method) ? it.to_s : it.join('.') }
          .then { [*it, atom.to_s].join(' -> ') }
      end

      def compiled_lambda?(key)
        key.is_a?(Array) && Codegen::Helpers.impl_synthetic_name?(key.last)
      end
    end
  end
end
