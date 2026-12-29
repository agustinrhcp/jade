module Jade
  module Codegen
    module Pattern
      module Constructor
        extend self
        extend Helpers

        def generate(node, registry)
          node => AST::Pattern::Constructor(symbol:, patterns:)
          qualified = class_name(node, registry)

          if keyed_variant?(registry.lookup(symbol))
            generate_keyed(qualified, patterns.first, registry)
          else
            generate_positional(qualified, patterns, registry)
          end
        end

        def class_name(node, registry)
          rooted(registry.lookup(node.symbol).qualified_name)
        end

        def readers(node, registry)
          case [keyed_variant?(registry.lookup(node.symbol)), node.patterns]
          in [true, [AST::Pattern::Record(fields:)]]
            fields.map { [".#{it.name}", it.pattern] }

          in [true, [whole]]
            [["", whole]]

          in [false, patterns]
            patterns.map.with_index(1) { |inner, i| ["._#{i}", inner] }
          end
        end

        private

        def keyed_variant?(constructor)
          constructor.args in [Symbol::RecordType]
        end

        def generate_positional(qualified, patterns, registry)
          patterns
            .map { generate_node(it, registry) }
            .join(', ')
            .then { it.empty? ? it : "(#{it})" }
            .then { "#{qualified}#{it}" }
        end

        # Keyed variants have a single inner pattern that conceptually matches
        # the record-shaped payload. The runtime class itself carries the
        # record's fields, so we project the pattern onto the variant directly:
        # binding/wildcard captures the whole instance; record patterns
        # destructure via Ruby's Data deconstruct_keys.
        def generate_keyed(qualified, pattern, registry)
          case pattern
          in AST::Pattern::Binding(name:)
            "#{qualified} => #{Names.local(name)}"

          in AST::Pattern::Wildcard
            qualified

          in AST::Pattern::Record(fields:)
            fields
              .map { generate_node(it, registry) }
              .join(', ')
              .then { "#{qualified}(#{it})" }
          end
        end
      end
    end
  end
end
