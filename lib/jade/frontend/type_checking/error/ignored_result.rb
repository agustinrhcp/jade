module Jade
  module Frontend
    module TypeChecking
      module Error
        class IgnoredResult < Jade::Error
          def initialize(entry, span)
            super(entry:, span:)
          end

          def message
            'This `Result` is ignored, so an `Err` in it would be lost.'
          end

          def label
            'nothing reads this'
          end

          def notes
            [
              Jade::Diagnostics::Annotation[
                :help,
                'return it, match on it with `case`, or use `_ <- ...` in a ' \
                  'function that returns a `Result` to stop on an `Err`',
              ],
            ]
          end
        end
      end
    end
  end
end
