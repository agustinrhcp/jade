module Jade
  module Capabilities
    module FunctionNodes
      extend self

      PROPAGATING = ::Set[:called, :as_value].freeze

      def nodes(entry, registry)
        by_owner = references_by_owner(entry)

        entry
          .defined_values
          .each_value
          .select { it.is_a?(Symbol::Function) }
          .map { Capabilities.key_for(it) }
          .map do |key|
            by_owner
              .fetch(key, [])
              .flat_map { Capabilities.contributions(it.symbol_key, registry) }
              .then { [key, blind?(entry) ? it + [[:unknown, key]] : it] }
          end
      end

      def blind?(entry)
        entry.usage_index.nil? || entry.diagnostics.any_errors?
      end

      private

      def references_by_owner(entry)
        return {} unless entry.usage_index

        entry
          .usage_index
          .references
          .each_value
          .flat_map { it }
          .select { PROPAGATING.include?(it.kind) && it.owner }
          .group_by(&:owner)
      end
    end
  end
end
