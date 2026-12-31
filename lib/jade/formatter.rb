require 'jade/ast'
require 'jade/lexer'
require 'jade/parsing'
require 'jade/result'
require 'jade/frontend/comment_attacher'
require 'jade/formatter/error'
require 'jade/formatter/helper'
require 'jade/formatter/pattern'
require 'jade/formatter/type'
require 'jade/formatter/exposing'
require 'jade/formatter/capability_name'
require 'jade/formatter/leaves'
require 'jade/formatter/accesses'
require 'jade/formatter/bindings'
require 'jade/formatter/calls'
require 'jade/formatter/collections'
require 'jade/formatter/declarations'
require 'jade/formatter/module_node'
require 'jade/formatter/body'
require 'jade/formatter/function_declaration'
require 'jade/formatter/lambda'
require 'jade/formatter/infix_application'
require 'jade/formatter/if_then_else'
require 'jade/formatter/case_of'
require 'jade/formatter/case_of_branch'

module Jade
  module Formatter
    extend self
    extend Helper

    # Constants live at the top-level module so unqualified references
    # resolve via Ruby's lexical-scope constant lookup from any nested
    # per-node module (which only `extend`s Helper — `extend` doesn't
    # bring constants in).
    INDENT     = "  "
    LINE_LIMIT = 80

    def format(node, comments:, source:, indent: 0)
      Frontend::CommentAttacher
        .attach(node, comments, source)
        .then { format_node(it, indent:, source:) }
    end

    def format_source(source)
      parse(source).and_then do |(ast, comments)|
        formatted = format(ast, comments:, source:) + "\n"

        keep_comments(source, comments, formatted)
          .and_then { reformat(source.uri, it) }
          .and_then { keep_comments(source, comments, it) }
          .map { formatted }
      end
    end

    private

    def parse(source)
      Parsing.parse(Lexer.tokenize(source), source:)
    end

    def reformat(uri, text)
      source = Source.new(uri:, text:)

      parse(source)
        .map { |(ast, comments)| format(ast, comments:, source:) + "\n" }
        .map_error { BrokenOutputError.new(uri, cause: it) }
    end

    def keep_comments(source, comments, formatted)
      kept = Lexer
        .tokenize(Source.new(uri: source.uri, text: formatted))
        .select { it.type == :comment }

      case comments.zip(kept).find { |before, after| before.value != after&.value }
      in nil
        Ok[formatted]

      in [{ range:, value: }, _]
        Err[LostCommentError.new(source.uri, range, comment: value)]
      end
    end
  end
end
