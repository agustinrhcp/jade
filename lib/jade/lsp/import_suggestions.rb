require 'jade/import_candidates'

module Jade
  module LSP
    module ImportSuggestions
      extend self

      Suggestion = Data.define(:title, :offset, :text)

      def from_missing_name(missing, entry, registry)
        ImportCandidates
          .from_missing_name(missing, entry, registry)
          .filter_map { suggest(it, entry) }
      end

      private

      def suggest(import, entry)
        declaration = entry
          .import_declarations
          .find { it.module_name == import.module_name }

        case [declaration, import]
        in [nil, _]
          insert(import, entry)

        in [_, { item: String => item }]
          widen(declaration, item)

        in [{ as: nil }, { as: String => as }] unless full_name_used?(entry, import.module_name)
          Suggestion[
            "add as #{as} to import #{import.module_name}",
            declaration.range.end,
            " as #{as}",
          ]

        in [_, _]
          nil
        end
      end

      def full_name_used?(entry, module_name)
        entry
          .import_declarations
          .last
          .then { entry.source.text.byteslice(it.range.end..) }
          .include?("#{module_name}.")
      end

      def widen(declaration, item)
        title = "add #{item} to import #{declaration.module_name}"

        case declaration.exposing
        in AST::ExposeNone
          Suggestion[title, (declaration.as || declaration).range.end, " exposing (#{item})"]

        in AST::ExposeList(items:)
          case items.find { it.name == item.delete_suffix('(..)') }
          in nil then Suggestion[title, items.first.range.begin, "#{item}, "]
          in AST::ExposeType(range:) then Suggestion[title, range.end, '(..)']
          end
        end
      end

      def insert(import, entry)
        case entry.import_declarations
        in [*, last]
          Suggestion[import.to_s, line_end(last, entry.source), "\n#{import}"]

        in []
          Suggestion[import.to_s, line_end(entry.ast, entry.source), "\n\n#{import}\n"]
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
    end
  end
end
