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
                'in a function that returns a `Result`, `_ <- ...` stops on an ' \
                  '`Err`. `_ = ...` ignores it on purpose',
              ],
            ]
          end
        end
      end
    end
  end
end
