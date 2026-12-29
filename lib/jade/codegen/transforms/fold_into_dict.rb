module Jade
  module Codegen
    module Transforms
      module FoldIntoDict
        extend self
        extend Helpers

        WRITES = {
          'Dict.insert' => ->(acc, key, value) { "#{acc}.entries[#{key}] = #{value}" },
          'Dict.remove' => ->(acc, key) { "#{acc}.entries.delete(#{key})" },
        }.freeze

        READS = %w[
          Dict.get
          Dict.member?
          Dict.empty?
          Dict.size
          Dict.keys
          Dict.values
          Dict.to_list
        ].freeze

        def try_for(callee, args, registry)
          return nil unless stdlib_function_name(callee, registry) == 'List.fold'
          return nil unless args in [
            items,
            initial,
            AST::Lambda(params: [AST::Pattern::Binding(name: acc), item], body:),
          ]
          return nil unless results(body).any? { write?(it, registry) }
          return nil unless builds_in_place?(body, acc, registry)

          generate(items, initial, acc, item, body, registry)
        end

        private

        def generate(items, initial, acc, item, body, registry)
          Pretty.brace_block(
            "#{generate_node(items, registry)}.each_with_object(#{own_copy(initial, registry)})",
            [param_name(item), Names.local(acc)].join(', '),
            [*destructured(item, registry), emit(body, acc, registry)].join("\n"),
          )
        end

        def destructured(item, registry)
          return [] if simple_pattern?(item)

          ["#{param_name(item)} => #{generate_node(item, registry)}"]
        end

        def own_copy(initial, registry)
          generate_node(initial, registry)
            .then { empty_dict?(initial, registry) ? it : "Jade::Dict::Dict[#{it}.entries.dup]" }
        end

        def emit(node, acc, registry)
          case node
          in AST::VariableReference
            Names.local(acc)

          in AST::Grouping(expression:)
            emit(expression, acc, registry)

          in AST::Body(expressions: [*leading, last])
            leading
              .map { generate_node(it, registry) }
              .then { [*it, emit(last, acc, registry)].join("\n") }

          in AST::IfThenElse(condition:, if_branch:, else_branch:)
            [
              "if (#{generate_node(condition, registry)})",
              Pretty.indent(emit(if_branch, acc, registry)),
              "else",
              Pretty.indent(emit(else_branch, acc, registry)),
              "end",
            ].join("\n")

          in AST::CaseOf
            CaseOf.generate(node, registry) { emit(it, acc, registry) }

          in AST::FunctionCall(args: [target, *])
            [
              *(emit(target, acc, registry) unless reference?(target, acc)),
              emit_write(node, acc, registry),
            ].join("\n")
          end
        end

        def emit_write(node, acc, registry)
          node => AST::FunctionCall(callee:, args: [_, *rest])

          WRITES
            .fetch(stdlib_function_name(callee, registry))
            .call(Names.local(acc), *rest.map { generate_node(it, registry) })
        end

        def builds_in_place?(node, acc, registry)
          case node
          in AST::VariableReference
            reference?(node, acc)

          in AST::Grouping(expression:)
            builds_in_place?(expression, acc, registry)

          in AST::Body(expressions: [*leading, last])
            leading.all? { only_reads?(it, acc, registry) } &&
              builds_in_place?(last, acc, registry)

          in AST::IfThenElse(condition:, if_branch:, else_branch:)
            only_reads?(condition, acc, registry) &&
              builds_in_place?(if_branch, acc, registry) &&
              builds_in_place?(else_branch, acc, registry)

          in AST::CaseOf(expression:, branches:)
            only_reads?(expression, acc, registry) &&
              branches.all? { builds_in_place?(it.body, acc, registry) }

          in AST::FunctionCall(args: [target, *rest]) if write?(node, registry)
            if reference?(target, acc)
              rest.all? { only_reads?(it, acc, registry) }
            else
              builds_in_place?(target, acc, registry) &&
                rest.none? { mentions?(it, acc) }
            end

          else
            false
          end
        end

        def only_reads?(node, acc, registry)
          case node
          in AST::FunctionCall(args: [_, *rest]) if read?(node, acc, registry)
            rest.all? { only_reads?(it, acc, registry) }

          in AST::VariableReference
            !reference?(node, acc)

          in AST::Lambda
            !mentions?(node, acc)

          else
            SelfCall.child_nodes(node).all? { only_reads?(it, acc, registry) }
          end
        end

        def results(node)
          case node
          in AST::Grouping(expression:)
            results(expression)

          in AST::Body(expressions: [*, last])
            results(last)

          in AST::IfThenElse(if_branch:, else_branch:)
            [if_branch, else_branch].flat_map { results(it) }

          in AST::CaseOf(branches:)
            branches.flat_map { results(it.body) }

          else
            [node]
          end
        end

        def mentions?(node, acc)
          reference?(node, acc) ||
            SelfCall.child_nodes(node).any? { mentions?(it, acc) }
        end

        def reference?(node, name)
          node in AST::VariableReference(name: ^name)
        end

        def write?(node, registry)
          node.is_a?(AST::FunctionCall) &&
            WRITES.key?(stdlib_function_name(node.callee, registry))
        end

        def read?(node, acc, registry)
          reference?(node.args.first, acc) &&
            READS.include?(stdlib_function_name(node.callee, registry))
        end

        def empty_dict?(node, registry)
          case node
          in AST::QualifiedAccess | AST::VariableReference
            stdlib_function_name(node, registry) == 'Dict.empty'

          in AST::FunctionCall(callee:, args: [])
            empty_dict?(callee, registry)

          else
            false
          end
        end

        def stdlib_function_name(callee, registry)
          case resolve_callee_symbol(callee, registry)
          in Symbol::StdlibFunction => fn then fn.qualified_name
          else nil
          end
        end
      end
    end
  end
end
