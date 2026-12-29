require 'spec_helper'

require 'jade/parsing'
require 'jade/lexer'
require 'jade/ast'

module Jade
  describe Parsing do
    let(:source) do
      Source.new(uri: 'test', text:)
    end

    let(:parse) { Lexer.tokenize(source).then { Parsing.parse(it, source:) } }
    subject { parse => Ok([node, _]); node }

    context 'literals' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          42
        JADE
      end

      it { is_expected.to be_a(AST::Node).and be_a(AST::Literal) }
      its(:value) { is_expected.to eql 42 }

      context 'with an string literal' do
        let(:text) do
          <<~JADE
            "Hello"
          JADE
        end

        it { is_expected.to be_a(AST::Node).and be_a(AST::Literal) }
        its(:value) { is_expected.to eql "Hello" }
        its(:range) { is_expected.to eql 0...7 }
      end

      context 'and it is empty' do
        let(:text) do
          <<~JADE
            ""
          JADE
        end

        it { is_expected.to be_a(AST::Node).and be_a(AST::Literal) }
        its(:value) { is_expected.to eql "" }
        its(:range) { is_expected.to eql 0...2 }
      end

      context 'but it is malformed' do
        let(:text) do
          <<~JADE
            "Hello
          JADE
        end

        subject { parse => Err(err); err }

        it { is_expected.to be_kind_of(Parsing::Error) }
        its(:message) { is_expected.to include("Unexpected end of input, expected quote") }

        it 'points its diagnostic at the last character written' do
          expect(subject.to_diagnostic(source:).primary.span).to eql 5...6
        end
      end
    end

    context 'variable binding' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          forty_two = 42
        JADE
      end

      it { is_expected.to be_a(AST::Node).and be_a(AST::Assign) }
      its(:pattern) { is_expected.to be_a(AST::Pattern::Binding).and have_attributes(name: "forty_two") }
      its(:expression) { is_expected.to be_a(AST::Literal) }

      context 'tuple pattern' do
        let(:text) { "(a, b) = pair" }

        it { is_expected.to be_a(AST::Assign) }
        its(:pattern) { is_expected.to be_a(AST::Pattern::Tuple) }
      end

      context 'wildcard pattern' do
        let(:text) { "_ = side_effect()" }

        it { is_expected.to be_a(AST::Assign) }
        its(:pattern) { is_expected.to be_a(AST::Pattern::Wildcard) }
      end

      context 'constructor pattern' do
        let(:text) { "Just(x) = maybe" }

        it { is_expected.to be_a(AST::Assign) }
        its(:pattern) { is_expected.to be_a(AST::Pattern::Constructor) }
      end

      context 'record pattern' do
        let(:text) { "{ name: n } = person" }

        it { is_expected.to be_a(AST::Assign) }
        its(:pattern) { is_expected.to be_a(AST::Pattern::Record) }
      end

      context 'empty list pattern' do
        let(:text) { "[] = list" }

        it { is_expected.to be_a(AST::Assign) }
        its(:pattern) { is_expected.to be_a(AST::Pattern::List) }
        it('has no patterns') { expect(subject.pattern.patterns).to be_empty }
        it('has no rest') { expect(subject.pattern.rest).to be_nil }
      end

      context 'list pattern with head and tail' do
        let(:text) { "[x | xs] = list" }

        it { is_expected.to be_a(AST::Assign) }
        its(:pattern) { is_expected.to be_a(AST::Pattern::List) }
        it('has one head pattern') { expect(subject.pattern.patterns).to have(1).item }
        it('has a rest binding') { expect(subject.pattern.rest).to be_a(AST::Pattern::Binding) }
      end

      context 'list pattern with multiple heads and tail' do
        let(:text) { "[a, b | rest] = list" }

        it { is_expected.to be_a(AST::Assign) }
        its(:pattern) { is_expected.to be_a(AST::Pattern::List) }
        it('has two head patterns') { expect(subject.pattern.patterns).to have(2).items }
        it('has a rest binding') { expect(subject.pattern.rest).to be_a(AST::Pattern::Binding) }
      end

      context 'when it is incomplete' do
        let(:text) do
          <<~JADE
            forty_two =
          JADE
        end

        subject { parse => Err(err); err }

        # TODO: [Parser:MultipleErrors]
        it { is_expected.to be_kind_of(Parsing::Error) }
      end

      context 'when it is incomplete with an incomplete string' do
        let(:text) do
          <<~JADE
            forty_two = "Hello
          JADE
        end

        subject { parse => Err(err); err }

        it { is_expected.to be_kind_of(Parsing::Error) }
        its(:message) { is_expected.to include("expected quote") }
      end
    end 

    context 'bind' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          result <- foo
        JADE
      end

      it { is_expected.to be_a(AST::Bind) }
      its(:pattern) { is_expected.to be_a(AST::Pattern::Binding).and have_attributes(name: "result") }
      its(:expression) { is_expected.to be_a(AST::VariableReference) }
    end

    context 'a function declaration with a uses line' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          def load(id: Int) -> Task(Int, String)
            #{uses}
            (a, b) = pair(id)
            a
          end
        JADE
      end

      let(:names) { subject.uses.names.map { [it.path, it.name] } }

      context 'listing effects' do
        let(:uses) { 'uses Sql.read, Infra.Mail.send, JadeSql::Runtime.port_raw' }

        it 'reads each name, and a port by its Ruby module' do
          expect(names).to eql [
            [%w[Sql], 'read'],
            [%w[Infra Mail], 'send'],
            [%w[JadeSql::Runtime], 'port_raw'],
          ]
        end

        it 'leaves the body alone' do
          expect(subject.body.expressions).to have(2).items
        end
      end

      context 'saying none' do
        let(:uses) { 'uses ()' }

        it('has no names') { expect(names).to be_empty }
      end

      context 'left out' do
        let(:uses) { '' }

        its(:uses) { is_expected.to be_nil }
      end

      context 'with nothing after it' do
        let(:text) { "def f -> Int\n  uses\n  1\nend\n" }

        it 'asks for `()` to mean none' do
          parse => Err(error)

          expect(error.message).to include '`()` for none'
        end
      end
    end

    context 'a module line' do
      let(:text) { "module M exposing (f)#{uses}\n\nuses Kv with\n  put : Int -> Task(Int, Never)\nend\n" }

      context 'that says uses ()' do
        let(:uses) { ' uses ()' }

        it('has no effects') { expect(subject.uses.names).to be_empty }
      end

      context 'followed by a uses block' do
        let(:uses) { '' }

        its(:uses) { is_expected.to be_nil }
        it('keeps the block') { expect(subject.body.expressions).to match [AST::InteropImportDeclaration] }
      end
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

      it { is_expected.to be_a(AST::Node).and be_a(AST::FunctionDeclaration) }
      its(:name) { is_expected.to eql 'add' }
      its(:params) { is_expected.to have(2).items.and all(be_a(AST::FunctionDeclarationParam)) }
      its(:return_type) { is_expected.to be_a(AST::TypeApplication) }

      context 'without arguments' do
        let(:text) do
          <<~JADE
            def two -> Int
              2
            end
          JADE
        end

        it { is_expected.to be_a(AST::FunctionDeclaration) }
      end
    end

    context 'a function declaration with qualified types' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          def add(a: Int, b: Int) -> Pepe.Lala
            a + b
          end
        JADE
      end

      it { is_expected.to be_a(AST::Node).and be_a(AST::FunctionDeclaration) }
      its(:name) { is_expected.to eql 'add' }
      its(:params) { is_expected.to have(2).items.and all(be_a(AST::FunctionDeclarationParam)) }
      its(:return_type) { is_expected.to be_a(AST::TypeApplication) }

      describe 'return type' do
        subject { super().return_type }

        its(:constructor) { is_expected.to be_a(AST::QualifiedTypeName) }
      end
    end

    context 'function declaration with type application' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          def map(result: Result(a, e), fn: a -> b) -> Result(b, e)
            case result
            in Ok(something) then Just(fn(somethig))
            else result
            end
          end
        JADE
      end

      it { is_expected.to be_a(AST::FunctionDeclaration) }
    end

    context 'function declaration with lambda argument' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          def map(maybe: Maybe(a), fn: a -> b) -> Maybe(b)
            case maybe
            in Just(something) then fn(somethig)
            in Nothing then maybe
            end
          end
        JADE
      end

      it { is_expected.to be_a(AST::FunctionDeclaration) }

      describe 'its second param type' do
        subject { super().params.last => AST::FunctionDeclarationParam(type:); type }

        it { is_expected.to be_a(AST::TypeFunction) }

        describe 'the type function' do
          its(:params) { is_expected.to have(1).items.and all(be_a(AST::TypeVar)) }
          its(:return_type) { is_expected.to be_a(AST::TypeVar).and have_attributes(type: 'b') }
        end
      end

      context 'and type application' do
        let(:text) do
          <<~JADE
            def and_then(maybe: Maybe(a), fn: a -> Maybe(b)) -> Maybe(b)
              case maybe
              in Just(something) then fn(something)
              in Nothing then Nothing
              end
            end
          JADE
        end

        it { is_expected.to be_a(AST::FunctionDeclaration) }

        describe 'its second param type' do
          subject { super().params.last => AST::FunctionDeclarationParam(type:); type }

          it { is_expected.to be_a(AST::TypeFunction) }

          describe 'the type function' do
            its(:params) { is_expected.to have(1).items.and all(be_a(AST::TypeVar)) }
            its(:return_type) { is_expected.to be_a(AST::TypeApplication) }

            context 'the type application node' do
              subject { super().return_type }

              its(:args) { is_expected.to have(1).items }
            end
          end
        end
      end
    end

    context 'thunk type' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          def run(f: () -> Int) -> Int
            f()
          end
        JADE
      end

      it { is_expected.to be_a(AST::FunctionDeclaration) }

      describe 'its param type' do
        subject { super().params.first => AST::FunctionDeclarationParam(type:); type }

        it { is_expected.to be_a(AST::TypeFunction) }

        describe 'the type function' do
          its(:params) { is_expected.to be_empty }
          its(:return_type) { is_expected.to be_a(AST::TypeApplication) }
        end
      end
    end

    context 'tuple type' do
      context 'as a parameter type' do
        include_context "single expression body"

        let(:text) do
          <<~JADE
            def something(tuple: (Int, String)) -> Int
              1
            end
          JADE
        end

        it { is_expected.to be_a(AST::FunctionDeclaration) }

        describe 'the param type' do
          subject { super().params.first => AST::FunctionDeclarationParam(type:); type }

          it { is_expected.to be_a(AST::TypeTuple) }
          its(:items) { is_expected.to have(2).items }
          its('items.first') { is_expected.to be_a(AST::TypeApplication) }
          its('items.last')  { is_expected.to be_a(AST::TypeApplication) }
        end
      end

      context 'as a return type' do
        include_context "single expression body"

        let(:text) do
          <<~JADE
            def something(a: Int) -> (String, Int)
              1
            end
          JADE
        end

        it { is_expected.to be_a(AST::FunctionDeclaration) }

        describe 'the return type' do
          subject { super().return_type }

          it { is_expected.to be_a(AST::TypeTuple) }
          its(:items) { is_expected.to have(2).items }
        end
      end

      context 'three elements' do
        include_context "single expression body"

        let(:text) do
          <<~JADE
            def something(a: Int) -> (String, Int, Bool)
              1
            end
          JADE
        end

        describe 'the return type' do
          subject { super().return_type }

          its(:items) { is_expected.to have(3).items }
        end
      end
    end

    context 'operators' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          12 + 12
        JADE
      end

      it { is_expected.to be_a(AST::Node).and be_a(AST::InfixApplication) }
      its(:left) { is_expected.to be_a(AST::Literal) }
      its(:operator) { is_expected.to be_a(AST::InfixOperator).and have_attributes(value: '+') }
      its(:right) { is_expected.to be_a(AST::Literal) }

      context 'a chain of operators' do
        let(:text) do
          <<~JADE
            1 + 2 * 3 - 4 / 5
          JADE
        end

        it { is_expected.to be_a(AST::Node).and be_a(AST::InfixApplication) }
        its(:left) { is_expected.to be_a(AST::InfixApplication) }
        its(:operator) { is_expected.to be_a(AST::InfixOperator).and have_attributes(value: '/') }
        its(:right) { is_expected.to be_a(AST::Literal).and have_attributes(value: 5) }
      end

      context 'pipe forward |>' do
        let(:text) do
          <<~JADE
            12 |> identity()
          JADE
        end

        it { is_expected.to be_a(AST::InfixApplication) }
      end

      context 'pipe forward into a bare lambda' do
        let(:text) do
          <<~JADE
            n |> (m) -> { m * 2 }
          JADE
        end

        it { is_expected.to be_a(AST::InfixApplication) }
        its(:right) { is_expected.to be_a(AST::Lambda) }
      end
    end

    context 'function calls' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          add(1, 2)
        JADE
      end

      it { is_expected.to be_a(AST::FunctionCall) }
      its(:callee) { is_expected.to be_a(AST::VariableReference).and have_attributes(name: 'add') }
      its(:args) { is_expected.to have(2).items.and all(be_a(AST::Literal)) }

      context 'function callception' do
        let(:text) do
          <<~JADE
            add(add(1, 2), 3)
          JADE
        end

        it { is_expected.to be_a(AST::FunctionCall) }
        its(:callee) { is_expected.to be_a(AST::VariableReference).and have_attributes(name: 'add') }
        its(:args) { is_expected.to have(2).items.and match [an_instance_of(AST::FunctionCall), an_instance_of(AST::Literal)] }
      end

      context 'function call on a constructor' do
        let(:text) do
          <<~JADE
            Just(42)
          JADE
        end

        it { is_expected.to be_a(AST::FunctionCall) }
        its(:callee) { is_expected.to be_a(AST::ConstructorReference).and have_attributes(name: 'Just') }
      end

      context 'function call on a constructor without params' do
        let(:text) do
          <<~JADE
            Nothing()
          JADE
        end

        it { is_expected.to be_a(AST::FunctionCall) }
        its(:callee) { is_expected.to be_a(AST::ConstructorReference).and have_attributes(name: 'Nothing') }
      end

      context 'keyed call (kwargs)' do
        let(:text) do
          <<~JADE
            Person(name: "Paul", age: 55)
          JADE
        end

        it { is_expected.to be_a(AST::KeyedCall) }
        its(:callee) { is_expected.to be_a(AST::ConstructorReference).and have_attributes(name: 'Person') }
        its(:fields) { is_expected.to have(2).items.and all(be_a(AST::RecordField)) }

        context 'with a record literal arg (distinct from keyed call)' do
          let(:text) do
            <<~JADE
              Person({
                name: "Paul",
                age: 55,
              })
            JADE
          end

          it { is_expected.to be_a(AST::FunctionCall) }
          its(:args) { is_expected.to have(1).items.and all(be_a(AST::RecordLiteral)) }
        end
      end

      context 'with a placeholder argument' do
        let(:text) do
          <<~JADE
            add(_, 1)
          JADE
        end

        it { is_expected.to be_a(AST::FunctionCall) }
        its(:args) { is_expected.to match [an_instance_of(AST::Placeholder), an_instance_of(AST::Literal)] }
      end

      context 'with all placeholder arguments' do
        let(:text) do
          <<~JADE
            Person(_, _)
          JADE
        end

        it { is_expected.to be_a(AST::FunctionCall) }
        its(:args) { is_expected.to have(2).items.and all(be_a(AST::Placeholder)) }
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
      its(:name) { is_expected.to eql 'Maybe' }
      its(:type_params) { is_expected.to have(1).item }
      its(:variants) { is_expected.to have(2).items }

      describe 'variants' do
        subject { super().variants }
        
        its([0]) { is_expected.to be_a(AST::VariantDeclaration).and have_attributes(name: 'Just') }
        its([1]) { is_expected.to be_a(AST::VariantDeclaration).and have_attributes(name: 'Nothing', args: []) }
      end

      context 'followed by a constructor expression on the next line' do
        let(:text) do
          <<~JADE
            type Maybe(a)
              = Just(a)
              | Nothing
            (Just(1))
          JADE
        end

        subject do
          parse => Ok([body, _]); body.expressions
        end

        its(:size) { is_expected.to eql 2 }

        it 'parses Nothing as a no-arg variant, not consuming (Just(1))' do
          expect(subject[0]).to be_a(AST::TypeDeclaration).and have_attributes(name: 'Maybe')
          expect(subject[0].variants[1]).to have_attributes(name: 'Nothing', args: [])
        end

        it 'parses (Just(1)) as a separate top-level grouped expression' do
          expect(subject[1]).to be_a(AST::Grouping)
          expect(subject[1].expression).to be_a(AST::FunctionCall)
          expect(subject[1].expression.callee).to be_a(AST::ConstructorReference)
          expect(subject[1].expression.callee.name).to eql 'Just'
        end
      end

      context 'a single variant' do
        let(:text) do
          <<~JADE
            type Int = Int
          JADE
        end

        it { is_expected.to be_a(AST::TypeDeclaration) }
        its(:name) { is_expected.to eql 'Int' }
        its(:variants) { is_expected.to have(1).items }
      end

      context 'with a record' do
        let(:text) do
          <<~JADE
            type Date = Date(year: Int)
          JADE
        end

        it { is_expected.to be_a(AST::TypeDeclaration) }
        its(:name) { is_expected.to eql 'Date' }
        its(:variants) { is_expected.to have(1).items }
      end
    end

    context 'a constructor reference' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          Just
        JADE
      end

      it { is_expected.to be_a(AST::ConstructorReference).and have_attributes(name: 'Just') }
    end

    context 'an import declaration' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          import Maybe
        JADE
      end

      it { is_expected.to be_a(AST::ImportDeclaration).and have_attributes(module_name: 'Maybe') }
      its(:exposing) { is_expected.to be_a AST::ExposeNone }

      context 'with exposing list' do
        let(:text) do
          <<~JADE
            import Maybe exposing (Maybe)
          JADE
        end

        it { is_expected.to be_a(AST::ImportDeclaration).and have_attributes(module_name: 'Maybe') }

        describe 'its exposing' do
          subject { super().exposing }

          it { is_expected.to be_a(AST::ExposeList)}
          its(:items) { is_expected.to have(1).item }

          it 'includes Maybe' do
            expect(subject.items.first).to be_a(AST::ExposeType).and have_attributes(name: 'Maybe')
          end
        end
      end

      context 'with exposing all' do
        let(:text) do
          <<~JADE
            import Maybe exposing (..)
          JADE
        end

        it { is_expected.to be_a(AST::ImportDeclaration).and have_attributes(module_name: 'Maybe') }
        its(:exposing) { is_expected.to be_a(AST::ExposeAll) }
      end

      context 'with multiline exposing list and trailing comma' do
        let(:text) do
          <<~JADE
            import Maybe exposing (
              Just,
              Nothing,
              map,
            )
          JADE
        end

        describe 'its exposing' do
          subject { super().exposing }

          it { is_expected.to be_a(AST::ExposeList) }
          its(:items) { is_expected.to have(3).items }
        end
      end
    end

    context 'member access' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          String.empty?
        JADE
      end

      it { is_expected.to be_a(AST::MemberAccess) }
      its(:target) { is_expected.to be_a(AST::ConstructorReference).and have_attributes(name: 'String') }
      its(:name) { is_expected.to be_a(AST::VariableReference) }

      describe 'a longer chain' do
        let(:text) do
          <<~JADE
            String.Utils.empty?
          JADE
        end

        it { is_expected.to be_a(AST::MemberAccess) }
        its(:target) { is_expected.to be_a(AST::MemberAccess) }
        its(:name) { is_expected.to be_a(AST::VariableReference) }
      end
    end

    context 'qualified call' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          def empty?(str: String) -> String
            String.empty?(str)
          end
        JADE
      end

      it { is_expected.to be_a(AST::FunctionDeclaration) }

      describe 'the qualified call' do
        subject do
          super().body.expressions.first
        end

        it { is_expected.to be_a(AST::FunctionCall) }

        describe 'the callee' do
          subject { super().callee }

          it { is_expected.to be_a(AST::MemberAccess) }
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
      its(:exposing) { is_expected.to be_a(AST::ExposeList) }

      describe 'its exposing' do
        subject { super().exposing }

        its(:items) { is_expected.to have(1).item }

        it 'includes hello' do
          expect(subject.items.first).to be_a(AST::ExposeValue)
          expect(subject.items.first.name).to eql 'hello'
        end
      end

      context 'exposing everything' do
        let(:text) do
          <<~JADE
            module Test exposing (..)

            def hello(str: String) -> Bool
              String.empty?(str)
            end
          JADE
        end

        it { is_expected.to be_a(AST::Module) }
        its(:exposing) { is_expected.to be_a(AST::ExposeAll) }
      end
    end

    context 'ternary `?:`' do
      context 'simple form' do
        include_context "single expression body"

        let(:text) { 'x == 0 ? 1 : 2' }

        it { is_expected.to be_a(AST::IfThenElse) }
        its(:condition) { is_expected.to be_a(AST::InfixApplication) }
        its(:if_branch) { is_expected.to be_a(AST::Body) }
        its(:else_branch) { is_expected.to be_a(AST::Body) }
      end

      context 'function-call condition' do
        include_context "single expression body"

        let(:text) { 'String.empty?("") ? 1 : 2' }

        it { is_expected.to be_a(AST::IfThenElse) }
        its(:condition) { is_expected.to be_a(AST::FunctionCall) }
      end

      context 'right-associative chain' do
        include_context "single expression body"

        let(:text) { 'c1 ? "a" : c2 ? "b" : "c"' }

        it { is_expected.to be_a(AST::IfThenElse) }
        its(:'if_branch.expressions.first.value') { is_expected.to eql 'a' }
        its(:'else_branch.expressions.first') { is_expected.to be_a(AST::IfThenElse) }
      end

      context 'with infix in the condition' do
        include_context "single expression body"

        let(:text) { 'big ? n * 2 : n' }

        describe 'the if-branch' do
          subject { super().if_branch.expressions.first }

          it { is_expected.to be_a(AST::InfixApplication) }
        end
      end

      context 'as a function call argument' do
        include_context "single expression body"

        let(:text) { 'f(c ? a : b)' }

        it { is_expected.to be_a(AST::FunctionCall) }
        its(:'args.first') { is_expected.to be_a(AST::IfThenElse) }
      end

      context 'spanning multiple lines (formatter round-trip shape)' do
        include_context "single expression body"

        let(:text) do
          <<~JADE
            c ? a_long_then_value : an_even_longer_else_value
          JADE
        end

        it { is_expected.to be_a(AST::IfThenElse) }
        its(:'if_branch.expressions.first') { is_expected.to be_a(AST::VariableReference) }
        its(:'else_branch.expressions.first') { is_expected.to be_a(AST::VariableReference) }
      end
    end

    context 'lambda' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          (one, two) -> { one + two }
        JADE
      end

      it { is_expected.to be_a(AST::Lambda) }
      its(:params) { is_expected.to have(2).items.and all(be_a(AST::Pattern::Binding)) }
      its(:body) { is_expected.to be_a(AST::Body) }

      context 'with constructor pattern param' do
        let(:text) do
          <<~JADE
            (Just(x)) -> { x }
          JADE
        end

        it { is_expected.to be_a(AST::Lambda) }
        its(:params) { is_expected.to have(1).item }
        it 'has a constructor pattern param' do
          expect(subject.params.first).to be_a(AST::Pattern::Constructor)
        end
      end

      context 'with wildcard param' do
        let(:text) do
          <<~JADE
            (_) -> { 42 }
          JADE
        end

        it { is_expected.to be_a(AST::Lambda) }
        it 'has a wildcard pattern param' do
          expect(subject.params.first).to be_a(AST::Pattern::Wildcard)
        end
      end
    end

    context 'grouping' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          (1 + 2)
        JADE
      end

      it { is_expected.to be_a(AST::Grouping) }

      context 'in the middle of an expression' do
        let(:text) do
          <<~JADE
            1 * (1 + 2) * 3
          JADE
        end

        it { is_expected.to be_a(AST::InfixApplication) }

        describe 'the expression' do
          it 'has a grouping' do
            expect(subject.left.right).to be_a(AST::Grouping)
          end
        end
      end
    end

    context 'tuple' do
      include_context "single expression body"

      context 'two elements' do
        let(:text) do
          <<~JADE
            (1, 2)
          JADE
        end

        it { is_expected.to be_a(AST::Tuple) }
        its(:items) { is_expected.to have(2).items }
        its('items.first') { is_expected.to be_a(AST::Literal) }
        its('items.last')  { is_expected.to be_a(AST::Literal) }
      end

      context 'three elements' do
        let(:text) do
          <<~JADE
            (1, 2, 3)
          JADE
        end

        it { is_expected.to be_a(AST::Tuple) }
        its(:items) { is_expected.to have(3).items }
      end

      context 'single element is still a grouping' do
        let(:text) do
          <<~JADE
            (1)
          JADE
        end

        it { is_expected.to be_a(AST::Grouping) }
      end

      context 'lambda with same syntax is not a tuple' do
        let(:text) do
          <<~JADE
            (a, b) -> { a }
          JADE
        end

        it { is_expected.to be_a(AST::Lambda) }
      end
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

      its(:expression) { is_expected.to be_a AST::Literal }
      its(:branches) { is_expected.to have(2).items.and all(be_a(AST::CaseOfBranch)) }

      describe 'the literal branch' do
        subject { super().branches.first }

        its(:pattern) { is_expected.to be_a(AST::Pattern::Literal) }
        its(:body) { is_expected.to be_a(AST::Body) }
      end

      describe 'the wildcard branch' do
        subject { super().branches[1] }

        its(:pattern) { is_expected.to be_a(AST::Pattern::Wildcard) }
        its(:body) { is_expected.to be_a(AST::Body) }
      end

      context 'with binding and constructor' do
        let(:text) do
          <<~JADE
            case Just(1)
            in Nothing then 0
            in Just(x) then x
            end
          JADE
        end

        describe 'the Nothing branch' do
          subject { super().branches.first }

          its(:pattern) { is_expected.to be_a(AST::Pattern::Constructor) }
        end

        describe 'the Just branch' do
          subject { super().branches[1] }

          its(:pattern) { is_expected.to be_a(AST::Pattern::Constructor) }

          context 'its patterns' do
            subject { super().pattern }

            its(:constructor) { is_expected.to be_a(AST::ConstructorReference).and have_attributes(name: 'Just') }
            its(:patterns) { is_expected.to have(1).item.and all(be_a(AST::Pattern::Binding)) }
          end
        end
      end

      context 'with record pattern' do
        let(:text) do
          <<~JADE
            case { name: "Pepe" }
            in { name: } then name
            end
          JADE
        end

        describe 'the branch' do
          subject { super().branches.first }

          its(:pattern) { is_expected.to be_a(AST::Pattern::Record) }

          describe 'the record pattern' do
            subject { super().pattern }

            its(:fields) { is_expected.to have(1).items.and all(be_a(AST::Pattern::RecordField)) }

            describe 'the record pattern field' do
              subject { super().fields.first }

              its(:name) { is_expected.to eql "name" }
              its(:pattern) { is_expected.to be_a(AST::Pattern::Binding).and have_attributes(name: 'name') }
            end
          end
        end

        context 'with record pattern sugared' do
          let(:text) do
            <<~JADE
              case { name: "Pepe" }
              in { name: } then name
              end
            JADE
          end

          describe 'the branch' do
            subject { super().branches.first }

            its(:pattern) { is_expected.to be_a(AST::Pattern::Record) }

            describe 'the record pattern' do
              subject { super().pattern }

              its(:fields) { is_expected.to have(1).items.and all(be_a(AST::Pattern::RecordField)) }

              describe 'the record pattern field' do
                subject { super().fields.first }

                its(:name) { is_expected.to eql "name" }
                its(:pattern) { is_expected.to be_a(AST::Pattern::Binding).and have_attributes(name: 'name') }
              end
            end
          end
        end
      end
    end

    context 'list' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          [12, 42]
        JADE
      end

      it { is_expected.to be_a AST::List }
      its(:items) { is_expected.to all(be_a(AST::Literal)) }
    end

    context 'comment' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          # This is a comment
          type Pepe = Lala
        JADE
      end

      it { is_expected.to be_a AST::TypeDeclaration }
    end

    describe 'record literal' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          {
            a: "Hello",
            b: 2,
          }
        JADE
      end

      it { is_expected.to be_a AST::RecordLiteral }
      its(:fields) { is_expected.to have(2).items.and all(be_a(AST::RecordField)) }
    end

    describe 'record update' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          { a | b: 2 }
        JADE
      end

      it { is_expected.to be_a AST::RecordUpdate }
      its(:base) { is_expected.to be_a(AST::VariableReference).and have_attributes(name: 'a') }
      its(:fields) { is_expected.to have(1).items.and all(be_a(AST::RecordField)) }

      context 'with operation' do
        let(:text) do
          <<~JADE
            def pauls_birthday -> Person
              paul_before_today = paul()
              { paul_before_today | age: paul_before_today.age + 1 }
            end
          JADE
        end

        it { is_expected.to be_a AST::FunctionDeclaration }

        describe 'the record update' do
          subject { super().body.expressions.last }

          it { is_expected.to be_a AST::RecordUpdate }
          its(:base) { is_expected.to be_a(AST::VariableReference).and have_attributes(name: 'paul_before_today') }
        end
      end
    end

    describe 'record update sugar' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          .b=
        JADE
      end

      it { is_expected.to be_a AST::RecordUpdateSugar }
      its(:field_key) { is_expected.to eql 'b' }
    end

    describe 'record access sugar' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          .b
        JADE
      end

      it { is_expected.to be_a AST::RecordAccessSugar }
      its(:field_key) { is_expected.to eql 'b' }
    end

    context 'a record type expression' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          def add -> { name: String, age: Int }
            {
              name: "Paul",
              age: 55,
            }
          end
        JADE
      end

      it { is_expected.to be_a AST::FunctionDeclaration }
      its(:return_type) { is_expected.to be_a(AST::TypeRecord) }

      describe 'the type record' do
        subject { super().return_type }

        its(:fields) do
          is_expected.to have(2).items
          is_expected.to have_key('name')
          is_expected.to have_key('age')
        end

        describe "name field" do
          subject { super().fields['name'] }

          it { is_expected.to be_a(AST::TypeApplication) }
          its(:constructor) { is_expected.to be_a(AST::TypeName).and have_attributes(type: 'String') }
        end

        describe "age field" do
          subject { super().fields['age'] }

          it { is_expected.to be_a(AST::TypeApplication) }
          its(:constructor) { is_expected.to be_a(AST::TypeName).and have_attributes(type: 'Int') }
        end
      end

      context 'an open record type' do
        let(:text) do
          <<~JADE
            def name(thing: { a | name: String }) -> String
              thing.name
            end
          JADE
        end

        it { is_expected.to be_a AST::FunctionDeclaration }
        its(:params) { is_expected.to have(1).item }

        describe 'the first param' do
          subject { super().params.first }

          its(:name) { is_expected.to eql 'thing' }
          its(:type) { is_expected.to be_a(AST::TypeRecord) }

          describe 'the record type' do
            subject { super().type }

            its(:fields) { is_expected.to have(1).item }
            its(:row_var) { is_expected.to be_a(AST::TypeParam).and have_attributes(name: 'a') }
          end
        end
      end
    end

    describe 'interop import' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          uses Jade::Date with
            today : Int
          end
        JADE
      end

      it { is_expected.to be_a(AST::InteropImportDeclaration) }
      its(:module) { is_expected.to be_a(AST::InteropModule).and have_attributes(name: 'Jade::Date') }
      its(:functions) { is_expected.to have(1).item.and all(be_a(AST::InteropFunction)) }

      describe 'the function' do
        subject { super().functions.first }
        its(:name) { is_expected.to eql 'today' }
        its(:type) { is_expected.to be_a(AST::TypeApplication) }
        it { expect(subject.type.constructor.type).to eql 'Int' }
      end

      context 'with multiple functions' do
        let(:text) do
          <<~JADE
            uses Jade::Date with
              today : Int,
              today_plus_days : Int -> Int
            end
          JADE
        end

        it { is_expected.to be_a(AST::InteropImportDeclaration) }
        its(:functions) { is_expected.to have(2).items }
      end

      context 'with capability tags' do
        let(:text) do
          <<~JADE
            uses Jade::Store with
              plain : Int,
              bare as read : Int,
              several as (read, write) : Int,
              qualified as Infra.Mail.send : Int
            end
          JADE
        end

        def tags_of(name)
          subject
            .functions
            .find { it.name == name }
            .tags
            .map { (it.path + [it.name]).join('.') }
        end

        it 'leaves an untagged port with none' do
          expect(tags_of('plain')).to be_empty
        end

        it 'reads a bare tag' do
          expect(tags_of('bare')).to eql ['read']
        end

        it 'reads a parenthesised list' do
          expect(tags_of('several')).to eql %w[read write]
        end

        it 'reads a qualified tag' do
          expect(tags_of('qualified')).to eql ['Infra.Mail.send']
        end

        it 'does not read the next declaration as a second tag' do
          expect(subject.functions.map(&:name)).to eql %w[plain bare several qualified]
        end
      end
    end

    describe 'interop import' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          struct Person = { name: String }
        JADE
      end

      it { is_expected.to be_a(AST::StructDeclaration) }
    end

    describe 'type alias' do
      include_context "single expression body"

      context 'aliasing a primitive' do
        let(:text) do
          <<~JADE
            type alias UserId = Int
          JADE
        end

        it { is_expected.to be_a(AST::TypeAliasDeclaration) }
        its(:name) { is_expected.to eql 'UserId' }
        its(:type_params) { is_expected.to be_empty }
        its(:body_type) { is_expected.to be_a(AST::TypeApplication) }
      end

      context 'aliasing a tuple' do
        let(:text) do
          <<~JADE
            type alias Point = (Int, Int)
          JADE
        end

        it { is_expected.to be_a(AST::TypeAliasDeclaration) }
        its(:body_type) { is_expected.to be_a(AST::TypeTuple) }
      end

      context 'parameterised alias' do
        let(:text) do
          <<~JADE
            type alias Pair(a) = (a, a)
          JADE
        end

        it { is_expected.to be_a(AST::TypeAliasDeclaration) }
        its(:type_params) { is_expected.to have(1).item }
        its(:body_type) { is_expected.to be_a(AST::TypeTuple) }
      end

      context 'aliasing a function type' do
        let(:text) do
          <<~JADE
            type alias Handler = Int -> Int
          JADE
        end

        it { is_expected.to be_a(AST::TypeAliasDeclaration) }
        its(:body_type) { is_expected.to be_a(AST::TypeFunction) }
      end

      context 'a union whose name is not `alias`' do
        let(:text) do
          <<~JADE
            type Alias
              = A
              | B
          JADE
        end

        it { is_expected.to be_a(AST::TypeDeclaration) }
      end
    end

    describe '`alias` outside a type declaration' do
      include_context "single expression body"

      context 'as a record field' do
        let(:text) do
          <<~JADE
            type alias Named = { alias: String }
          JADE
        end

        it { is_expected.to be_a(AST::TypeAliasDeclaration) }
        its(:body_type) { is_expected.to be_a(AST::TypeRecord) }
      end

      context 'as a struct field' do
        let(:text) do
          <<~JADE
            struct Column = { alias: String }
          JADE
        end

        it { is_expected.to be_a(AST::StructDeclaration) }
      end
    end

    describe 'not_eq' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          1 != 2
        JADE
      end

      it { is_expected.to be_a(AST::InfixApplication) }
    end

    describe 'invalid operator (Haskell /=)' do
      let(:text) do
        <<~JADE
          1 /= 2
        JADE
      end

      subject { parse => Err(err); err }

      it { is_expected.to be_kind_of(Parsing::InvalidOperatorError) }
      its(:message) { is_expected.to include('Invalid operator "/="') }
      its(:message) { is_expected.to include('Use `!=` for inequality') }
      its(:hint) { is_expected.to eql 'Use `!=` for inequality.' }
    end

    xdescribe 'interface' do
    end

    describe 'implements' do
      include_context "single expression body"

      let(:text) do
        <<~JADE
          implements Eq(Pepe) with
            (==): eq_pepe
          end
        JADE
      end

      it { is_expected.to be_a(AST::Implementation) }
    end
  end

  describe 'parse errors' do
    let(:source) { Source.new(uri: 'test', text:) }
    subject(:result) { Lexer.tokenize(source).then { Parsing.parse(it, source:) } }

    shared_examples 'a committed parse error' do
      it 'returns Err' do
        expect(result).to be_error
      end

      it 'returns a Parsing::Error' do
        result => Err(err)
        expect(err).to be_a(Parsing::Error)
      end
    end

    context 'an incomplete module header' do
      let(:text) { "module Pepe exposing\n" }

      include_examples 'a committed parse error'

      it { result => Err(err); expect(err.message).to eq('Unexpected end of input, expected lparen') }
    end

    context 'a module with no body' do
      let(:text) { "module Pepe exposing (something)\n" }

      include_examples 'a committed parse error'

      it do
        result => Err(err)
        expect(err.message)
          .to eq('Unexpected end of input, expected a declaration or an expression')
      end
    end

    context 'an empty function body' do
      let(:text) do
        <<~JADE
          def f -> Int
          end
        JADE
      end

      include_examples 'a committed parse error'

      it { result => Err(err); expect(err).to be_a(Parsing::MissingBodyError) }

      it 'names the missing body rather than the token it stopped on' do
        result => Err(err)

        expect(err.message)
          .to eq('While parsing function declaration: Unexpected token "end", ' \
                 'expected an expression (a body has to produce a value)')
      end

      it 'spans the declaration, rather than marking the `end`' do
        result => Err(err)

        expect(text[err.span]).to eq("def f -> Int\nend")
      end
    end

    context 'a call whose parenthesis opens a new line' do
      let(:text) do
        <<~JADE
          def f(p: (Int, Int)) -> Int
            (x, y) = p
            x
          end
        JADE
      end

      it 'is a tuple binding, not a call on the line above' do
        result => Ok([ast, _])

        expect(ast.expressions.first.body.expressions.first)
          .to be_a(AST::Assign)
      end
    end

    context 'an empty if branch' do
      let(:text) do
        <<~JADE
          def f -> Int
            if True then
            else
              1
            end
          end
        JADE
      end

      include_examples 'a committed parse error'

      it { result => Err(err); expect(err).to be_a(Parsing::MissingBodyError) }

      it 'spans the empty arm, not the whole function around it' do
        result => Err(err)

        expect(text[err.span]).to eq("if True then\n  else")
      end
    end

    context 'a statement that cannot start' do
      let(:text) do
        <<~JADE
          def f -> List(Int)
            [_, 10]
          end
        JADE
      end

      include_examples 'a committed parse error'

      it 'names what was wanted, not the last alternative tried' do
        result => Err(err)

        expect(err.message)
          .to eq('While parsing function declaration: Unexpected token "[", expected an expression')
      end
    end

    context 'function declaration without -> and return type' do
      let(:text) do
        <<~JADE
          def pepe
          end
        JADE
      end

      include_examples 'a committed parse error'

      it { result => Err(err); expect(err.message).to eq('While parsing function declaration: Unexpected token "end", expected arrow') }
    end

    context 'function declaration without return type after ->' do
      let(:text) do
        <<~JADE
          def pepe() ->
          end
        JADE
      end

      include_examples 'a committed parse error'

      it { result => Err(err); expect(err.message).to eq('While parsing function declaration: Unexpected token "end", expected a type') }
    end

    context 'incomplete type declaration' do
      let(:text) do
        <<~JADE
          type Foo =
        JADE
      end

      include_examples 'a committed parse error'

      it { result => Err(err); expect(err.message).to eq('While parsing type declaration: Unexpected end of input, expected constant') }
    end

    context 'type declaration with leading `|`' do
      let(:text) do
        <<~JADE
          type Foo =
            | A
            | B
        JADE
      end

      include_examples 'a committed parse error'

      it 'hints that the leading `|` form is unsupported' do
        result => Err(err)
        expect(err.message).to include('leading `|` isn\'t supported')
        expect(err.message).to include('type Foo = A | B')
      end
    end

    context 'reserved keyword used as a function name' do
      let(:text) do
        <<~JADE
          def with -> Int
            1
          end
        JADE
      end

      include_examples 'a committed parse error'

      it 'hints that the name is a reserved keyword' do
        result => Err(err)
        expect(err.message).to include('Unexpected token "with", expected identifier')
        expect(err.message).to include('`with` is a reserved keyword')
      end
    end

    context 'reserved keyword used as a parameter name' do
      let(:text) do
        <<~JADE
          def foo(in: Int) -> Int
            1
          end
        JADE
      end

      include_examples 'a committed parse error'

      it 'surfaces the reserved-keyword hint instead of backtracking' do
        result => Err(err)
        expect(err.message).to include('Unexpected token "in", expected identifier')
        expect(err.message).to include('`in` is a reserved keyword')
      end
    end

    context 'uses block with a newline instead of a comma' do
      let(:text) do
        <<~JADE
          uses KeyValue with
            members : String -> Task(List(String), String)
            entries : (String, Int) -> Task(List(String), String)
          end
        JADE
      end

      include_examples 'a committed parse error'

      it 'hints that the entries are comma-separated' do
        result => Err(err)
        expect(err.message).to include('Unexpected token "entries", expected end')
        expect(err.message).to include('separated by `,`')
      end
    end

    context 'interface block with a newline instead of a comma' do
      let(:text) do
        <<~JADE
          interface Show(a) with
            show : a -> String
            show_all : List(a) -> String
          end
        JADE
      end

      include_examples 'a committed parse error'

      it 'hints that the entries are comma-separated' do
        result => Err(err)
        expect(err.message).to include('separated by `,`')
      end
    end

    context 'record update written with `=` (Elm style)' do
      let(:text) do
        <<~JADE
          def foo(d: D) -> D
            { d | amount = 5 }
          end
        JADE
      end

      include_examples 'a committed parse error'

      it 'hints that fields use `:`' do
        result => Err(err)
        expect(err.message).to include('Unexpected token "=", expected colon')
        expect(err.message).to include('use `:`, not `=`')
      end
    end

    context 'record literal written with `=` (Elm style)' do
      let(:text) do
        <<~JADE
          def foo -> D
            { amount = 5 }
          end
        JADE
      end

      include_examples 'a committed parse error'

      it 'hints that record fields use `:`' do
        result => Err(err)
        expect(err.message).to include('record fields use `:`, not `=`')
      end
    end

    context 'incomplete struct declaration' do
      let(:text) do
        <<~JADE
          struct Bar =
        JADE
      end

      include_examples 'a committed parse error'

      it { result => Err(err); expect(err.message).to eq('While parsing struct declaration: Unexpected end of input, expected lbrace') }
    end

    context 'incomplete implementation' do
      let(:text) do
        <<~JADE
          implements Eq(
        JADE
      end

      include_examples 'a committed parse error'

      it { result => Err(err); expect(err.message).to eq('While parsing implementation: Unexpected end of input, expected identifier') }
    end

    context 'case branch needs `then` before an inline body' do
      let(:text) do
        <<~JADE
          def f -> String
            case 1
            in Pepe "12"
            end
          end
        JADE
      end

      include_examples 'a committed parse error'

      it 'message points the user at `then`' do
        result => Err(err)
        expect(err.message).to include('needs `then`')
        expect(err.message).to include('on the same line as `in`')
      end
    end

    context 'bad declaration mid-file does not silently truncate' do
      let(:text) do
        <<~JADE
          x = 1
          def broken
          end
          y = 2
        JADE
      end

      it 'returns Err rather than a partial Ok body' do
        expect(result).to be_error
      end

      it { result => Err(err); expect(err.message).to eq('While parsing function declaration: Unexpected token "end", expected arrow') }
    end
  end
end
