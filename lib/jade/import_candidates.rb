module Jade
  module ImportCandidates
    extend self

    Import = Data.define(:module_name, :as, :item) do
      def to_s
        [
          "import #{module_name}",
          as && "as #{as}",
          item && "exposing (#{item})",
        ]
          .compact
          .join(' ')
      end
    end

    def from_missing_name(missing, entry, registry)
      *qualifier, name = missing.name.split('.')

      importable_modules(entry, registry)
        .filter_map do |candidate|
          qualifier.empty? ?
            exposing(missing, candidate) :
            qualified(qualifier.join('.'), missing.with(name:), entry, candidate)
        end
    end

    private

    def importable_modules(entry, registry)
      imports = registry
        .memory
        .parsed
        .transform_values { |parsed| parsed.import_declarations.map(&:module_name) }

      registry
        .memory
        .compiled_entries
        .reject { transitive_imports([it.name], imports).include?(entry.name) }
        .select { on_disk?(it.source) }
        .sort_by(&:name)
        .then { it + stdlib_modules(registry) }
    end

    def stdlib_modules(registry)
      registry
        .modules
        .each_value
        .select { Stdlib.is_stdlib?(it) }
        .sort_by(&:name)
    end

    def on_disk?(source)
      File.exist?(File.join(source.root, source.uri))
    end

    def transitive_imports(names, imports)
      names
        .flat_map { imports.fetch(it, []) }
        .then { names | it }
        .then { it == names ? names : transitive_imports(it, imports) }
    end

    def qualified(qualifier, missing, entry, candidate)
      return if entry.imports.any? { it.alias == qualifier }
      return unless aliases(candidate.name).include?(qualifier)
      return unless exposed_ref(missing, candidate)

      candidate.name == qualifier ?
        Import[qualifier, nil, nil] :
        Import[candidate.name, qualifier, nil]
    end

    def aliases(module_name)
      module_name
        .split('.')
        .then { |parts| parts.each_index.map { parts.drop(it).join } }
        .then { [module_name, *it] }
    end

    def exposing(missing, candidate)
      exposed_item(missing, candidate)
        &.then { Import[candidate.name, nil, it] }
    end

    def exposed_item(missing, candidate)
      case missing
      in { kind: :constructor, name: }
        type_exposing(name, candidate)&.then { "#{it}(..)" }

      in { name: }
        name if exposed_ref(missing, candidate) in { module_name: ^(candidate.name) }
      end
    end

    def exposed_ref(missing, candidate)
      missing.kind == :type ?
        candidate.exposed_type(missing.name) :
        candidate.exposed_value(missing.name)
    end

    def type_exposing(constructor, candidate)
      candidate
        .defined_types
        .each_key
        .find do |type|
          candidate
            .exposed_type_variants(type)
            .to_a
            .any? { it.name == constructor }
        end
    end
  end
end
