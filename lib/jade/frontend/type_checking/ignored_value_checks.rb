module Jade
  module Frontend
    module TypeChecking
      module IgnoredValueChecks
        extend self

        def run(state)
          state
            .ignored_values
            .filter_map { |(range, type)| error_for(range, type, state.env) }
            .then { state.add_errors(it) }
        end

        private

        def error_for(range, type, env)
          case env.substitution.apply(type)
          in Type::Application(constructor: Type::Constructor(name: 'Task.Task'))
            Error::IgnoredTask.new(env.entry_name, range)

          in Type::Application(constructor: Type::Constructor(name: 'Result.Result'))
            Error::IgnoredResult.new(env.entry_name, range)

          else
            nil
          end
        end
      end
    end
  end
end
