module Jade
  module Capabilities
    module Error
      class UnreachedEffect < Jade::Error
        attr_reader :candidates

        def initialize(entry, span, function:, capability:, candidates:)
          super(entry:, span:)
          @function = function
          @capability = capability
          @candidates = candidates
        end

        def message
          "`#{@function}` says it uses `#{@capability}`, but never reaches it"
        end

        def label
          'never reached'
        end

        def queried_name
          @capability
        end
      end
    end
  end
end
