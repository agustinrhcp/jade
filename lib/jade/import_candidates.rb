module Jade
  module ImportCandidates
    extend self

    MAX_IMPORTS = 3

    NewImport = Data.define(:module_name, :as, :item) do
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

    AddedItem = Data.define(:module_name, :item) do
      def to_s
        "add #{item} to import #{module_name}"
      end
    end

    AddedAlias = Data.define(:module_name, :as) do
      def to_s
        "add as #{as} to import #{module_name}"
      end
    end

    def from_missing_name(missing, entry, registry)
      *qualifier, name = missing.name.split('.')

      (project_modules(registry) + stdlib_modules(registry))
        .filter_map do |candidate|
          qualifier.empty? ?
            exposing(missing, entry, candidate) :
            qualified(qualifier.join('.'), missing.with(name:), entry, candidate)
        end
        .then { reject_unusable(it, entry, registry) }
    end

    def add_help(diagnostic, registry)
      return diagnostic if diagnostic.missing_name.nil? || diagnostic.missing_name.explained

      registry
        .memory
        .compiled_entries
        .find { it.source == diagnostic.primary.source }
        .then { it ? from_missing_name(diagnostic.missing_name, it, registry) : [] }
        .first(MAX_IMPORTS)
        .then { it.empty? ? diagnostic : diagnostic.annotate(:help, it.join(' or ')) }
    end

    private

    def project_modules(registry)
      registry
        .memory
        .compiled_entries
        .sort_by(&:name)
    end

    def stdlib_modules(registry)
      registry
        .modules
        .each_value
        .select { Stdlib.is_stdlib?(it) }
        .sort_by(&:name)
    end

    def reject_unusable(imports, entry, registry)
      return [] if imports.empty?

      parsed = registry.memory.parsed
      graph = parsed.transform_values { it.import_declarations.map(&:module_name) }

      imports
        .reject { transitive_imports([it.module_name], graph).include?(entry.name) }
        .reject { deleted?(parsed[it.module_name]) }
    end

    def deleted?(parsed)
      parsed && !File.exist?(File.join(parsed.source.root, parsed.source.uri))
    end

    def transitive_imports(names, graph)
      names
        .flat_map { graph.fetch(it, []) }
        .then { names | it }
        .then { it == names ? names : transitive_imports(it, graph) }
    end

    def qualified(qualifier, missing, entry, candidate)
      return if entry.imports.any? { it.alias == qualifier }
      return unless aliases(candidate.name).include?(qualifier)
      return unless exposed_ref(missing, candidate)

      case declaration(entry, candidate)
      in nil
        NewImport[candidate.name, qualifier == candidate.name ? nil : qualifier, nil]

      in { as: nil } unless full_name_used?(entry, candidate)
        AddedAlias[candidate.name, qualifier]

      in AST::ImportDeclaration
        nil
      end
    end

    def aliases(module_name)
      module_name
        .split('.')
        .then { |parts| parts.each_index.map { parts.drop(it).join } }
        .then { [module_name, *it] }
    end

    def full_name_used?(entry, candidate)
      entry
        .import_declarations
        .last
        .then { entry.source.text.byteslice(it.range.end..) }
        .include?("#{candidate.name}.")
    end

    def exposing(missing, entry, candidate)
      item = exposed_item(missing, candidate)
      return unless item

      declaration(entry, candidate) ?
        AddedItem[candidate.name, item] :
        NewImport[candidate.name, nil, item]
    end

    def declaration(entry, candidate)
      entry
        .import_declarations
        .find { it.module_name == candidate.name }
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
