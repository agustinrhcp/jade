require 'jade/capabilities/dispatch'
require 'jade/capabilities/function_nodes'
require 'jade/capabilities/reach'
require 'jade/capabilities/visibility'

module Jade
  module Capabilities
    Graph = Data.define(:registry, :nodes, :implementations, :visible) do
      def self.from_registry(registry)
        memory = collect_calls(registry)

        new(
          registry: registry.with(memory:),
          nodes: registry
            .modules
            .each_value
            .map { memory.find_calls(it) }
            .then { {}.merge(*it) },
          implementations: registry.implementations.each_value.group_by { it.interface.qname },
          visible: Visibility.by_module(registry),
        )
      end

      def self.collect_calls(registry)
        registry
          .modules
          .each_value
          .reject { registry.memory.find_calls(it) }
          .reduce(registry.memory) { |memory, entry| memory.remember_calls(entry, calls_in(entry, registry)) }
      end

      def self.calls_in(entry, registry)
        (FunctionNodes.nodes(entry, registry) + Dispatch.nodes(entry, registry))
          .group_by(&:first)
          .transform_values { |rows| rows.flat_map(&:last).uniq }
      end

      private_class_method :collect_calls, :calls_in

      def reach(key)
        explore(visible.fetch(key.first), { key => [] }, ::Set[key], Reach.pure)
      end

      private

      def explore(modules, frontier, seen, reach)
        return reach if frontier.empty?

        found = frontier.flat_map do |key, path|
          contributions(key, modules).map { |kind, value| [kind, value, path] }
        end

        next_up = found
          .select { |kind, key, _| kind == :edge && !seen.include?(key) }
          .uniq { |_, key, _| key }
          .to_h { |_, key, path| [key, key.is_a?(Dictionary::Candidates) ? path : path + [key]] }

        explore(modules, next_up, seen | next_up.keys, reach.extend_with(found))
      end

      def contributions(key, modules)
        case key
        in Dictionary::Candidates then Dictionary.expand(key, self, modules)
        in Array | Dictionary::Method then nodes.fetch(key)
        end
      end
    end
  end
end
