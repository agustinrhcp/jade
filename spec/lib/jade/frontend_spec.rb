require 'spec_helper'

require 'jade/symbol'
require 'jade/frontend'
require 'jade/parsing'
require 'jade/lexer'
require 'jade/ast'
require 'jade/ast/pretty_printer'

module Jade
  describe Frontend do
    let(:source) do
      Source.new(uri: 'test', text:)
    end

    let(:frontend) do
      Lexer
        .tokenize(source)
        .then { Parsing.parse(it, source:) }
        .and_then { |(ast, _)| Frontend.run(ast) }
    end

    subject { frontend => Ok([node, _]); node }

    context 'literals' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          42
        JADE
      end

      it { is_expected.to be_a(AST::Node).and be_a(AST::Literal) }
      its(:symbol) { is_expected.to eql Symbol.type_ref('Basics', 'Int') }

      context 'with a bool' do
        let(:text) do
          <<~JADE
            False
          JADE
        end

        it { is_expected.to be_a(AST::Node).and be_a(AST::Literal) }
        its(:symbol) { is_expected.to eql Symbol.type_ref('Basics', 'Bool') }
      end

      context 'with a string' do
        let(:text) do
          <<~JADE
            "Pepe"
          JADE
        end

        it { is_expected.to be_a(AST::Node).and be_a(AST::Literal) }
        its(:symbol) { is_expected.to eql Symbol.type_ref('String', 'String') }
      end
    end

    context 'variable binding' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          hello = "Hola"
        JADE
      end

      it { is_expected.to be_a(AST::Node).and be_a(AST::Assign) }

      context 'but shadows' do
        let(:text) do
          <<~JADE
            hello = "Hola"
            hello = "Hei"
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::SemanticAnalysis::Error::ShadowingError) }
      end
    end

    context 'pattern assignment' do
      context 'tuple pattern' do
        let(:text) do
          <<~JADE
            (a, b) = (1, 2)

            a
          JADE
        end

        subject { frontend => Ok([node, _]); node }

        it { is_expected.to be_a(AST::Body) }
        its(:expressions) { is_expected.to have(2).items }
      end

      context 'constructor pattern (single constructor, exhaustive)' do
        let(:text) do
          <<~JADE
            type Box(a) = Box(a)

            Box(x) = Box(1)

            x
          JADE
        end

        subject { frontend => Ok([node, _]); node }

        it { is_expected.to be_a(AST::Body) }
      end

      context 'wildcard pattern' do
        let(:text) do
          <<~JADE
            _ = 42
          JADE
        end

        include_context "single expression body"

        it { is_expected.to be_a(AST::Assign) }
      end

      context 'record pattern' do
        let(:text) do
          <<~JADE
            { name: n } = { name: "Pepe" }

            n
          JADE
        end

        subject { frontend => Ok([node, _]); node }

        it { is_expected.to be_a(AST::Body) }
      end

      context 'non-exhaustive constructor pattern' do
        let(:text) do
          <<~JADE
            type Maybe(a)
              = Just(a)
              | Nothing

            Just(x) = Just(1)
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::MissingPatterns) }
      end
    end

    context 'range patterns' do
      subject { frontend => Err(errors); errors }

      context 'covering Int' do
        let(:text) do
          <<~JADE
            def band(age: Int) -> String
              case age
              in ..-1 then "unborn"
              in 0..2 then "infant"
              in 3..12 then "child"
              in 13.. then "adult"
              end
            end
          JADE
        end

        subject { frontend }

        it { is_expected.to be_a(Ok) }
      end

      context 'leaving a gap' do
        let(:text) do
          <<~JADE
            def band(n: Int) -> Int
              case n
              in ..-1 then 0
              in 0..2 then 1
              in 5..12 then 2
              in 13.. then 3
              end
            end
          JADE
        end

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::MissingPatterns) }

        describe 'its message' do
          subject { super().first.message }

          it 'names the interval, coalesced' do
            is_expected
              .to eql "Pattern match is not exhaustive. Missing cases:\n  3..4"
          end
        end
      end

      context 'fully covered by an earlier range' do
        let(:text) do
          <<~JADE
            def band(n: Int) -> Int
              case n
              in ..12 then 0
              in 3..7 then 1
              in 13.. then 2
              end
            end
          JADE
        end

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::UnreachableBranch) }
      end

      # `5..20` overlaps `0..10` but is still live on 11..20, so reporting it
      # would be a false positive on correct code.
      context 'partly covered by an earlier range' do
        let(:text) do
          <<~JADE
            def band(n: Int) -> Int
              case n
              in ..-1 then 0
              in 0..10 then 1
              in 5..20 then 2
              in 21.. then 3
              end
            end
          JADE
        end

        subject { frontend }

        it { is_expected.to be_a(Ok) }
      end

      # Literals and ranges cut the same line, so `in 0` and `in ..-1` narrow
      # the column together.
      context 'mixed with bare literals' do
        let(:text) do
          <<~JADE
            def pick(n: Int) -> Int
              case n
              in 0 then 10
              in ..-1 then 20
              in 1 then 30
              end
            end
          JADE
        end

        it { is_expected.to have(1).item }

        describe 'its message' do
          subject { super().first.message }

          it 'names what the literals and the range leave over' do
            is_expected
              .to eql "Pattern match is not exhaustive. Missing cases:\n  2.."
          end
        end
      end

      context 'with a wildcard the ranges already cover' do
        let(:text) do
          <<~JADE
            def pick(n: Int) -> Int
              case n
              in ..0 then 10
              in 1.. then 20
              else 30
              end
            end
          JADE
        end

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::UnreachableBranch) }
      end

      # A parse failure comes back as one error, not a list.
      context 'with a bound that is not a literal' do
        subject { frontend => Err(error); error.message }

        context 'as the upper bound' do
          let(:text) do
            <<~JADE
              def pick(n: Int, limit: Int) -> Int
                case n
                in 0..limit then 1
                else 0
                end
              end
            JADE
          end

          it 'says the bound is the problem, not the `then`' do
            is_expected.to include 'bounds have to be literals'
          end

          it { is_expected.not_to include 'then' }
        end

        context 'as the lower bound' do
          let(:text) do
            <<~JADE
              def pick(n: Int, limit: Int) -> Int
                case n
                in limit..9 then 1
                else 0
                end
              end
            JADE
          end

          it { is_expected.to include 'bounds have to be literals' }
        end

        # `limit` on its own is still an ordinary binding pattern.
        context 'without a range at all' do
          let(:text) do
            <<~JADE
              def pick(n: Int) -> Int
                case n
                in limit then limit
                end
              end
            JADE
          end

          subject { frontend }

          it { is_expected.to be_a(Ok) }
        end
      end

      context 'with more holes than are worth printing' do
        let(:arms) do
          (0..30)
            .map { "  in #{it * 2} then #{it}" }
            .join("\n")
        end

        let(:text) do
          <<~JADE
            def pick(n: Int) -> Int
              case n
            #{arms}
              end
            end
          JADE
        end

        subject { frontend => Err(errors); errors.first.message }

        it { is_expected.to include '… and' }

        it 'lists ten and counts the rest' do
          expect(subject.lines.count { it.start_with?('  ') }).to eql 11
        end
      end

      context 'with the bounds the wrong way round' do
        let(:text) do
          <<~JADE
            def band(n: Int) -> Int
              case n
              in 5..3 then 0
              in _ then 1
              end
            end
          JADE
        end

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::EmptyRangePattern) }
      end

      context 'over a type that is not Int' do
        let(:text) do
          <<~JADE
            def band(c: Char) -> Int
              case c
              in 'a'..'z' then 0
              in _ then 1
              end
            end
          JADE
        end

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::RangePatternType) }
      end
    end

    context 'unreachable branches' do
      subject { frontend => Err(errors); errors }

      context 'with a constructor repeated' do
        let(:text) do
          <<~JADE
            type Shape
              = Circle(Float)
              | Square(Float)

            def area(s: Shape) -> Float
              case s
              in Circle(r) then r
              in Circle(r) then r
              in Square(w) then w
              end
            end
          JADE
        end

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::UnreachableBranch) }
      end

      context 'with a branch behind a wildcard' do
        let(:text) do
          <<~JADE
            def pick(n: Int) -> Int
              case n
              in _ then 0
              in 5 then 1
              end
            end
          JADE
        end

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::UnreachableBranch) }
      end

      context 'with a literal repeated' do
        let(:text) do
          <<~JADE
            def pick(n: Int) -> Int
              case n
              in 1 then 10
              in 2 then 20
              in 1 then 30
              in _ then 0
              end
            end
          JADE
        end

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::UnreachableBranch) }
      end

      context 'with a widening branch that is still reachable' do
        let(:text) do
          <<~JADE
            type Maybe(a)
              = Just(a)
              | Nothing

            def pick(m: Maybe(Int)) -> Int
              case m
              in Just(1) then 1
              in Just(n) then n
              in Nothing then 0
              end
            end
          JADE
        end

        subject { frontend }

        it { is_expected.to be_a(Ok) }
      end
    end

    context 'pattern bind (<-)' do
      context 'with a constructor pattern (single constructor, exhaustive)' do
        let(:text) do
          <<~JADE
            type Box(a) = Box(a)

            fn = (b) -> {
              Box(x) <- b

              x
            }
          JADE
        end

        subject { frontend => Ok([node, _]); node }

        it { is_expected.to be_a(AST::Body) }
      end

      context 'with a wildcard pattern' do
        let(:text) do
          <<~JADE
            fn = (b) -> {
              _ <- b

              42
            }
          JADE
        end

        subject { frontend => Err(errors); errors }

        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::MissingImplementation) }
      end

      context 'with a record pattern' do
        let(:text) do
          <<~JADE
            fn = (b) -> {
              { name: n } <- b

              n
            }
          JADE
        end

        subject { frontend => Ok([node, _]); node }

        it { is_expected.to be_a(AST::Body) }
      end

      context 'with an empty list pattern (non-exhaustive)' do
        let(:text) do
          <<~JADE
            fn = (b) -> {
              [] <- b

              []
            }
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::MissingPatterns) }
      end

      context 'with a list head/tail pattern (non-exhaustive)' do
        let(:text) do
          <<~JADE
            fn = (b) -> {
              [x | xs] <- b

              x
            }
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::MissingPatterns) }
      end
    end

    context 'pattern lambda params' do
      context 'with a record pattern' do
        let(:text) do
          <<~JADE
            fn = ({ name: n }) -> { n }
          JADE
        end

        subject { frontend => Ok([node, _]); node }

        it { is_expected.to be_a(AST::Body) }
      end

      context 'with a tuple pattern' do
        let(:text) do
          <<~JADE
            fn = ((a, b)) -> { a + b }
          JADE
        end

        subject { frontend => Ok([node, _]); node }

        it { is_expected.to be_a(AST::Body) }
      end

      context 'with a non-exhaustive constructor pattern' do
        let(:text) do
          <<~JADE
            type Maybe(a)
              = Just(a)
              | Nothing

            fn = (Just(x)) -> { x }
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::MissingPatterns) }
      end

      context 'with a list pattern (non-exhaustive)' do
        let(:text) do
          <<~JADE
            fn = ([x | xs]) -> { x }
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::MissingPatterns) }
      end
    end

    context 'variable reference' do
      let(:text) do
        <<~JADE
          hello = "Hola"

          hello
        JADE
      end

      it { is_expected.to be_a(AST::Node).and be_a(AST::Body) }

      context 'but it is not defined' do
        let(:text) do
          <<~JADE
            hello
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::SemanticAnalysis::Error::UndefinedVariable) }
      end

      context 'with a close neighbor in scope' do
        let(:text) do
          <<~JADE
            helper = 1

            helpr
          JADE
        end

        subject do
          frontend => Err(errors)
          errors.first.to_diagnostic.annotations
        end

        it 'attaches a did-you-mean help annotation pointing at `helper`' do
          expect(subject).to include(
            have_attributes(kind: :help, message: a_string_including('`helper`')),
          )
        end
      end
    end

    context 'infix operations' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          1 + 2 * 3 - 4 / 5
        JADE
      end

      it { is_expected.to be_a(AST::FunctionCall) }

      it 'precedence is respected' do
        expect(AST::PrettyPrinter.print(subject)).to eql "((1 + (2 * 3)) - (4 / 5))"
      end

      context 'other case' do
        let(:text) do
          <<~JADE
            2 * 2 + 3 * 3
          JADE
        end

        it { is_expected.to be_a(AST::FunctionCall) }

        it 'precedence is respected' do
          expect(AST::PrettyPrinter.print(subject)).to eql "((2 * 2) + (3 * 3))"
        end
      end

      context 'another case' do
        let(:text) do
          <<~JADE
            1 + 2 * 3
          JADE
        end

        it { is_expected.to be_a(AST::FunctionCall) }

        it 'precedence is respected' do
          expect(AST::PrettyPrinter.print(subject)).to eql "(1 + (2 * 3))"
        end
      end

      context 'inside a function declaration' do
        let(:text) do
          <<~JADE
            def pepe -> Int
              2 * 2 + 3 * 3
            end
          JADE
        end

        it 'precedence is respected' do
          expect(AST::PrettyPrinter.print(subject.body.expressions.first)).to eql "((2 * 2) + (3 * 3))"
        end
      end
    end

    context 'grouping' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          (2 + 3)
        JADE
      end

      it { is_expected.to be_a(AST::Grouping) }
    end

    context 'a function declaration' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          def add(a: Int, b: Int) -> Int
            a
          end
        JADE
      end

      it { is_expected.to be_a(AST::FunctionDeclaration) }

      describe 'its symbol' do
        subject { super().symbol }

        it { is_expected.to be_a(Symbol::ValueRef) }
        its(:qualified_name) { is_expected.to eql "__Test__.add" }
      end

      describe 'the registry' do
        subject { frontend => Ok([_, registry]); registry }

        it 'contains the function symbol' do
          symbol = subject.lookup(Symbol.value_ref('__Test__', 'add'))

          expect(symbol).to be_a(Symbol::Function)
          expect(symbol.module_name).to eql '__Test__'
          expect(symbol.params['a']).to be_an_int_symbol
          expect(symbol.params['b']).to be_an_int_symbol
          expect(symbol.return_type).to be_an_int_symbol
          expect(symbol.name).to eql 'add'
        end
      end
    end

    context 'a function declaration with a thunk parameter' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          def run(f: () -> Int) -> Int
            f()
          end
        JADE
      end

      it { is_expected.to be_a(AST::FunctionDeclaration) }

      describe 'the registry' do
        subject { frontend => Ok([_, registry]); registry }

        it 'stores f as a FunctionType with empty params' do
          symbol = subject.lookup(Symbol.value_ref('__Test__', 'run'))

          expect(symbol).to be_a(Symbol::Function)
          f_type = symbol.params['f']
          expect(f_type).to be_a(Symbol::FunctionType)
          expect(f_type.params).to be_empty
          expect(f_type.return_type).to be_an_int_symbol
        end
      end
    end

    context 'a function declaration with a type var' do
      let(:text) do
        <<~JADE
          type Maybe(a)
            = Just(a)
            | Nothing
          def pepe(maybe: Maybe(Int), default: Int) -> Int
            case maybe
            in Nothing then default
            in Just(x) then x
            end
          end
        JADE
      end

      subject { super().expressions.last }

      it { is_expected.to be_a(AST::FunctionDeclaration) }
    end

    context 'a duped function declaration' do
      let(:text) do
        <<~JADE
          def add(a: Int, b: Int) -> Int
            a
          end
          def add(a: Int, b: Int) -> Int
            a
          end
        JADE
      end

      subject { frontend => Err(errors); errors }

      it { is_expected.to have(1).item }
      its([0]) { is_expected.to be_a(Frontend::SemanticAnalysis::Error::DuplicateFunctionDeclaration) }
    end

    context 'function call' do
      let(:text) do
        <<~JADE
          def add(a: Int, b: Int) -> Int
            a + b
          end
          def call_add -> Int
            add(1, 2)
          end
        JADE
      end

      let(:frontend) do
        Lexer
          .tokenize(source)
          .then { Parsing.parse(it, source:) }
          .and_then { |(ast, _)| Frontend.run(ast) }
      end

      it { is_expected.to be_a(AST::Node).and be_a(AST::Body) }

      context 'the body expressions' do
        subject { super().expressions }
        its([0]) { is_expected.to be_a(AST::FunctionDeclaration) }
        its([1]) { is_expected.to be_a(AST::FunctionDeclaration) }
      end
    end

    context 'qualified access' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          String.empty?
        JADE
      end

      it { is_expected.to be_a(AST::QualifiedAccess) }
      its(:symbol) { is_expected.to eql Symbol::ValueRef['String', 'empty?']}

      context 'when calling a not exposed function' do
        let(:text) do
          <<~JADE
            String.not_exposed_thingy
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }

        describe 'the error' do
          subject { super().first }

          it { is_expected.to be_a Frontend::SemanticAnalysis::Error::VariableNotFound }
          its(:message) { is_expected.to include 'I cannot find a `String.not_exposed_thingy` variable' }
          its(:causes) { is_expected.to have(1).item.and all(be_a(Frontend::SemanticAnalysis::Error::ValueNotExposed)) }
        end
      end

      context 'when calling a non existing module' do
        let(:text) do
          <<~JADE
            Strong.empty?
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }

        describe 'the error' do
          subject { super().first }

          it { is_expected.to be_a Frontend::SemanticAnalysis::Error::VariableNotFound }
          its(:message) { is_expected.to include 'I cannot find a `Strong.empty?` variable' }
          its(:causes) { is_expected.to have(1).item.and all(be_a(Frontend::SemanticAnalysis::Error::ModuleNotFound)) }
        end
      end
    end

    context 'type def' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          type Maybe(a)
            = Just(a)
            | Nothing
        JADE
      end

      it { is_expected.to be_a(AST::TypeDeclaration) }
      its(:symbol) { is_expected.to eql Symbol.type_ref('__Test__', 'Maybe') }

      describe 'the variants symbols' do
        subject { super().variants.map(&:symbol) }

        it { is_expected.to have(2).items.and all(be_a(Symbol::ValueRef)) }

        it 'references its variants' do
          expect(subject[0].qualified_name).to eql('__Test__.Just')
          expect(subject[1].qualified_name).to eql('__Test__.Nothing')
        end
      end

      describe 'the registry' do
        subject { frontend => Ok([_, registry]); registry }

        it 'contains the function symbol' do
          maybe_symbol = subject.lookup(Symbol::TypeRef['__Test__', 'Maybe'])

          expect(maybe_symbol).to be_a(Symbol::Union)
          expect(maybe_symbol.type_params.first).to be_a(Symbol::Variable).and have_attributes(name: 'a')
        end
      end

      context 'with unbound vars' do
        let(:text) do
          <<~JADE
            type Unbound(b) = Bound(a)
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }

        describe 'the error' do
          subject { super().first }

          it { is_expected.to be_a Frontend::SemanticAnalysis::Error::UnboundTypeVariable}
          its(:message) { is_expected.to include 'Type `Unbound` has unbound variables `a`' }
        end
      end
    end

    context 'type def and reference' do
      let(:text) do
        <<~JADE
          type Maybe(a)
            = Just(a)
            | Nothing
          Just
        JADE
      end

      it { is_expected.to be_a(AST::Body) }

      describe 'the reference' do
        subject { super().expressions.last }

        it { is_expected.to be_a(AST::ConstructorReference) }
        its(:symbol) { is_expected.to eql Symbol.value_ref('__Test__', 'Just') }
      end

      context 'referencing a constructor that doesn\'t exist' do
        let(:text) do
          <<~JADE
            Lala
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }

        describe 'the error' do
          subject { super().first }
          it { is_expected.to be_a Frontend::SemanticAnalysis::Error::ConstructorNotFound }
          its(:message) { is_expected.to include 'I cannot find a `Lala` constructor' }
        end
      end
    end

    context 'module' do
      let(:text) do
        <<~JADE
          module Test exposing (hello)

          def hello(str: String) -> Bool
            String.empty?(str)
          end
        JADE
      end

      it { is_expected.to be_a(AST::Module) }

      describe 'the registry' do
        subject { frontend => Ok([_, registry]); registry }

        it 'contains the function symbol' do
          symbol = subject.lookup(Symbol.value_ref('Test', 'hello'))

          expect(symbol).to be_a(Symbol::Function)
          expect(symbol.module_name).to eql 'Test'
        end

        describe 'the Test entry' do
          subject { super().modules['Test'] }

          it 'has the right exposed symbols' do
            expect(subject.exposes).to include(Symbol::ValueRef['Test', 'hello'])
          end
        end
      end

      context 'without expose' do
        let(:text) do
          <<~JADE
            module Test 

            def hello(str: String) -> Bool
              String.empty?(str)
            end
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::SemanticAnalysis::Error::MissingExposingClause) }
      end

      context 'with a binding at the top level' do
        let(:text) do
          <<~JADE
            module Test exposing (limit)

            x = 2

            def limit -> Int
              x
            end
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::SemanticAnalysis::Error::TopLevelStatement) }
      end

      context 'with a bare expression at the top level' do
        let(:text) do
          <<~JADE
            module Test exposing (limit)

            def limit -> Int
              2
            end

            [1, 2]
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::SemanticAnalysis::Error::TopLevelStatement) }
      end

      context 'exposing a symbol that doesn\'t exist' do
        let(:text) do
          <<~JADE
            module Test exposing (hei)

            def hello(str: String) -> Bool
              String.empty?(str)
            end
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::ForwardDeclaration::Error::ExposedValueNotFound) }

        context 'and the symbol is a type' do
          let(:text) do
            <<~JADE
              module Test exposing (Salutation)

              def hello(str: String) -> Bool
                String.empty?(str)
              end
            JADE
          end

          subject { frontend => Err(errors); errors }

          it { is_expected.to have(1).item }
          its([0]) { is_expected.to be_a(Frontend::ForwardDeclaration::Error::ExposedTypeNotFound) }
        end
      end
    end

    context 'if then else' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          String.empty?("") ? 1 : 2
        JADE
      end

      it { is_expected.to be_a(AST::IfThenElse) }
    end

    context 'case of' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          case 1
          in 1 then 1
          else 2
          end
        JADE
      end

      it { is_expected.to be_a(AST::CaseOf) }

      context 'var binding' do
        let(:text) do
          <<~JADE
            case 1
            in 1 then 1
            in x then x
            end
          JADE
        end

        it { is_expected.to be_a(AST::CaseOf) }
      end

      context 'record pattern' do
        let(:text) do
          <<~JADE
            case { name: "Pepe" }
            in { name: } then name
            end
          JADE
        end

        it { is_expected.to be_a(AST::CaseOf) }
      end

      context 'record pattern mismatch String to Maybe(String)' do
        let(:text) do
          <<~JADE
            case { name: "Pepe" }
            in { name: Just(name) } then name
            end
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::PatternTypeMismatch) }
      end
    end

    context 'case of with constructor' do
      let(:text) do
        <<~JADE
          type Maybe(a)
            = Just(a)
            | Nothing
          case Just(1)
          in Nothing then 0
          in Just(x) then x
          end
        JADE
      end

      subject { super().expressions.last }

      it { is_expected.to be_a(AST::CaseOf) }
    end

    describe 'lambda' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          (a, b) -> { a + b }
        JADE
      end

      it { is_expected.to be_a(AST::Lambda) }
    end

    describe 'function declaration with lambda' do
      let(:text) do
        <<~JADE
          type Maybe(a)
            = Just(a)
            | Nothing
          def map(maybe: Maybe(a), fn: a -> b) -> Maybe(b)
            case maybe
            in Just(something) then Just(fn(something))
            in Nothing then Nothing
            end
          end
        JADE
      end

      subject { super().expressions.last }

      it { is_expected.to be_a(AST::FunctionDeclaration) }
    end

    describe '|>' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          1 |> identity()
        JADE
      end

      subject { super().expressions.last }

      it { is_expected.to be_a(AST::FunctionCall) }
    end

    describe 'import declaration' do
      let(:text) do
        <<~JADE
          module Imported exposing (MyType, my_function)

          type MyType
            = MyType
            | SomeOtherType(String)


          def my_function(thing: MyType) -> String
            case thing
            in MyType then "My type"
            in SomeOtherType(some_other) then some_other
            end
          end
        JADE
      end

      it { is_expected.to be_a AST::Module }

      describe 'its exposed' do
        subject { frontend => Ok([_, registry]); registry.modules['Imported'].exposes }

        it { is_expected.to include Symbol.type_ref('Imported', 'MyType') }
        it { is_expected.to_not include Symbol.value_ref('Imported', 'MyType') }
      end

      context 'when exposing constructors' do
        let(:text) do
          <<~JADE
            module Imported exposing (MyType(..), my_function)

            type MyType
              = MyType
              | SomeOtherType(String)


            def my_function(thing: MyType) -> String
              case thing
              in MyType then "My type"
              in SomeOtherType(some_other) then some_other
              end
            end
          JADE
        end

        describe 'is exposed' do
          subject { frontend => Ok([_, registry]); registry.modules['Imported'].exposes }

          it { is_expected.to include Symbol.type_ref('Imported', 'MyType') }
          it { is_expected.to include Symbol.value_ref('Imported', 'MyType') }
        end
      end
    end

    describe 'list' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          [12, 42]
        JADE
      end

      it { is_expected.to be_a AST::List }
      its(:items) { is_expected.to all(be_a(AST::Literal)) }

      context 'when types of items mismatch' do
        let(:text) do
          <<~JADE
            [12, "String"]
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::ListItemTypeMismatch) }

        describe 'its message' do
          subject { super().first.message }

          it { is_expected.to eql "The 2nd item does not match the previous items in the list, expected Int but found String" }
        end
      end
    end

    describe 'a body its signature does not accept' do
      subject { frontend => Err(errors); errors }

      context 'a list where the signature wants a scalar' do
        let(:text) do
          <<~JADE
            module Test exposing (limit)

            def limit -> Int
              [1]
            end
          JADE
        end

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::TypeMismatch) }

        describe 'its message' do
          subject { super().first.message }

          it { is_expected.to eql 'Expected Int but got List(Int)' }
        end
      end

      context 'a list of the wrong element' do
        let(:text) do
          <<~JADE
            module Test exposing (names)

            def names -> List(String)
              [1]
            end
          JADE
        end

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::TypeMismatch) }
      end

      context 'an empty list where the signature promises any type' do
        let(:text) do
          <<~JADE
            module Test exposing (anything)

            def anything -> a
              []
            end
          JADE
        end

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::TypeMismatch) }
      end

      context 'a constructor of another type' do
        let(:text) do
          <<~JADE
            module Test exposing (limit)

            def limit -> Int
              Nothing
            end
          JADE
        end

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::TypeMismatch) }
      end

      context 'a binding in last position' do
        let(:text) do
          <<~JADE
            module Test exposing (limit)

            def limit -> Int
              x = "s"
            end
          JADE
        end

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::TypeMismatch) }
      end
    end

    describe 'record literal' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          {
            a: "hello",
            b: 42,
          }
        JADE
      end

      it { is_expected.to be_a(AST::RecordLiteral) }

      context 'with duplicate keys' do
        let(:text) do
          <<~JADE
            {
              a: "hello",
              a: 42,
            }
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::SemanticAnalysis::Error::DuplicateRecordField) }
      end
    end

    describe 'a function with open record' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          def name(thing: { a | name: String }) -> String
            thing.name
          end
        JADE
      end

      it { is_expected.to be_a(AST::FunctionDeclaration) }
    end

    describe 'record update' do
      subject { super().expressions.last }

      let(:text) do
        <<~JADE
          a = {
            a: 0,
            b: 0,
          }

          { a | b: 42 }
        JADE
      end

      it { is_expected.to be_a(AST::RecordUpdate) }

      context 'with sugar on top' do
        let(:text) do
          <<~JADE
            def pauls_birthday -> { name: String, age: Int }
              paul_before_today = {
                name: "Paul",
                age: 55,
              }
              paul_before_today |> .age=(paul_before_today.age + 1)
            end
          JADE
        end

        it { is_expected.to be_a(AST::FunctionDeclaration) }

        it 'has a body with two expressions' do
          expect(subject.body.expressions).to have(2).items
          expect(subject.body.expressions.last).to be_a(AST::FunctionCall)
        end
      end
    end

    describe 'interop import' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          uses Jade::Date with
            today : Task(Int, Never)
          end
        JADE
      end

      it { is_expected.to be_a(AST::InteropImportDeclaration) }

      context 'with multiple imports' do
        let(:text) do
          <<~JADE
            uses Jade::Date with
              today : Task(Int, Never),
              today_plus_n_days : Int -> Task(Int, Never)
            end
          JADE
        end

        it { is_expected.to be_a(AST::InteropImportDeclaration) }
        its(:functions) { is_expected.to have(2).items }
      end
    end

    describe 'using an interop import' do
      subject { super().expressions.last }

      let(:text) do
        <<~JADE
          uses Jade::Date with
            today : Task(Int, Never)
          end
          def real_today -> Task(Int, Never)
            today()
          end
        JADE
      end

      it { is_expected.to be_a(AST::FunctionDeclaration) }
    end

    describe 'type args mismatch' do
      context 'extra args in a function' do
        let(:text) do
          <<~JADE
            def ten -> Int(a)
              10
            end
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::SemanticAnalysis::Error::TypeArgsMismatch) }

        describe 'the error message' do
          subject { super()[0].message }

          it { is_expected.to eql '`Int` type needs 0 argument but got 1' }
        end
      end

      context 'extra args in a type declaration' do
        let(:text) do
          <<~JADE
            type Stuff(a, b) = Stuff(Maybe(a, b))
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::SemanticAnalysis::Error::TypeArgsMismatch) }

        describe 'the error message' do
          subject { super()[0].message }

          it { is_expected.to eql '`Maybe` type needs 1 argument but got 2' }
        end
      end

      context 'missing args in an interop import declaration' do
        let(:text) do
          <<~JADE
            uses Jade::Date with
              today : Task(Maybe, Never)
            end
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::SemanticAnalysis::Error::TypeArgsMismatch) }

        describe 'the error message' do
          subject { super()[0].message }

          it { is_expected.to eql '`Maybe` type needs 1 argument but got 0' }
        end
      end

      context 'missing args in a function' do
        let(:text) do
          <<~JADE
            def maybe_ten -> Maybe
              Just(10)
            end
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::SemanticAnalysis::Error::TypeArgsMismatch) }

        describe 'the error message' do
          subject { super()[0].message }

          it { is_expected.to eql '`Maybe` type needs 1 argument but got 0' }
        end

        context 'missing args in record in a function' do
          let(:text) do
            <<~JADE
              def maybe_ten -> { ten: Maybe }
                { ten: Just(10) }
              end
            JADE
          end

          subject { frontend => Err(errors); errors }

          it { is_expected.to have(1).item }
          its([0]) { is_expected.to be_a(Frontend::SemanticAnalysis::Error::TypeArgsMismatch) }

          describe 'the error message' do
            subject { super()[0].message }

            it { is_expected.to eql '`Maybe` type needs 1 argument but got 0' }
          end
        end
      end

      context 'extra args in an interface function param' do
        let(:text) do
          <<~JADE
            interface Show(a) with
              show : String(Int) -> a
            end
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::SemanticAnalysis::Error::TypeArgsMismatch) }

        describe 'the error message' do
          subject { super()[0].message }

          it { is_expected.to eql '`String` type needs 0 argument but got 1' }
        end
      end

      context 'extra args in an interface function return type' do
        let(:text) do
          <<~JADE
            interface Show(a) with
              show : a -> Int(a)
            end
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::SemanticAnalysis::Error::TypeArgsMismatch) }

        describe 'the error message' do
          subject { super()[0].message }

          it { is_expected.to eql '`Int` type needs 0 argument but got 1' }
        end
      end
    end

    describe 'unused interface type parameter' do
      context 'type param never appears in any function signature' do
        let(:text) do
          <<~JADE
            interface Pepe(a) with
              show : Int -> String
            end
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::SemanticAnalysis::Error::UnusedInterfaceTypeParam) }

        describe 'the error message' do
          subject { super()[0].message }

          it { is_expected.to include 'Interface `Pepe` declares type parameter `a`' }
          it { is_expected.to include 'nothing to dispatch on' }
        end
      end

      context 'type param appears in a function param' do
        let(:text) do
          <<~JADE
            interface Show(a) with
              show : a -> String
            end
          JADE
        end

        subject { frontend }

        it { is_expected.to be_a(Ok) }
      end

      context 'type param appears only in a function return type' do
        let(:text) do
          <<~JADE
            interface Default(a) with
              default : Int -> a
            end
          JADE
        end

        subject { frontend }

        it { is_expected.to be_a(Ok) }
      end
    end

    context 'a struct declaration' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          struct Person = {
            name: String,
            age: Int
          }
        JADE
      end

      it { is_expected.to be_a(AST::StructDeclaration) }
    end

    context 'constructing a struct' do
      let(:text) do
        <<~JADE
          struct Person = {
            name: String,
            age: Int
          }
          Person("Guybrush", 28)
        JADE
      end

      subject { super().expressions.last }

      it { is_expected.to be_a(AST::FunctionCall) }
    end

    describe 'tuple' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          (1, 2)
        JADE
      end

      it { is_expected.to be_a(AST::FunctionCall) }
      its(:args) { is_expected.to have(2).items.and all(be_a(AST::Literal)) }

      context 'and pattern match' do
        let(:text) do
          <<~JADE
            case (1, "one")
            in (1, "1") then 1
            in (2, "2") then 2
            else 0
            end
          JADE
        end

        it { is_expected.to be_a(AST::CaseOf) }
      end

      context 'and non exhaustive pattern match' do
        let(:text) do
          <<~JADE
            case (1, "one")
            in (1, "1") then 1
            in (2, "2") then 2
            end
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::MissingPatterns) }

        describe 'its message' do
          subject { super().first.message }

          it { is_expected.to eql "Pattern match is not exhaustive. Missing cases:\n  (_, _)" }
        end
      end

      context 'and mismatch pattern match' do
        let(:text) do
          <<~JADE
            case (1, "one")
            in (1, "1") then 1
            in (2, 2) then 2
            else 0
            end
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::PatternTypeMismatch) }

        describe 'its message' do
          subject { super().first.message }

          it { is_expected.to eql 'Pattern is trying to match (Int, Int) with (Int, String)' }
        end
      end
    end

    describe 'tuple type in a function declaration' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          def swap(pair: (Int, String)) -> (String, Int)
            (Tuple.second(pair), Tuple.first(pair))
          end
        JADE
      end

      it { is_expected.to be_a(AST::FunctionDeclaration) }

      describe 'param type' do
        subject { super().params.first => AST::FunctionDeclarationParam(type:); type }

        it { is_expected.to be_a(AST::TypeTuple) }
      end

      describe 'return type' do
        subject { super().return_type }

        it { is_expected.to be_a(AST::TypeTuple) }
      end
    end

    context 'pattern exhaustiveness' do
      let(:text) do
        <<~JADE
          case 1
          in 1 then True
          in 2 then True
          end
        JADE
      end

      subject { expect(frontend).to be_error; frontend => Err(errors); errors }

      it { is_expected.to have(1).item }
    end

    context 'tuple pattern exhaustiveness' do
      context 'with every combination of two Maybes (exhaustive)' do
        let(:text) do
          <<~JADE
            def go(a: Maybe(Int), b: Maybe(Int)) -> Int
              case (a, b)
              in (Nothing, Nothing) then 0
              in (Nothing, Just(_)) then 1
              in (Just(_), Nothing) then 2
              in (Just(_), Just(_)) then 3
              end
            end
          JADE
        end

        it { is_expected.to be_a(AST::Body) }
      end

      context 'with one combination missing' do
        let(:text) do
          <<~JADE
            def go(a: Maybe(Int), b: Maybe(Int)) -> Int
              case (a, b)
              in (Nothing, Nothing) then 0
              in (Nothing, Just(_)) then 1
              in (Just(_), Nothing) then 2
              end
            end
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::MissingPatterns) }

        describe 'its message' do
          subject { super().first.message }

          it do
            is_expected
              .to eql "Pattern match is not exhaustive. Missing cases:\n  (Just(_), Just(_))"
          end
        end
      end

      context 'with a union and a Bool' do
        let(:text) do
          <<~JADE
            type Visibility = Public | Private | Draft
            def go(v: Visibility, b: Bool) -> Int
              case (v, b)
              in (Public, _) then 1
              in (Private, True) then 2
              in (Draft, _) then 3
              end
            end
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }

        describe 'its message' do
          subject { super().first.message }

          it do
            is_expected
              .to eql "Pattern match is not exhaustive. Missing cases:\n  (Private, False)"
          end
        end
      end

      context 'with a recursive union, which must not diverge' do
        let(:text) do
          <<~JADE
            type Shape = Leaf | Node(Shape, Shape)
            def go(s: Shape, b: Bool) -> Int
              case (s, b)
              in (Leaf, _) then 1
              in (Node(_, _), True) then 2
              end
            end
          JADE
        end

        subject { frontend => Err(errors); errors }

        describe 'its message' do
          subject { super().first.message }

          it do
            is_expected
              .to eql "Pattern match is not exhaustive. Missing cases:\n  (Node(_, _), False)"
          end
        end
      end
    end

    context 'list pattern exhaustiveness' do
      context 'with [] and [x | xs] (exhaustive)' do
        let(:text) do
          <<~JADE
            fn = (list) -> {
              case list
              in [] then 0
              in [x | xs] then x
              end
            }
          JADE
        end

        it { is_expected.to be_a(AST::Body) }
      end

      context 'with only [] (non-exhaustive)' do
        let(:text) do
          <<~JADE
            fn = (list) -> {
              case list
              in [] then 0
              end
            }
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::MissingPatterns) }
      end

      context 'with only [x | xs] (non-exhaustive)' do
        let(:text) do
          <<~JADE
            fn = (list) -> {
              case list
              in [x | xs] then x
              end
            }
          JADE
        end

        subject { frontend => Err(errors); errors }

        it { is_expected.to have(1).item }
        its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::MissingPatterns) }
      end
    end

    describe 'implementing constraint' do
      let(:text) do
        <<~JADE
          type Pepe = Pepe(Int)
          implements Eq(Pepe) with
            (==): eq_pepe
          end
          def eq_pepe(one: Pepe, other: Pepe) -> Bool
            True
          end
        JADE
      end

      subject { super().expressions[1] }

      it { is_expected.to be_a(AST::Implementation) }
    end

    describe 'deriving Decodable for a struct with a non-derivable field' do
      let(:text) do
        <<~JADE
          import Decode exposing (DecodeError)
          type Shape = Circle(Int) | Square(Int)
          struct Item = { name: String, shape: Shape }
          def parse(json: String) -> Result(Item, DecodeError)
            Decode.from_json(json)
          end
        JADE
      end

      subject { frontend => Err(errors); errors }

      it { is_expected.to have(1).item }
      its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::DerivationFailed) }

      it 'names the field type that could not be derived, not the struct' do
        expect(subject[0].constraint.type.constructor.name).to eql '__Test__.Shape'
      end
    end

    describe 'deriving Decodable for a union mixing nullary and argument variants' do
      let(:text) do
        <<~JADE
          import Decode exposing (DecodeError)
          type Kind = Income | Expense | Adjustment(Int)
          def parse(json: String) -> Result(Kind, DecodeError)
            Decode.from_json(json)
          end
        JADE
      end

      subject { frontend => Err(errors); errors }

      it { is_expected.to have(1).item }
      its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::DerivationFailed) }

      it 'refuses rather than giving one type two wire shapes' do
        expect(subject[0].constraint.type.constructor.name).to eql '__Test__.Kind'
      end
    end

    describe 'deriving Encodable for a struct with a non-derivable field' do
      let(:text) do
        <<~JADE
          import Decode exposing (Value)
          import Encode
          type Shape = Circle(Int) | Square(Int)
          struct Item = { name: String, shape: Shape }
          def dump(i: Item) -> Value
            Encode.encode(i)
          end
        JADE
      end

      subject { frontend => Err(errors); errors }

      it { is_expected.to have(1).item }
      its([0]) { is_expected.to be_a(Frontend::TypeChecking::Error::DerivationFailed) }
    end

    describe 'orphan implementation' do
      let(:text) do
        <<~JADE
          implements Eq(Int) with
            (==): int_eq_override
          end
          def int_eq_override(one: Int, other: Int) -> Bool
            True
          end
        JADE
      end

      subject { frontend => Err(errors); errors }

      it { is_expected.to have(1).item }
      its([0]) { is_expected.to be_a(Frontend::SemanticAnalysis::Error::OrphanImplementation) }
    end

    describe 'duplicate implementation' do
      let(:text) do
        <<~JADE
          struct Box(c, a) = { value: a }
          struct Cols = { name: String }
          struct Val = { name: String }
          struct Val2 = { size: String }
          interface Assignable(w) with
            to_assigns : w -> String
          end
          implements Assignable(Box(Cols, Val)) with
            to_assigns: val_assigns
          end
          def val_assigns(w: Box(Cols, Val)) -> String
            w.value.name
          end
          implements Assignable(Box(Cols, Val2)) with
            to_assigns: val2_assigns
          end
          def val2_assigns(w: Box(Cols, Val2)) -> String
            w.value.size
          end
        JADE
      end

      subject { frontend => Err(errors); errors }

      it { is_expected.to have(1).item }
      its([0]) { is_expected.to be_a(Frontend::SemanticAnalysis::Error::DuplicateImplementation) }
      its([0]) do
        is_expected
          .to have_attributes(message: 'Duplicate implementation of __Test__.Assignable for __Test__.Box')
      end

      it 'points at the second implementation, with the first as a secondary label' do
        error = subject[0]
        first_span, label = error.secondary.first

        expect(error.span.first).to be > first_span.first
        expect(label).to eql 'first implemented here'
      end
    end

    describe 'implementation with unknown function' do
      let(:text) do
        <<~JADE
          type Pepe = Pepe(Int)
          implements Eq(Pepe) with
            eq: eq_pepe
          end
          def eq_pepe(one: Pepe, other: Pepe) -> Bool
            True
          end
        JADE
      end

      subject { frontend => Err(errors); errors }

      it { is_expected.to have(1).item }
      its([0]) { is_expected.to be_a(Frontend::SemanticAnalysis::Error::UnknownImplementationFunction) }
    end

    describe 'implementation with missing function' do
      let(:text) do
        <<~JADE
          type Pepe = Pepe(Int)
          implements Eq(Pepe) with

          end
        JADE
      end

      subject { frontend => Err(errors); errors }

      it { is_expected.to have(1).item }
      its([0]) { is_expected.to be_a(Frontend::SemanticAnalysis::Error::MissingImplementationFunction) }
    end

    describe 'extends a non-existent interface' do
      let(:text) do
        <<~JADE
          type Pepe = Pepe(Int)
          implements Eq(Pepe) extends GhostInterface with
            (==): eq_pepe
          end
          def eq_pepe(one: Pepe, other: Pepe) -> Bool
            True
          end
        JADE
      end

      subject { frontend => Err(errors); errors }

      it { is_expected.to have(1).item }
      its([0]) { is_expected.to be_a(Frontend::ForwardDeclaration::Error::UnknownExtendsInterface) }
    end

    describe 'extends an interface not implemented for the type' do
      let(:text) do
        <<~JADE
          type Pepe = Pepe(Int)
          implements Eq(Pepe) extends Comparable with
            (==): eq_pepe
          end
          def eq_pepe(one: Pepe, other: Pepe) -> Bool
            True
          end
        JADE
      end

      subject { frontend => Err(errors); errors }

      it { is_expected.to have(1).item }
      its([0]) { is_expected.to be_a(Frontend::SemanticAnalysis::Error::MissingExtendsImplementation) }
    end

    describe 'extends with multiple, one missing' do
      let(:text) do
        <<~JADE
          type Pepe = Pepe(Int)
          implements Eq(Pepe) with
            (==): eq_pepe
          end
          implements Comparable(Pepe) extends Eq, GhostInterface with
            compare: compare_pepe
          end
          def eq_pepe(one: Pepe, other: Pepe) -> Bool
            True
          end
          def compare_pepe(one: Pepe, other: Pepe) -> Ordering
            LT
          end
        JADE
      end

      subject { frontend => Err(errors); errors }

      it { is_expected.to have(1).item }
      its([0]) { is_expected.to be_a(Frontend::ForwardDeclaration::Error::UnknownExtendsInterface) }
    end

    describe 'recursive extends' do
      let(:text) do
        <<~JADE
          type Pepe = Pepe(Int)
          implements Eq(Pepe) extends Comparable with
            (==): eq_pepe
          end
          implements Comparable(Pepe) extends Eq with
            compare: compare_pepe
          end
          def eq_pepe(one: Pepe, other: Pepe) -> Bool
            True
          end
          def compare_pepe(one: Pepe, other: Pepe) -> Ordering
            LT
          end
        JADE
      end

      subject { frontend => Err(errors); errors }

      it { is_expected.not_to be_empty }
      it 'reports CircularExtends for both' do
        expect(subject).to all(be_a(Frontend::SemanticAnalysis::Error::CircularExtends))
      end
    end

    describe 'eq constraint' do
      subject { super().expressions.last}

      let(:text) do
        <<~JADE
          1 == 2
          False == True
        JADE
      end

      it { is_expected.to be_a(AST::FunctionCall) }

      context 'without implementation' do
        context 'type application' do
          let(:text) do
            <<~JADE
              Just(1) == Nothing
            JADE
          end

          it { is_expected.to be_a(AST::FunctionCall) }
        end

        context 'type application with unknown types' do
          let(:text) do
            <<~JADE
              Nothing == Nothing
            JADE
          end

          it { is_expected.to be_a(AST::FunctionCall) }
        end

        context 'anonymous records' do
          let(:text) do
            <<~JADE
              def test -> Bool
                { salute: "Hola" } == { salute: "Hei" }
              end
            JADE
          end

          it('is derived') { is_expected.to be_a(AST::FunctionDeclaration) }
        end
      end
    end

    describe 'lambda passed to higher-order function with constrained type' do
      let(:text) do
        <<~JADE
          def sum(list: List(Int)) -> Int
            List.fold(list, 0, (acc, x) -> { acc + x })
          end
        JADE
      end

      context 'the (+) call inside the lambda' do
        subject do
          frontend => Ok([node, _])
          node
            .expressions.last
            .body.expressions.last
            .args[2]
            .body.expressions.last
        end

        it { is_expected.to be_a(AST::FunctionCall) }

        it 'has dictionaries attached after type checking' do
          expect(subject.dictionaries).not_to be_empty
        end
      end
    end

    describe 'implementation with inline lambda' do
      let(:text) do
        <<~JADE
          type Pepe = Pepe(Int)
          implements Eq(Pepe) with
            (==): (one, other) -> { one == other }
          end
        JADE
      end

      let(:registry) { frontend => Ok([_, r]); r }

      subject { frontend => Ok([node, _]); node.expressions[1] }

      it { is_expected.to be_a(AST::Implementation) }

      it 'has the impl symbol registered in the entry' do
        expect(registry.get('__Test__').implementations).to have_key(
          ['Basics.Eq', '__Test__.Pepe']
        )
      end

    describe 'type not found' do
      subject { frontend => Err(errors); errors }

      context 'in a function param' do
        let(:text) do
          <<~JADE
            def foo(x: Nope) -> Int
              x
            end
          JADE
        end

        its([0]) { is_expected.to be_a(Frontend::ForwardDeclaration::Error::TypeNotFound) }
        its([0]) { is_expected.to have_attributes(message: "Type `Nope` is not defined") }
      end

      context 'in a function return type' do
        let(:text) do
          <<~JADE
            def foo -> Nope
              1
            end
          JADE
        end

        its([0]) { is_expected.to be_a(Frontend::ForwardDeclaration::Error::TypeNotFound) }
        its([0]) { is_expected.to have_attributes(message: "Type `Nope` is not defined") }
      end

      context 'in a type declaration variant arg' do
        let(:text) do
          <<~JADE
            type Foo = Bar(Nope)
          JADE
        end

        its([0]) { is_expected.to be_a(Frontend::ForwardDeclaration::Error::TypeNotFound) }
        its([0]) { is_expected.to have_attributes(message: "Type `Nope` is not defined") }
      end

      context 'in a struct field' do
        let(:text) do
          <<~JADE
            struct Foo = { x: Nope }
          JADE
        end

        its([0]) { is_expected.to be_a(Frontend::ForwardDeclaration::Error::TypeNotFound) }
        its([0]) { is_expected.to have_attributes(message: "Type `Nope` is not defined") }
      end

      context 'in an implementation applied type' do
        let(:text) do
          <<~JADE
            implements Eq(Nope) with
              (==): (a, b) -> { True }
            end
          JADE
        end

        its([0]) { is_expected.to be_a(Frontend::ForwardDeclaration::Error::TypeNotFound) }
      end
    end

      it 'registers a stub function for the lambda' do
        expect(registry.get('__Test__').defined_values.keys).to include(
          match(/__impl_Eq____Test____Pepe/)
        )
      end

      context 'the (==) call inside the lambda' do
        subject { super().functions[0].fn.body.expressions[0] }

        it { is_expected.to be_a(AST::FunctionCall) }

        it 'has dictionaries attached after type checking' do
          expect(subject.dictionaries).not_to be_empty
        end
      end
    end
  end
end
