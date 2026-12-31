module Jade
  module Codegen
    module Helpers
      extend self

      def generate_many(nodes, registry, sep = ", ")
        nodes.map do
          next yield(it) if block_given?

          generate_node(it, registry)
        end.join(sep)
      end

      def to_qualified(module_name)
        base = module_name.gsub('.', '::')
        Stdlib.stdlib_name?(module_name) ? "Jade::#{base}" : base
      end

      # Inside `module Plan`, a bare `Plan::` resolves to whatever `Plan`
      # names there, which may be a type. `module X` is the only name that
      # cannot be rooted.
      def rooted(module_name)
        "::#{to_qualified(module_name)}"
      end

      def internal(module_name)
        "#{rooted(module_name)}::Internal"
      end

      def data_define(fields)
        return "Jade.nullary" if fields.empty?

        "Data.define(#{fields.map { ":#{it}" }.join(', ')})"
      end

      # Record literals resolve through the same registry, so two records
      # with the same keys compare equal however they were built.
      def record_class(keys)
        "Jade::Runtime.record(#{keys.map { ":#{it}" }.join(', ')})"
      end

      def generate_node(node, registry)
        Codegen.generate(node, registry)
      end

      def resolve_callee_symbol(callee, registry)
        case callee.symbol
        in Symbol::ValueRef => ref then registry.lookup(ref)
        in symbol then symbol
        end
      end

      def param_name(pattern, index = 0)
        case pattern
        in AST::Pattern::Binding(name:) then Names.local(name)
        in AST::Pattern::Wildcard then '_'
        else param_synthetic_name(index)
        end
      end

      def simple_pattern?(pattern)
        pattern.is_a?(AST::Pattern::Binding) || pattern.is_a?(AST::Pattern::Wildcard)
      end

      def param_synthetic_name(index)
        "__p#{index}__"
      end

      def impl_synthetic_name(interface, type, fn_name)
        [
          single_underscored(interface.name),
          flat_name(type),
          sanitized_name(fn_name),
        ]
          .join('__')
          .then { "__impl_#{it}__" }
      end

      def flat_name(type)
        "#{type.module_name.gsub('.', '_')}__#{single_underscored(type.name)}"
      end

      def single_underscored(name)
        name.gsub('_', '_1')
      end

      # `contains?` is a fine Jade name and not a fine Ruby one anywhere but
      # the end of a method name, which is not where these put it.
      def sanitized_name(name)
        name.gsub(/[^a-zA-Z0-9_]/) { |c| "x#{c.ord.to_s(16)}" }
      end

      def dict_synthetic_name(index)
        "__dict#{index}__"
      end

      def fn_impl_synthetic_name(name)
        sanitized_name(name)
          .then { "__#{it}__impl__" }
      end

      def fn_target_name(fn_sym, registry)
        return fn_sym.name if dict_constraints(fn_sym, registry).empty?

        fn_impl_synthetic_name(fn_sym.name)
      end

      def with_dict_params(constraints)
        constraints
          .each_with_index
          .to_h { |c, i| [[c.interface, c.type.id], dict_synthetic_name(i)] }
          .then { |env| Codegen.with_dict_env(env) { yield } }
          .then { |body| [constraints.each_index.map { dict_synthetic_name(it) }, body] }
      end

      def body_markers(node)
        return [] unless node.is_a?(AST::Node)

        node
          .deconstruct_keys(nil)
          .each_value
          .flat_map { marker_children(it) }
          .flat_map { body_markers(it) }
          .then { own_markers(node) + it }
      end

      def own_markers(node)
        return [] unless node.respond_to?(:dictionaries)

        node
          .dictionaries
          .select { it.is_a?(Type::Constraint) && it.type.is_a?(Type::Var) }
      end

      def marker_children(value)
        case value
        in Array then value.flat_map { marker_children(it) }
        in Hash then value.each_value.flat_map { marker_children(it) }
        in AST::Node then [value]
        else []
        end
      end

      def fn_constraints(fn_symbol, registry)
        env = registry.get(fn_symbol.module_name).env

        env
          .bindings[fn_symbol.qualified_name]
          .constraints
          .map { env.substitution.apply(it) }
      end

      # Subset of fn_constraints that need a runtime dict param: those whose
      # type is a bare Type::Var. Other constraints (e.g. Eq(Maybe(α)) where α
      # is unbound but the outer constructor is concrete) are resolved at
      # finalize via the impl table — no dict threaded for them.
      def dict_constraints(fn_symbol, registry)
        fn_constraints(fn_symbol, registry).select { |c| c.type.is_a?(Type::Var) }
      end

      # Ruby classes that back primitive Jade types. Mirrors stdlib's
      # `native_type` declarations so user impls on primitives register under
      # the right Ruby class. (Lifting this onto Symbol::Union itself is
      # tracked in plans/lift-native-types-into-symbol-table.md.)
      NATIVE_RUBY_CLASSES = {
        'Basics.Int' => ['Integer'],
        'Basics.Float' => ['Float'],
        'Basics.Bool' => ['TrueClass', 'FalseClass'],
        'String.String' => ['String'],
        'Char.Char' => ['String'],
      }.freeze

      # Returns the Ruby class names that values of `type_ref` may have at
      # runtime. Strings here go straight into emitted Ruby. Returns [] for
      # types that have no concrete runtime representation (interfaces).
      def ruby_classes_for_type(type_ref, registry)
        qname = type_ref.qualified_name
        return NATIVE_RUBY_CLASSES[qname] if NATIVE_RUBY_CLASSES.key?(qname)

        case registry.lookup(type_ref)
        in Symbol::Union(variants:)
          variants.map { "::#{to_qualified(it.qualified_name)}" }

        in Symbol::Struct
          ["::#{to_qualified(qname)}"]

        in Symbol::Interface
          []

        in other
          raise(UnrepresentableType, "`#{qname}` has no runtime form " \
                                     "(#{other.class}); this is a jade bug, " \
                                     'please report it')
        end
      end

    end
  end
end
