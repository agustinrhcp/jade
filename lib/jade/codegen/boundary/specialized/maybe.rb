module Jade
  module Codegen
    module Boundary
      module Specialized
        # `Maybe(t)` where `t` is itself specializable. Both decode and
        # encode bind the input via `.then` so a complex `value_expr`
        # (e.g. a full `Internal.X(...)` call) isn't re-evaluated. The
        # parameter is named: `it` would be the inner block's inside
        # `Boundary.at`, and the caller's argument if that is called `it`.
        module Maybe
          extend self

          def decode(type, input, registry, where = nil)
            inner = inner_of(type) or return nil
            elem = Specialized.decode_expr(inner, 'value', registry, where) or return nil

            "#{input}.then { |value| " \
              "value.nil? ? Jade::Maybe::Nothing[] : Jade::Maybe::Just[#{elem}] }"
          end

          def encode(type, value_expr, registry)
            inner_of(type)
              &.then { element_encoder(it, registry) }
              &.then { unwrap_expr(it, value_expr) }
          end

          def unwrap_expr(elem, value_expr)
            "#{value_expr}.then { |value| value.is_a?(::Jade::Maybe::Just) ? #{elem} : nil }"
          end

          # Never identity even when the element is: the Just still unwraps.
          def element_encoder(inner, registry)
            case Specialized.encode_expr(inner, 'value._1', registry)
            in :identity then 'value._1'
            in ::String => expr then expr
            in nil then nil
            end
          end

          def specializable?(type, registry, seen)
            inner = inner_of(type) or return false
            Specialized.specializable_field?(inner, registry, seen)
          end

          def inner_of(type)
            return nil unless Specialized.qname_of(type) == 'Maybe.Maybe'
            args = Specialized.args_of(type)
            args&.size == 1 ? args[0] : nil
          end
        end
      end
    end
  end
end
