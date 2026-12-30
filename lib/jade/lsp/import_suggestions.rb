require 'jade/import_candidates'

module Jade
  module LSP
    module ImportSuggestions
      extend self

      Suggestion = Data.define(:title, :offset, :text)

      def from_missing_name(missing, entry, registry)
        ImportCandidates
          .from_missing_name(missing, entry, registry)
          .map { suggest(it, entry) }
      end

      private

      def suggest(import, entry)
        case import
        in ImportCandidates::NewImport
          insert(import, entry)

        in ImportCandidates::AddedItem
          widen(import, declaration(import, entry))

        in ImportCandidates::AddedAlias(as:)
          Suggestion[import.to_s, declaration(import, entry).range.end, " as #{as}"]
        end
      end

      def declaration(import, entry)
        entry
          .import_declarations
          .find { it.module_name == import.module_name }
      end

      def widen(import, declaration)
        case declaration.exposing
        in AST::ExposeNone
          Suggestion[
            import.to_s,
            (declaration.as || declaration).range.end,
            " exposing (#{import.item})",
          ]

        in AST::ExposeList(items:)
          case items.find { it.name == import.item.delete_suffix('(..)') }
          in nil
            Suggestion[import.to_s, items.first.range.begin, "#{import.item}, "]

          in AST::ExposeType(range:)
            Suggestion[import.to_s, range.end, '(..)']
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
