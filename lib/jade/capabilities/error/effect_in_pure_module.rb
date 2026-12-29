module Jade
  module Capabilities
    module Error
      class EffectInPureModule < Jade::Error
        def initialize(entry, span, function:, capability:, route:)
          super(entry:, span:)
          @function = function
          @capability = capability
          @route = route
        end

        def message
          "`#{@function}` reaches `#{@capability}`, but its module says `uses ()`"
        end

        def label
          'has an effect'
        end

        def notes
          [Jade::Diagnostics::Annotation[:note, "it gets there through #{@route}"]]
        end
      end
    end
  end
end
