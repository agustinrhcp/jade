module Jade
  module LSP
    module ImportSuggestions
      extend self

      Suggestion = Data.define(:title, :offset, :text)

      def from_missing_name(missing, entry, registry)
        *qualifier, name = missing.name.split('.')

        candidates(entry, registry)
          .filter_map do |candidate|
            qualifier.empty? ?
              expose(missing, entry, candidate) :
              qualify(qualifier.join('.'), missing.with(name:), entry, candidate)
          end
      end

      private

      def candidates(entry, registry)
        imports = registry
          .memory
          .parsed
          .transform_values { |parsed| import_declarations(parsed).map(&:module_name) }

        registry
          .memory
          .compiled_entries
          .reject { transitive_imports([it.name], imports).include?(entry.name) }
          .select { on_disk?(it.source) }
          .sort_by(&:name)
          .then { it + stdlib_entries(registry) }
      end

      def stdlib_entries(registry)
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

      def qualify(qualifier, missing, entry, candidate)
        return if entry.imports.any? { it.alias == qualifier }
        return unless aliases(candidate.name).include?(qualifier)
        return unless exposed_ref(missing, candidate)

        case import_declaration(entry, candidate)
        in nil if candidate.name == qualifier
          insert_import(entry, "import #{qualifier}")

        in nil
          insert_import(entry, "import #{candidate.name} as #{qualifier}")

        in AST::ImportDeclaration(as: nil, range:) unless full_name_used?(entry, candidate)
          Suggestion[
            "add as #{qualifier} to import #{candidate.name}",
            range.end,
            " as #{qualifier}",
          ]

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
        import_declarations(entry)
          .last
          .then { entry.source.text.byteslice(it.range.end..) }
          .include?("#{candidate.name}.")
      end

      def expose(missing, entry, candidate)
        item = exposed_item(missing, candidate)
        return unless item

        case import_declaration(entry, candidate)
        in nil
          insert_import(entry, "import #{candidate.name} exposing (#{item})")

        in AST::ImportDeclaration => import
          widen(import, item)
        end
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

      def widen(import, item)
        title = "add #{item} to import #{import.module_name}"

        case import.exposing
        in AST::ExposeNone
          Suggestion[title, (import.as || import).range.end, " exposing (#{item})"]

        in AST::ExposeList(items:)
          case items.find { it.name == item.delete_suffix('(..)') }
          in nil then Suggestion[title, items.first.range.begin, "#{item}, "]
          in AST::ExposeType(range:) then Suggestion[title, range.end, '(..)']
          end
        end
      end

      def insert_import(entry, line)
        case import_declarations(entry)
        in [*, last]
          Suggestion[line, line_end(last, entry.source), "\n#{line}"]

        in []
          Suggestion[line, line_end(entry.ast, entry.source), "\n\n#{line}\n"]
        end
      end

      def line_end(node, source)
        source.text.byteindex("\n", statement_end(node, source)) || source.text.bytesize
      end

      def statement_end(node, source)
        case node
        in { exposing: AST::ExposeAll | AST::ExposeList => exposing }
          closing_paren(source, exposing.range.begin)

        in AST::ImportDeclaration(as:, range:)
          (as || node).range.end

        in AST::Module(name:, range:)
          range.begin + name.bytesize
        end
      end

      def closing_paren(source, inside)
        Lexer
          .tokenize(source)
          .select { it.range.begin >= inside && %i[lparen rparen].include?(it.type) }
          .reduce(1) do |depth, token|
            next depth + 1 if token.type == :lparen
            break token.range.end if depth == 1

            depth - 1
          end
      end

      def import_declaration(entry, candidate)
        import_declarations(entry).find { it.module_name == candidate.name }
      end

      def import_declarations(entry)
        case entry.ast
        in AST::Module(body:) then body
        in AST::Body => body then body
        end
          .expressions
          .grep(AST::ImportDeclaration)
      end
    end
  end
end
