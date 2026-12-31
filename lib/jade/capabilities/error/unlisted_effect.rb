module Jade
  module Capabilities
    module Error
      class UnlistedEffect < Jade::Error
        def initialize(entry, span, function:, capability:, route:)
          super(entry:, span:)
          @function = function
          @capability = capability
          @route = route
        end

        def message
          "`#{@function}` reaches `#{@capability}`, but its `uses` does not list it"
        end

        def label
          "does not list `#{@capability}`"
        end

        def notes
          [Jade::Diagnostics::Annotation[:note, "it gets there through #{@route}"]]
        end
      end
    end
  end
end
