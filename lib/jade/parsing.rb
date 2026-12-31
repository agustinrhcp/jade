require 'jade/result'

require 'jade/parsing/combinators'
require 'jade/parsing/error'
require 'jade/parsing/token'
require 'jade/parsing/type'

module Jade
  module Parsing
    extend self
    include Combinators
    include Token
    include Type
    extend Combinators::Dsl

    FunctionCallPostfix = Data.define(:lparen, :args, :rparen) do
      def apply(node)
        AST.function_call.call(node, lparen, args, rparen)
      end
    end

    KeyedCallPostfix = Data.define(:lparen, :fields, :rparen) do
      def apply(node)
        AST.keyed_call.call(node, lparen, fields, rparen)
      end
    end

    MemberAccessPostfix = Data.define(:dot, :identifier) do
      def apply(node)
        AST.member_access.call(node, dot, identifier)
      end
    end

    # Tokens that start a top-level declaration. The recovering parser skips
    # to one of these (or EOF) when it can't make progress in tolerant mode.
    TOP_LEVEL_SYNC = %i[def type struct import uses implements interface module].freeze

    def parse(tokens, source:, parser: program, tolerant: false)
      comments = tokens.select { it.type == :comment }
      state = State.new(
        tokens:    tokens.reject { it.type == :comment },
        entry:    source.uri,
        tolerant:,
        source:,
      )

      result = parser.call(state)

      if tolerant
        # Tolerant mode: always Ok. Returns (ast, comments, diagnostics).
        case result
        in Ok([ast, end_state])
          Ok[[ast, comments, end_state.diagnostics]]

        in Err([err, err_state])
          diagnostics = err_state.diagnostics.add(error_to_diagnostic(err))
          Ok[[nil, comments, diagnostics]]
        end
      else
        result
          .and_then { |(ast, end_state)|
            end_state.eof? ?
              Ok[[ast, end_state]] :
              end_state.current.then { |tok|
                Err[[
                  UnexpectedTokenError.new(
                    entry:    end_state.entry,
                    span:     tok.range,
                    actual:   tok,
                    expected: "end of input",
                  ),
                  end_state,
                ]]
              }
          }
          .map { [it.first, comments] }
          .map_error(&:first)
      end
    end

    parser(:module_) {
      (
        type(:module).skip >>
        (
          module_name >>
          exposing >>
          optional(uses_nothing) >>
          program_body
        ).commit
      ).map(&AST.module_)
    }

    parser(:program) { module_ | program_body }

    parser(:program_body) {
      (declaration | statement).expecting('a declaration or an expression').then { |item|
        P.new do |state|
          (
            state.tolerant ?
              recovering_sequence(item, sync_types: TOP_LEVEL_SYNC) :
              sequence(item)
          )
            .map(&AST.body)
            .call(state)
        end
      }
    }

    parser(:statement) { (bind | assign | expression).expecting('an expression') }

    parser(:declaration) {
      function_declaration | type_alias_declaration | type_declaration | import_declaration |
        interop_import_declaration | struct_declaration | implementation | interface_declaration
    }

    parser(:expression) {
      (
        (case_of | if_then_else | lambda | infix_expression) >>
          optional(ternary_tail, default: [nil, nil])
      ).map(&AST.maybe_ternary)
    }

    # Right-associative: ternary in `b` extends (`a ? b : c ? d : e` →
    # `a ? b : (c ? d : e)`); ternary in `a` doesn't because that side
    # is parsed by `infix_expression`, which stops before `?`.
    parser(:ternary_tail, private: true) {
      type(:question).skip >>
        (
          lazy { expression } >>
          type(:colon).skip >>
          lazy { expression }
        ).commit
        .parsing("ternary")
    }

    parser(:tuple) {
      (
        type(:lparen) >>
          function_call_arg >>
          type(:comma).skip >>
          comma_sequence(function_call_arg) >>
          type(:rparen)
      ).map(&AST.tuple)
    }

    parser(:grouping) {
      (type(:lparen) >> lazy { expression } >> type(:rparen)).map(&AST.grouping)
    }

    parser(:infix_expression) {
      (primary >> many(operator >> primary))
        .map do |(head, *tail)|
          tail.reduce(head) do |left, (op, right)|
            AST.infix_application.call(left, op, right)
          end
        end
    }

    parser(:lambda) {
      (
        (
          (type(:lparen) >>
            (comma_sequence(assignment_pattern) | empty_comma_list) >>
            type(:rparen).skip >>
            type(:arrow).skip) |
          type(:arrow).map { [it, Parsing::Combinators::CommaList.empty] }
        ) >>
          type(:lbrace).skip >>
          body >>
          type(:rbrace)
      ).map(&AST.lambda)
    }

    parser(:if_then_else) {
      (
        type(:if) >>
          (
            lazy { expression } >>
            type(:then).skip >>
            body >>
            type(:else).skip >>
            body >>
            type(:end)
          ).commit
      ).map(&AST.if_then_else)
       .parsing("if/then/else")
       .spanning_empty_body
    }

    parser(:case_of) {
      (
        type(:case) >>
          (
            lazy { expression } >>
            many(case_of_branch).map { [it] } >>
            optional(case_else_branch, default: nil) >>
            type(:end)
          ).commit
      ).map(&AST.case_of)
       .parsing("case")
       .spanning_empty_body
    }

    # `then` is optional before a branch body. The formatter emits it for
    # inline single-expression branches and strips it for multi-statement
    # bodies. The catch — `in <pat> "12"` (body on the same source line
    # as `in`, no `then`) is almost always a forgotten `then`, so we
    # raise a targeted error instead of silently treating it as a body.
    # `else` doesn't get the same check: `else <expr>` is the natural
    # inline form (no `then` keyword on else-branches).
    parser(:case_of_branch) {
      P.new do |state|
        in_tok = state.current
        next type(:in).call(state) unless in_tok&.type == :in

        pattern.call(state.advance).and_then do |(pat, s)|
          checked_branch_body(in_tok).call(s).map do |(body_node, s2)|
            [AST.case_of_branch.call([in_tok, pat, body_node]), s2]
          end
        end
      end
    }

    parser(:case_else_branch) {
      P.new do |state|
        else_tok = state.current
        next type(:else).call(state) unless else_tok&.type == :else

        body_after_optional_then(state.advance).map do |(body_node, s)|
          [AST.case_else_branch.call([else_tok, body_node]), s]
        end
      end
    }

    def body_after_optional_then(state)
      state.current&.type == :then ? body.call(state.advance) : body.call(state)
    end

    def empty_body?(state)
      state.position.positive? &&
        !state.eof? &&
        BODY_TERMINATORS.include?(state.current.type)
    end

    # Widened to the whole construct by `spanning_empty_body`.
    def empty_body_start(state)
      state
        .tokens[state.position - 1]
        .range
        .end
        .then { it...(it + 1) }
    end

    def checked_branch_body(in_tok)
      P.new do |state|
        next body.call(state.advance) if state.current&.type == :then

        next_tok = state.current
        if next_tok && state.same_line?(in_tok.range.begin, next_tok.range.begin)
          next Err[[
            MissingThenError.new(
              entry:    state.entry,
              span:     next_tok.range,
              actual:   next_tok,
              expected: :then,
              committed: true,
            ),
            state,
          ]]
        end

        body.call(state)
      end
    end

    parser(:pattern) {
      wildcard_pattern | list_pattern | range_pattern | literal_pattern |
        binding_pattern | constructor_pattern | tuple_pattern | record_pattern
    }

    # Tried ahead of `literal_pattern`, which would otherwise take the lower
    # bound and leave the `..` stranded.
    parser(:range_pattern) {
      ((range_bound >> type(:dotdot) >> upper_bound).map(&AST.range_pattern)) |
        ((type(:dotdot) >> range_bound).map(&AST.unbounded_below_pattern)) |
        non_literal_lower_bound
    }

    parser(:non_literal_lower_bound, private: true) {
      P.new do |state|
        bound = state.current

        next not_a_range(state) unless bound&.type == :identifier
        next not_a_range(state) unless state.advance.current&.type == :dotdot

        Err[[non_literal_bound(state, bound), state]]
      end
    }

    parser(:range_bound, private: true) {
      negative_literal | int | float | char | string
    }

    # A branch whose body is on the next line has no `then` to stop at, so an
    # open range would otherwise take the first line of the body as its upper
    # bound.
    parser(:upper_bound, private: true) {
      P.new do |state|
        next Ok[[nil, state]] if state.eof?
        next Ok[[nil, state]] unless state.same_line?(
          state.tokens[state.position - 1].range.begin,
          state.current.range.begin,
        )

        bound = state.current
        next Err[[non_literal_bound(state, bound), state]] if bound.type == :identifier

        optional(range_bound).call(state)
      end
    }

    def not_a_range(state)
      UnexpectedTokenError
        .new(
          entry: state.entry,
          span: state.current&.range || (0...0),
          actual: state.current,
          expected: :int,
        )
        .then { Err[[it, state]] }
    end

    def non_literal_bound(state, token)
      NonLiteralRangeBoundError.new(
        entry: state.entry,
        span: token.range,
        actual: token,
        expected: :int,
        committed: true,
      )
    end

    parser(:tuple_pattern) {
      (
        type(:lparen) >>
          lazy { pattern } >>
          type(:comma).skip >>
          comma_sequence(lazy { pattern }) >>
          type(:rparen)
      ).map(&AST.tuple_pattern)
    }

    parser(:wildcard_pattern) { type(:wildcard).map(&AST.wildcard_pattern) }

    parser(:binding_pattern) { identifier.map(&AST.binding_pattern) }

    parser(:literal_pattern) { literal.map(&AST.literal_pattern) }

    parser(:constructor_pattern) {
      (constructor_reference >>
        ((type(:lparen).skip >>
        (keyed_pattern |
          comma_sequence(lazy { pattern }) |
          empty_comma_list) >>
        type(:rparen)) | empty_comma_list)
      ).map(&AST.constructor_pattern)
    }

    parser(:keyed_pattern) {
      fields = sequence(record_field_pattern, separated_by: type(:comma).skip)

      (fields >> maybe(type(:comma))).map(&AST.keyed_pattern)
    }

    parser(:record_pattern) {
      (
        type(:lbrace) >>
        comma_sequence(record_field_pattern) >>
        type(:rbrace)
      ).map(&AST.record_pattern)
    }

    parser(:record_field_pattern) {
      (
        (identifier >> type(:colon) >> lazy { pattern }) |
          (identifier >> type(:colon))
            .map { |identifier, colon| [identifier, colon, AST.binding_pattern.call(identifier)] }
      ).map(&AST.record_field_pattern)
    }

    # One of these with nothing before it is an empty body.
    BODY_TERMINATORS = %i[end else rbrace in].freeze

    parser(:body) {
      P.new do |state|
        next sequence(lazy { statement }).map(&AST.body).call(state) unless empty_body?(state)

        Err[[
          MissingBodyError.new(
            entry: state.entry,
            span: empty_body_start(state),
            actual: state.current,
            expected: 'an expression',
            committed: true,
          ),
          state,
        ]]
      end
    }

    parser(:operator) {
      type(:plus) | type(:minus) | type(:star) | type(:slash) |
        type(:pipe_forward) | type(:pipe_backward) | type(:eq) | type(:not_eq) |
        type(:lt) | type(:gt) | type(:lte) | type(:gte) | type(:andand) | type(:oror) |
        type(:plusplus) | type(:dotdot)
    }

    parser(:primary) {
      (atom >> many(postfix))
        .map do |(node, *postfixes)|
          postfixes.reduce(node) do |acc, postfix_type|
            postfix_type.apply(acc)
          end
        end
    }

    parser(:negative_literal) {
      (type(:minus) >> (int | float)).map do |(minus_tok, lit_node)|
        lit_node.with(
          value: -lit_node.value,
          range: minus_tok.range.begin...lit_node.range.end,
        )
      end
    }

    parser(:atom) {
      variable_reference | negative_literal | literal |
        curried_constructor | constructor_reference |
        lambda | tuple | grouping |
        record_literal | record_update_sugar | record_access_sugar | record_update
    }

    parser(:postfix) { function_call.on_same_line | member_access }

    parser(:module_name) {
      sequence(constant, separated_by: type(:dot).skip).map { [it] }
    }

    parser(:function_call) {
      keyed_call_postfix | positional_call_postfix
    }

    parser(:positional_call_postfix) {
      (
        type(:lparen) >>
          (comma_sequence(function_call_arg) | empty_comma_list) >>
          type(:rparen)
      ).map { FunctionCallPostfix[*it] }
    }

    parser(:keyed_call_postfix) {
      (
        type(:lparen) >>
          comma_sequence(keyed_call_field) >>
          type(:rparen)
      ).map { |(lparen, fields, rparen)| KeyedCallPostfix[lparen, fields, rparen] }
    }

    # Like a record field, but a value may be `_`, so a keyed call can be
    # partially applied the way a positional one can.
    parser(:keyed_call_field) {
      (identifier >> type(:colon).skip >> function_call_arg).map(&AST.record_field)
    }

    parser(:function_call_arg) { placeholder | lazy { expression } }

    parser(:placeholder) { type(:wildcard).map(&AST.placeholder) }

    parser(:member_access) {
      (type(:dot) >> (variable_reference | constructor_reference))
        .map { MemberAccessPostfix[*it] }
    }

    parser(:import_declaration) {
      alias_clause = (type(:as).skip >> constant).map(&AST.expose_as)

      (
        type(:import) >>
          (
            module_name >>
            optional(alias_clause, default: [nil]) >>
            optional(exposing, default: [[]])
          ).commit
      ).map(&AST.import_declaration)
       .parsing("import declaration")
    }

    parser(:exposing) {
      (type(:exposing).skip >>
          (
            type(:lparen).skip >>
            (expose_list | expose_all).expecting('a name to expose, or `..`') >>
            type(:rparen).skip
          ).commit
      ) | expose_none
    }

    parser(:expose_none) { none.map(&AST.expose_none) }

    parser(:expose_all) { type(:dotdot).map(&AST.expose_all) }

    parser(:expose_list) { comma_sequence(expose_item).map(&AST.expose_list) }

    parser(:expose_item) { expose_value | expose_type_expand | expose_type }

    parser(:expose_value) { identifier.map(&AST.expose_value) }

    parser(:expose_type_expand) {
      (constant >> type(:lparen) >> type(:dotdot) >> type(:rparen))
        .map(&AST.expose_type_expand)
    }

    parser(:expose_type) { constant.map(&AST.expose_type) }

    parser(:function_declaration) {
      (
        type(:def) >>
          (
            identifier >>
            (
              (type(:lparen).skip >>
                (
                  type(:rparen).skip.map { Combinators::CommaList.empty } |
                  (comma_sequence(param) >> type(:rparen).skip).commit
                )) |
              empty_comma_list
            ) >>
            type(:arrow).skip >>
            type_expression >>
            optional(uses_nothing | uses) >>
            body >>
            type(:end)
          ).commit
      ).map(&AST.function_declaration)
       .parsing("function declaration")
       .spanning_empty_body
    }

    parser(:uses) {
      names = at_least_one(effect_name, separated_by: type(:comma).skip)
        .expecting('effects like `Sql.read`, or `()` for none')

      (type(:uses) >> names.map { [it] }.commit).map(&AST.uses)
    }

    parser(:uses_nothing) {
      (type(:uses) >> type(:lparen).skip >> type(:rparen)).map(&AST.uses_nothing)
    }

    parser(:effect_name) {
      path = at_least_one(interop_module_name, separated_by: type(:dot).skip) >> type(:dot).skip

      (path.map { [it] } >> identifier).map(&AST.effect_name)
    }

    parser(:type_declaration) {
      (
        type(:type) >>
          (
            constant >>
            (type_params | empty_comma_list) >>
            type(:assign).skip >>
            sequence(variant_declaration, separated_by: type(:pipe).skip).map { [it] }
          ).commit
      ).map(&AST.type_declaration)
       .parsing("type declaration")
    }

    parser(:type_alias_declaration) {
      (
        type(:type) >>
          contextual('alias').skip >>
          (
            constant >>
            (type_params | empty_comma_list) >>
            type(:assign).skip >>
            type_expression
          ).commit
      ).map(&AST.type_alias_declaration)
       .parsing("type alias declaration")
    }

    parser(:record_declaration) {
      (
        type(:data) >>
          constant >>
          (type_params | empty_comma_list) >>
          type(:assign).skip >>
          type_record
      ).map(&AST.record_declaration)
    }

    parser(:variant_declaration) {
      (
        constant >>
          (keyed_variant | type_expressions | empty_comma_list)
      ).map(&AST.variant_declaration)
    }

    parser(:keyed_variant) {
      (
        type(:lparen) >>
          type_record_fields >>
          type(:rparen)
      ).map(&AST.keyed_variant)
    }

    parser(:literal) { string | char | int | bool | float | list }

    parser(:list_pattern) {
      (
        type(:lbrack) >>
        (
          (
            comma_sequence(lazy { pattern }) >>
            (type(:pipe).skip >> lazy { pattern } | none)
          ) | (empty_comma_list >> none)
        ).map { [it] } >>
        type(:rbrack)
      ).map(&AST.list_pattern)
    }

    parser(:list) {
      (type(:lbrack) >>
        (comma_sequence(lazy { expression }) | empty_comma_list) >>
        type(:rbrack)
      ).map(&AST.list)
    }

    # Should refactor to just an Identifier node
    parser(:variable_reference) { identifier.map(&AST.variable_reference) }

    # Should refactor to just an Constant node
    parser(:constructor_reference) { constant.map(&AST.constructor_reference) }

    parser(:curried_constructor) {
      (type(:caret) >> constant).map { AST.curried_constructor.call(it.last) }
    }

    parser(:param) {
      (
        identifier >> type(:colon).skip >> type_expression
      ).map(&AST.function_declaration_param)
    }

    parser(:bind) {
      (
        assignment_pattern >>
          type(:bind) >>
          expression.commit
      ).map(&AST.bind)
    }

    parser(:assign) {
      (
        assignment_pattern >>
          type(:assign) >>
          expression.commit
      ).map(&AST.assign)
    }

    parser(:assignment_pattern) {
      wildcard_pattern | constructor_pattern | tuple_pattern | record_pattern |
        list_pattern | binding_pattern
    }

    # Records
    parser(:record_literal) {
      (type(:lbrace) >> record_fields >> type(:rbrace)).map(&AST.record_literal)
    }

    parser(:record_fields) { comma_sequence(record_field) }

    parser(:record_field) {
      (identifier >> type(:colon).skip >> function_call_arg).map(&AST.record_field)
    }

    parser(:record_access_sugar) {
      (type(:dot) >> type(:identifier)).map(&AST.record_access_sugar)
    }

    parser(:record_update) {
      (type(:lbrace) >> variable_reference >> type(:pipe) >> record_fields >> type(:rbrace))
        .map(&AST.record_update)
    }

    parser(:record_update_sugar) {
      (type(:dot) >> type(:identifier) >> type(:assign)).map(&AST.record_update_sugar)
    }

    parser(:interop_import_declaration) {
      (
        type(:uses) >>
          (interop_module_name >> type(:with) >> interop_functions >> type(:end))
            .commit
      ).map(&AST.interop_import_declaration)
       .parsing("interop import declaration")
    }

    parser(:interop_namespace_sep) { type(:coloncolon) }

    parser(:interop_module_name) {
      at_least_one(constant, separated_by: interop_namespace_sep.skip)
        .map(&AST.interop_module)
    }

    parser(:interop_functions) {
      fns = at_least_one(interop_function, separated_by: type(:comma).skip)

      (fns >> maybe(type(:comma))).map { [it] }
    }

    parser(:interop_function) {
      (identifier >> interop_tags >> type(:colon).skip >> type_expression)
        .map(&AST.interop_function)
    }

    # Parenthesised when there is more than one, because commas already
    # separate the declarations in a `uses` block: `foo as read, bar : T`
    # is ambiguous — `bar` is a legal bare tag and a legal next port name.
    parser(:interop_tags) {
      one = capability_name.map { [it] }
      many = grouped(at_least_one(capability_name, separated_by: type(:comma).skip))

      optional(type(:as).skip >> (many | one), default: []).map { [it] }
    }

    parser(:capability_name) {
      path = optional(
        at_least_one(constant, separated_by: type(:dot).skip) >> type(:dot).skip,
        default: [],
      ).map { [it] }

      (path >> identifier).map(&AST.capability_name)
    }

    parser(:implementation) {
      extends_list =
        type(:extends).skip >>
        at_least_one(constant, separated_by: type(:comma).skip) >>
        maybe(type(:comma))

      fns =
        at_least_one(implementation_function, separated_by: type(:comma).skip) >>
        maybe(type(:comma))

      (
        type(:implements) >>
          (
            type(:constant) >>
            type(:lparen).skip >>
            type_application >>
            type(:rparen).skip >>
            optional(extends_list, default: []).map { [it] } >>
            type(:with).skip >>
            optional(fns, default: []).map { [it] } >>
            type(:end)
          ).commit
      ).map(&AST.implementation)
       .parsing("implementation")
    }

    parser(:interface_declaration) {
      fns =
        at_least_one(interface_function_decl, separated_by: type(:comma).skip) >>
        maybe(type(:comma))

      (
        type(:interface) >>
          (
            type(:constant) >>
            type(:lparen).skip >>
            type_param >>
            type(:rparen).skip >>
            type(:with).skip >>
            optional(fns, default: []).map { [it] } >>
            type(:end)
          ).commit
      ).map(&AST.interface_declaration)
       .parsing("interface declaration")
    }

    parser(:interface_function_decl) {
      constraint =
        (
          constant >>
          type(:lparen).skip >>
          type_param >>
          type(:rparen).skip
        ).map(&AST.interface_constraint)

      constraints =
        type(:with).skip >>
        at_least_one(constraint, separated_by: type(:comma).skip)

      (
        (type(:identifier) | (type(:lparen).skip >> operator >> type(:rparen).skip)) >>
        type(:colon).skip >>
        type_expression >>
        optional(constraints, default: []).map { [it] }
      ).map(&AST.interface_function_decl)
    }

    parser(:implementation_function) {
      (
        (type(:identifier) | (type(:lparen).skip >> operator >> type(:rparen).skip)) >>
        type(:colon).skip >>
        (lambda | variable_reference)
      )
        .map(&AST.implementation_function)
    }

    parser(:struct_declaration) {
      (
        type(:struct) >>
          (
            constant >>
            (type_params | empty_comma_list) >>
            type(:assign).skip >>
            type_record
          ).commit
      ).map(&AST.struct_declaration)
       .parsing("struct declaration")
    }

    parser(:int)   { type(:int).map(&AST.literal) }
    parser(:float) { type(:float).map(&AST.literal) }
    parser(:bool)  { type(:bool).map(&AST.literal) }
    parser(:char)  { type(:char).map(&AST.char_literal) }

    parser(:string) {
      (
        type(:quote) >>
          (type(:string_chunk) >> type(:quote))
            .commit
      )
        .map(&AST.string_literal)
    }
  end
end
