module Jade
  module Frontend
    module SemanticAnalysis
      module Error
        class GenericPortImplementation < Jade::Error
          def initialize(entry, span, port:, fn_name:)
            super(entry:, span:)
            @port = port
            @fn_name = fn_name
          end

          def message
            "`#{@fn_name}` cannot be the port `#{@port}` itself, because its type has a type variable"
          end

          def label
            'a port with a type variable'
          end

          def notes
            [
              Jade::Diagnostics::Annotation[
                :help,
                "call it from a lambda: `#{@fn_name}: (x) -> { #{@port}(x) }`",
              ],
            ]
          end
        end
      end
    end
  end
end
