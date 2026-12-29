module Jade
  module Capabilities
    module Error
      class UnknownEffects < Jade::Error
        def initialize(entry, span, function:)
          super(entry:, span:)
          @function = function
        end

        def message
          "The `uses` covering `#{@function}` cannot be checked: " \
            'something it reaches did not compile'
        end

        def label
          'not checked'
        end
      end
    end
  end
end
