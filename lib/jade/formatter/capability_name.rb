module Jade
  module Formatter
    module CapabilityName
      extend self

      def format(node, indent:, source:)
        [*node.path, node.name].join('.')
      end
    end
  end
end
