module Jade
  Entry = Data.define(
    :name,
    :defined_values,
    :defined_types,
    :imports,
    :exposes,
    :ast,
    :source,
    :env,
    :generated,
    :implementations,
    :entry,
    :diagnostics,
    :usage_index,
  ) do

    def self.empty(name)
      new(
        name:,
        defined_values: {},
        defined_types: {},
        imports: ::Set[],
        exposes: ::Set[],
        ast: nil,
        source: nil,
        generated: nil,
        env: nil,
        implementations: {},
        entry: false,
        diagnostics: Diagnostics::List.empty,
        usage_index: nil,
      )
    end

    def expose(symbol)
      with(exposes: exposes + ::Set[symbol])
    end

    def import(import_entry)
      with(imports: imports + ::Set[import_entry])
    end

    def exposed_value(unqualified_name)
      exposes
        .find { it.is_a?(Symbol::ValueRef) && it.name == unqualified_name }
    end

    def exposed_type(unqualified_name)
      exposes
        .find { it.is_a?(Symbol::TypeRef) && it.name == unqualified_name }
    end

    def exposed_type_variants(unqualified_name)
      type_ref = exposes
        .find { it.is_a?(Symbol::TypeRef) && it.name == unqualified_name }

      return nil unless type_ref

      types[unqualified_name]
        .constructor_refs
        .then { it & exposes.to_a }
        .then { it.empty? ? nil : it }
    end

    def imported_values
      unqualified(Symbol::ValueRef)
    end

    def imported_types
      unqualified(Symbol::TypeRef)
    end

    def ambiguous_values
      ambiguous(Symbol::ValueRef)
    end

    def ambiguous_types
      ambiguous(Symbol::TypeRef)
    end

    def values
      imported_values.merge(defined_values)
    end

    def types
      imported_types.merge(defined_types)
    end

    def define(symbol)
      case symbol
      in Symbol::Union | Symbol::Struct | Symbol::Alias | Symbol::Interface
        add_defined_type(symbol)

      in Symbol::Implementation
        add_implementation(symbol)

      in Symbol::Function | Symbol::StdlibFunction |
        Symbol::Constructor | Symbol::Variant |
        Symbol::InteropFunction | Symbol::InterfaceFunction
        add_defined_value(symbol)
      end
    end

    def lookup_value(name)
      values[name]
    end

    def lookup_type(name)
      types[name]
    end

    def lookup_qualified_type(as, type_name)
      imports
        .find { it.alias == as }
        &.qualified_symbols&.find { it.is_a?(Symbol::TypeRef) && it.name == type_name }
    end

    def import_declarations
      case ast
      in AST::Module(body:) then body
      in AST::Body => body then body
      end
        .expressions
        .grep(AST::ImportDeclaration)
    end

    def path
      source.uri.gsub('.jd', '.rb')
    end

    # Source spans are stripped so unrelated edits (e.g. whitespace) shifting
    # one definition's span don't bust caches for consumers of others.
    def interface_digest(registry, dep_digests)
      [interface_snapshot(registry), dep_digests.sort]
        .then { Digest::SHA256.hexdigest(Marshal.dump(it)) }
    end

    private

    def unqualified(kind)
      imports
        .partition(&:implicit)
        .map { |group| refs(group, kind).to_h { [it.name, it] } }
        .then { |(implicit, explicit)| implicit.merge(explicit) }
    end

    def ambiguous(kind)
      imports
        .reject(&:implicit)
        .then { refs(it, kind) }
        .uniq(&:qualified_name)
        .group_by(&:name)
        .select { |_, candidates| candidates.size > 1 }
    end

    def refs(imports, kind)
      imports
        .flat_map(&:unqualified_symbols)
        .select { it.is_a?(kind) }
    end

    def interface_snapshot(registry)
      value_names = exposes.filter_map { it.is_a?(Symbol::ValueRef) ? it.name : nil }.sort
      type_names  = exposes.filter_map { it.is_a?(Symbol::TypeRef)  ? it.name : nil }.sort
      constructors = defined_values
        .select { |_, value| value.is_a?(Symbol::Variant) || value.is_a?(Symbol::Constructor) }

      [
        value_names,
        type_names,
        value_names.map { ModuleLoader::Normalize.apply(defined_values[it]) },
        normalized(defined_types),
        normalized(constructors),
        implementations.keys.sort.map { [it, ModuleLoader::Normalize.apply(implementations[it])] },
        compiled_interface(value_names, registry),
      ]
    end

    def normalized(symbols)
      symbols
        .sort
        .map { |name, symbol| [name, ModuleLoader::Normalize.apply(symbol)] }
    end

    def compiled_interface(value_names, registry)
      return [] if diagnostics.any_errors?

      [implementation_targets(registry), value_names.map { inferred_constraints(it) }]
    end

    def inferred_constraints(value_name)
      case defined_values[value_name]
      in Symbol::Function => function
        scheme = env.bindings[function.qualified_name]
        type = env.substitution.apply(scheme.type)
        positions = type.unbound_vars.map(&:id).uniq

        scheme
          .constraints
          .map { env.substitution.apply(it) }
          .map do |constraint|
            case constraint.type
            in Type::Var(id:) then [constraint.interface, positions.index(id)]
            else [constraint.interface, constraint.type.to_s]
            end
          end

      else
        []
      end
    end

    def implementation_targets(registry)
      implementations
        .sort
        .flat_map { |_, implementation| implementation.functions.values }
        .grep(Symbol::ValueRef)
        .map { ModuleLoader::Normalize.apply(registry.lookup(it)) }
    end

    def add_implementation(symbol)
      symbol
        .with(module_name: name)
        .then { implementations.merge([it.interface.qualified_name, it.type.qualified_name] => it) }
        .then { with(implementations: it) }
    end

    def add_defined_value(symbol)
      symbol
        .with(module_name: name)
        .then { with(defined_values: defined_values.merge(it.name => it)) }
    end

    def add_defined_type(symbol)
      case symbol
      in Symbol::Union
        symbol
          .with(
            module_name: name,
            variants: symbol.variants.map { it.with(module_name: name) },
          )

      in Symbol::Interface(functions:)
        symbol
          .with(module_name: name)
          .with(functions: functions.map { it.with(module_name: name) })

      else
        symbol.with(module_name: name)
      end
        .then { with(defined_types: defined_types.merge(it.name => it)) }
    end
  end
end
