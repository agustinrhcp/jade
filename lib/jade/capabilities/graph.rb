require 'jade/capabilities/dispatch'
require 'jade/capabilities/function_nodes'
require 'jade/capabilities/reach'
require 'jade/capabilities/visibility'

module Jade
  module Capabilities
    Graph = Data.define(:registry, :nodes, :implementations, :visible) do
      def self.from_registry(registry)
        new(
          registry:,
          nodes: registry
            .modules
            .each_value
            .flat_map { FunctionNodes.nodes(it, registry) + Dispatch.nodes(it, registry) }
            .group_by(&:first)
            .transform_values { |rows| rows.flat_map(&:last).uniq },
          implementations: registry.implementations.each_value.group_by { it.interface.qname },
          visible: Visibility.by_module(registry),
        )
      end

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
