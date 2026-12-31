module Jade
  module Frontend
    module TypeChecking
      module Constraints
        module Deriving
          module Show
            extend self
            include Helpers

            INTERFACE = 'Show.Show'

            def supports?(interface) = interface == INTERFACE

            def derive(constraint, registry, entry_name, &lookup)
              resolve_constraint(constraint, registry, entry_name, lookup)
            end

            private

            # List has no variants to walk, so it is matched by name here rather
            # than declared as an instance in the Show module. That is a stopgap:
            # a parameterised stdlib instance needs a registration path the DSL
            # does not have. Encodable hardcodes List and Maybe for the same
            # reason. Contained because derivation is private — see
            # vault jade/plans/jade-test-runner.md for the four layers involved.
            LIST = 'List.List'
            DICT = 'Dict.Dict'
            SET = 'Set.Set'

            def special_case(constraint, lookup)
              case constraint.type
              in Type::Function
                Ok[implementation(constraint, { 'show' => constant('<function>') })]

              in Type::Application(constructor: Type::Constructor(name: LIST), args: [inner])
                list_show(constraint, inner, lookup)

              in Type::Application(constructor: Type::Constructor(name: DICT), args: [key, value])
                container_show(constraint, [key, value], 'Dict.show_with', lookup)

              in Type::Application(constructor: Type::Constructor(name: SET), args: [inner])
                container_show(constraint, [inner], 'Set.show_with', lookup)

              else
                nil
              end
            end

            def list_show(constraint, inner, lookup)
              lookup
                .call(Type.constraint(INTERFACE, inner, constraint.origin))
                .and_then do |dep|
                  body = concat([
                    '[',
                    [:call, [:stdlib_fn, 'String.join'], [
                      [:call, [:stdlib_fn, 'List.map'], [[:var, 'list'], [:impl_arg, 0, 'show']]],
                      ', ',
                    ]],
                    ']',
                  ])

                  Symbol::DerivedFunction
                    .new(params: ['list'], body:)
                    .then { Ok[implementation(constraint, { 'show' => it }, deps: [dep])] }
                end
            end

            # Threads each element's own `show` into the stdlib function that
            # renders the container.
            def container_show(constraint, inners, fn, lookup)
              inners
                .map { lookup.call(Type.constraint(INTERFACE, it, constraint.origin)) }
                .then { Results.sequence(it) }
                .and_then do |deps|
                  args = deps.each_index.map { [:impl_arg, it, 'show'] } + [[:var, 'value']]

                  Symbol::DerivedFunction
                    .new(params: ['value'], body: [:call, [:stdlib_fn, fn], args])
                    .then { Ok[implementation(constraint, { 'show' => it }, deps:)] }
                end
            end


            def constant(text)
              Symbol::DerivedFunction.new(params: ['value'], body: text)
            end

            def concat(parts)
              [:call, [:stdlib_fn, 'String.concat'], [[:list, parts]]]
            end

            def shown(dict_index, expr)
              [:call, [:impl_arg, dict_index, 'show'], [expr]]
            end

            def derive_union(constraint, symbol, registry, lookup, entry_name)
              type_vars = symbol.type_params.map(&:name)
              index_map = type_vars.each_with_index.map.to_h
              variants  = symbol.variants.map { registry.lookup(it) }

              concrete = variants
                .flat_map { variant_arg_types(it, type_vars, registry) }
                .reject { it in Type::Var }
                .uniq

              return failed(constraint, entry_name) if variants.empty?

              concrete
                .map { lookup.call(Type.constraint(INTERFACE, it, constraint.origin)) }
                .then { Results.sequence(it) }
                .and_then do |deps|
                  cases = variants.map {
                    variant_case(it, index_map, concrete, registry)
                  }

                  show_fn = Symbol::DerivedFunction.new(
                    params: ['value'],
                    body: [:case, [:var, 'value'], cases],
                  )

                  Ok[union_impl(constraint, type_vars, concrete, show_fn, deps)]
                end
            end

            def union_impl(constraint, type_vars, concrete, show_fn, deps)
              return implementation(constraint, { 'show' => show_fn }, deps:) if type_vars.empty?

              Symbol::ImplementationTemplate.new(
                interface: Symbol.type_ref_from_qualified_name(constraint.interface),
                type: constraint.type,
                type_params: type_vars.map { Type.var(it) },
                constraints: union_constraints(constraint, type_vars, concrete),
                functions: { 'show' => show_fn },
              )
            end

            def variant_case(variant, index_map, concrete, registry)
              arg_types = variant_arg_types(variant, index_map.keys, registry)
              vars = arg_types.each_index.map { |i| "a#{i}" }
              name = variant.qualified_name.split('.').last
              pattern = [:constructor, variant.qualified_name, vars]

              return [pattern, [name]] if vars.empty?

              rendered = arg_types.each_with_index.map do |arg_type, i|
                idx =
                  case arg_type
                  in Type::Var(id:) then index_map[id]
                  else
                    index_map.size + concrete.index(arg_type)
                  end

                shown(idx, [:var, vars[i]])
              end

              parts = [name, '('] + intersperse(labelled(variant, rendered), ', ') + [')']

              [pattern, [concat(parts)]]
            end

            def labelled(variant, rendered)
              case variant.args
              in [Symbol::RecordType(fields:)]
                fields
                  .keys
                  .zip(rendered)
                  .map { |field, value| concat(["#{field}: ", value]) }
              else
                rendered
              end
            end

            def intersperse(items, separator)
              items.flat_map { [separator, it] }.drop(1)
            end

            def derive_struct(constraint, struct_sym, type_args, registry, lookup, entry_name)
              fields = struct_fields(struct_sym, type_args, registry)
              name = struct_sym.qualified_name.split('.').last

              resolve_field_deps(fields.map { |_, type| type }, lookup, constraint.origin)
                .and_then do |deps|
                  rendered = fields.each_with_index.map { |(field, _), idx|
                    [:call, [:stdlib_fn, 'String.concat'], [[:list, [
                      "#{field}: ",
                      shown(idx, [:access, [:var, 'value'], field.to_s]),
                    ]]]]
                  }

                  parts = [name, ' { '] + intersperse(rendered, ', ') + [' }']

                  Ok[record_impl(constraint, concat(parts), deps)]
                end
            end

            def derive_record(constraint, fields, lookup)
              resolve_field_deps(fields.values, lookup, constraint.origin)
                .and_then do |deps|
                  rendered = fields.keys.each_with_index.map { |field, idx|
                    [:call, [:stdlib_fn, 'String.concat'], [[:list, [
                      "#{field}: ",
                      shown(idx, [:access, [:var, 'value'], field.to_s]),
                    ]]]]
                  }

                  parts = ['{ '] + intersperse(rendered, ', ') + [' }']

                  Ok[record_impl(constraint, concat(parts), deps)]
                end
            end

            def record_impl(constraint, body, deps)
              Symbol::DerivedFunction
                .new(params: ['value'], body:)
                .then { implementation(constraint, { 'show' => it }, deps:) }
            end
          end
        end
      end
    end
  end
end
