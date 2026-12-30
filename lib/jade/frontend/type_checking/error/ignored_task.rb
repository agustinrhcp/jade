module Jade
  module Frontend
    module TypeChecking
      module Error
        class IgnoredTask < Jade::Error
          def initialize(entry, span)
            super(entry:, span:)
          end

          def message
            'This `Task` is ignored, so it never runs.'
          end

          def label
            'nothing runs this'
          end

          def notes
            [
              Jade::Diagnostics::Annotation[
                :help,
                'in a function that returns a `Task`, `_ <- ...` runs it here. ' \
                  '`_ = ...` leaves it out on purpose',
              ],
            ]
          end
        end
      end
    end
  end
end
