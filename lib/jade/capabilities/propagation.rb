require 'jade/capabilities/reach'

module Jade
  module Capabilities
    module Propagation
      extend self

      def settle(nodes)
        absorb_until_settled(nodes, seed(nodes))
      end

      private

      def seed(nodes)
        nodes.to_h { |key, node| [key, Reach[node.atoms.to_h { [it, []] }, node.complete]] }
      end

      def absorb_until_settled(nodes, reach)
        loop do
          break reach if nodes.count { |key, node| absorb(reach, key, node) }.zero?
        end
      end

      def absorb(reach, key, node)
        node
          .edges
          .select { reach.key?(it) }
          .reduce(reach[key]) { |acc, callee| merge(acc, reach[callee], callee) }
          .then { it == reach[key] ? false : !!(reach[key] = it) }
      end

      def merge(into, from, callee)
        Reach[
          into.atoms.merge(shortened(into, from, callee)),
          into.complete && from.complete,
        ]
      end

      def shortened(into, from, callee)
        from
          .atoms
          .reject { |atom, path| already_shorter?(into.atoms[atom], path) }
          .transform_values { [callee] + it }
      end

      def already_shorter?(existing, path)
        existing && existing.size <= path.size + 1
      end
    end
  end
end
