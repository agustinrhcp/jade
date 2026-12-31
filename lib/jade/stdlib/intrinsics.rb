require 'jade/runtime'
require 'jade/symbol'
require 'jade/codegen/inlines'

module Jade
  module Stdlib
    module Intrinsics
      # A running app wants the implementations these files carry and not
      # the declarations, which are what read type annotations.
      def self.runtime_only!
        @runtime_only = true
      end

      def self.declaring!
        @runtime_only = false
      end

      def self.runtime_only?
        @runtime_only ||= false
      end

      # A second load of the same file would otherwise store every symbol
      # twice.
      def self.extended(base)
        base.instance_variable_set(:@symbols, nil)
      end

      def self.reload_for_declarations(files)
        return unless runtime_only?

        declaring!
        files.each { load "#{__dir__}/#{it}.rb" }
      end

      def runtime_only?
        Intrinsics.runtime_only?
      end

      def generate_entry(registry)
        @entry = entry
          .then { load_env(it, registry) }
      end

      def variant(name, of:, args: [])
        return if runtime_only?

        parent = @symbols
          &.find { it.is_a?(Symbol::Union) && it.name == of.to_s }

        union_ref = Symbol.type_ref(module_name, of.to_s)
        parsed_args = args.map { Symbol.parse(it) }

        variant_sym = Symbol::Variant.new(
          module_name:,
          name:        name.to_s,
          args:        parsed_args,
          union:       union_ref,
          decl_span:   nil,
        )

        constructor_sym = Symbol::Constructor.new(
          module_name:,
          name:        name.to_s,
          args:        parsed_args,
          parent:      union_ref,
          decl_span:   nil,
        )

        store(variant_sym)
        store(constructor_sym)

        if parent
          parent
            .with(variants: parent.variants + [variant_sym.to_ref])
            .then { @symbols[@symbols.index(parent)] = it }
        end
      end

      def union(name, *type_params, constructor: false)
        return if runtime_only?

        union_symbol = Symbol
          .union(name.to_s, type_params.map { Symbol.var(it, nil) }, [], nil)
          .with(module_name:)
          .tap { store(it) }

        if constructor
          Symbol.constructor(
            name.to_s,
            type_params.map { Symbol.var(it, nil) },
            union_symbol.to_ref,
            nil,
          )
            .with(module_name:)
            .then { store(it) }
        end
      end

      def function(name, params, ret, constraints: [], body: nil, private: false, effect: nil, &block)
        qualified_fn_name = "#{module_name}.#{name}"

        codegen = body || "Jade::Runtime.intr('#{qualified_fn_name}')"
        impl = runtime_impl(qualified_fn_name, params.size, block, body)

        return Runtime.register(qualified_fn_name, &impl) if runtime_only?

        Symbol
          .stdlib_function(
            name.to_s,
            params.transform_values { Symbol.parse(it) },
            Symbol.parse(ret),
            codegen,
            constraints:,
            effect:,
          )
          .with(module_name:)
          .tap { store(it) }
          .tap { private_names << name.to_s if private }
          .tap { Runtime.register(qualified_fn_name, &impl) }
      end

      # Private means defined but not exposed: codegen and `implementation`
      # resolve it, user modules cannot name it.
      def private_names
        @private_names ||= []
      end

      # Approach A: the inline template is the single source of truth for a
      # function's behaviour. A hand-written block always wins. With no block
      # and a `body:` codegen override the function is codegen/dictionary-only
      # (e.g. derived comparisons) and has no runtime entry. Otherwise the
      # runtime proc is synthesised from the same template codegen emits, so the
      # compiled and interpreted paths can't drift — and the absence of both a
      # block and an inline is a definition error, not a lazy runtime surprise.
      def runtime_impl(qualified_fn_name, arity, block, body)
        case [block, body]
        in [Proc => block, _] then block
        in [nil, nil]
          derive_runtime(qualified_fn_name, arity) ||
            fail("#{qualified_fn_name}: no runtime block and no inline to derive from")
        else nil
        end
      end

      # Evaluated at the top level — the same constant-resolution context the
      # template lands in when codegen splices it into compiled output — so a
      # bare `String` means `::String`, not `Jade::Stdlib::String`. Constants
      # resolve at call time, so there's no stdlib load-order constraint.
      def derive_runtime(qualified_fn_name, arity)
        Codegen::Inlines.for(qualified_fn_name).then do |template|
          next nil unless template

          args = Array.new(arity) { "a#{it}" }
          eval("->(#{args.join(', ')}) { #{template.call(*args)} }", TOPLEVEL_BINDING)
        end
      end

      def interface(name, type_param, functions, default: {})
        return if runtime_only?

        functions
          .map { |k, v| Symbol.parse(v).then { to_interface_function(name, k, it) }.with(module_name:) }
          .then { Symbol.interface(name, Symbol.parse(type_param), it, default, nil) }
          .with(module_name:)
          .then { store(it); it.functions.each { |fn| store(fn) } }
      end

      # Declares that a Jade type is backed by one or more native Ruby classes.
      # This auto-registers runtime dispatch for every implementation declared
      # after this call, so there's no need for manual Runtime.register_impl calls.
      #
      # Future direction: literals should eventually be wrapped in Jade's own
      # Data.define types (e.g. Int[value: 42]) and only unwrapped at interop
      # boundaries. That would make native_type unnecessary — implementation
      # declarations would cover both compile-time and runtime dispatch on their
      # own. It also opens up richer type definitions like:
      #   Int   = InternalInt | Overflow
      #   Float = InternalFloat | NaN | Infinity | NegInfinity
      # See Char for a preview of this direction: it's a distinct type from
      # String even though it's still backed by a Ruby String at runtime.
      def native_type(jade_type_name, *ruby_classes)
        @native_types ||= {}
        @native_types[jade_type_name.to_s] = ruby_classes
      end

      def implementation(interface_name, type, functions)
        return register_native_impls(interface_name, type, functions) if runtime_only?

        interface = imports
          .map(&:symbols)
          .then { [symbols, *it] }
          .flatten
          .find { it.is_a?(Symbol::Interface) && it.name == interface_name }

        interface_ref = interface ? interface.to_ref : interface_to_ref(interface_name)
        default = interface ? interface.default : {}
        type_ref = impl_type_ref(type)

        Symbol
          .implementation(
            interface_ref,
            type_ref,
            [],
            [],
            functions
              .transform_values { Symbol.value_ref(module_name, it) }
              .merge(default),
            [],
            nil,
          )
          .then { store(it) }

        register_native_impls(interface_name, type, functions)
      end

      # Dispatch on a native Ruby class is the only part of an
      # implementation a running app can use.
      def register_native_impls(interface_name, type, functions)
        return unless (ruby_classes = @native_types&.[](type))

        qualified_iface = "#{interface_to_ref(interface_name).module_name}.#{interface_name}"
        qualified_fns = functions.transform_values { "#{module_name}.#{it}" }
        ruby_classes.each { Runtime.register_impl(qualified_iface, it, qualified_fns) }
      end

      # Accepts both bare/qualified names ('Int', 'Basics.Int') and full type
      # expressions with vars ('Maybe(a)', 'Result(a, e)'). The impl record
      # stores only the constructor ref (matching the forward-declaration
      # convention at frontend/forward_declaration/implementation.rb:44).
      def impl_type_ref(type)
        Symbol.parse(type) => Symbol::TypeApplication(constructor:)
        constructor
      end

      def symbols
        @symbols || []
      end

      def entry
        @entry || symbols
          .reduce(Registry.entry(module_name)) do |acc, sym|
            acc.define(sym)
          end
          .with(exposes:)
          .then { resolve_imports(it) }
      end

      def import(module_name)
        return if runtime_only?

        @imports = imports + [module_name]
      end

      def imports
        @imports || []
      end

      def default_importing(imports)
        return if runtime_only?

        @default_imports = if imports == :*
          exposes
        else
          exposes.select { imports.include? it.name }
        end
      end

      def default_imports
        @default_imports || {}
      end

      def default_implementation(params:, body:)
        Symbol::StdlibImplementation[params, body]
      end

      private

      def exposes
        @symbols
          .reject { it.is_a?(Symbol::Implementation) }
          .reject { it.is_a?(Symbol::StdlibFunction) && private_names.include?(it.name) }
          .map { it.to_ref }
      end

      def resolve_imports(entry)
        # TODO: This is the same code from stdlib that auto imports stuff.
        imports
          .reduce(entry) do |acc, stdlib|
            ImportEntry
              .new(
                module_name: stdlib.entry.name,
                alias: stdlib.entry.name,
                unqualified_symbols: stdlib.default_imports,
                qualified_symbols: stdlib.entry.exposes,
                implicit: true,
              )
              .then { acc.import(it) }
          end
      end

      def store(symbol)
        @symbols ||= []
        @symbols.concat << symbol
      end



      def module_name
        "#{self.name.split('::').last}"
      end

      def load_env(entry, registry)
        Frontend::TypeChecking::Loader
          .load(entry, registry.add_module(entry))
          .then { entry.with(env: it) }
      end

      def interface_to_ref(interface)
        case interface
        in 'Eq' | 'Comparable' | 'Appendable' | 'Mappable' | 'Chainable' | 'Numeric'
          'Basics'

        in 'Decodable'
          'Decode'

        in 'Encodable'
          'Encode'

        in 'Show'
          'Show'
        end
          .then { Symbol.type_ref(it, interface.to_s) }
      end

      def to_interface_function(interface_name, fn_name, fn)
        params, return_type =
          case fn
          in Symbol::FunctionType then [fn.params, fn.return_type]
          else [[], fn]
          end

        Symbol.interface_function(
          fn_name,
          interface_to_ref(interface_name),
          params,
          return_type,
          nil,
        )
      end
    end
  end
end
