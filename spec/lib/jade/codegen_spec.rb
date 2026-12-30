require 'spec_helper'

require 'jade/ast'
require 'jade/frontend'
require 'jade/parsing'
require 'jade/lexer'
require 'jade/codegen'

module Jade
  describe Codegen do
    let(:source) do
      Source.new(uri: 'test', text:)
    end

    let(:generation) do
      Lexer
        .tokenize(source)
        .then { Parsing.parse(it, source:) }
        .and_then { |(ast, _)| Frontend.run(ast) }
        .map  { Codegen.generate(*it) }
    end

    subject { generation => Ok(code); code }

    context 'an int literal' do
      let(:text) do
        <<~JADE
          42
        JADE
      end

      it { is_expected.to eql "42" }
    end

    context 'a string literal' do
      let(:text) do
        <<~JADE
          "Pepe"
        JADE
      end

      it { is_expected.to eql '"Pepe"' }
    end

    context 'a boolean literal' do
      let(:text) do
        <<~JADE
          True
        JADE
      end

      it { is_expected.to eql "true" }
    end

    context 'variable binding and reference' do
      let(:text) do
        <<~JADE
          finish = "Hei"
          spanish = "Hola"

          spanish
        JADE
      end

      it { is_expected.to eql "finish = \"Hei\"\nspanish = \"Hola\"\nspanish" }
    end

    context 'function' do
      let(:text) do
        <<~JADE
          def add(a: Int, b: Int) -> Int
            a
          end
        JADE
      end

      it { is_expected.to eql "def add(a, b)\n  a\nend" }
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

      it { is_expected.to include "__Test__::Internal.add(1, 2)" }
    end

    context 'type def' do
      let(:text) do
        <<~JADE
          type Maybe(a)
            = Just(a)
            | Nothing
        JADE
      end

      it 'emits Data classes with sibling-aware predicates' do
        expect(subject).to include "Just = Data.define(:_1) do\n"
        expect(subject).to include "def just?; true; end"
        expect(subject).to include "def nothing?; false; end"
        expect(subject).to include "Nothing = Jade.nullary do\n"
      end

      context 'and reference' do
        let(:text) do
          <<~JADE
            type Maybe(a)
              = Just(a)
              | Nothing
            Just(12)
          JADE
        end

        it 'emits the constructor call after the type definitions' do
          expect(subject).to include '__Test__::Just[12]'
        end
      end
    end

    context 'qualified and unqualified references' do
      let(:text) do
        <<~JADE
          def empty?(str: String) -> Bool
            String.empty?(str)
          end
        JADE
      end

      it { is_expected.to eql "def empty?(str)\n  str.empty?\nend" }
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

      it { is_expected.to include "require 'jade/runtime'\nrequire_relative 'maybe'\nrequire_relative 'result'"}

      it 'wraps function defs in Internal under the outer module' do
        is_expected.to include(
          "module Test\n" \
          "  extend self\n\n" \
          "  module Internal\n" \
          "    extend self\n\n" \
          "    def hello(str)\n" \
          "      str.empty?\n" \
          "    end\n" \
          "  end"
        )
      end

      it 'emits the boundary wrapper for eligible fns' do
        is_expected.to include("def self.hello(str)")
        is_expected.to include("Jade::Interop::Boundary.string")
      end
    end

    context 'boundary specialization for a flat struct' do
      let(:text) do
        <<~JADE
          module Test exposing (Person, identity)

          struct Person = {
            name: String,
            age: Int,
          }

          def identity(person: Person) -> Person
            person
          end
        JADE
      end

      it 'emits a decode_<Module>__<Name> helper that builds the struct from a hash' do
        is_expected.to include("def self.decode_Test__Person(value)")
        is_expected.to include('Jade::Interop::Boundary.hash("Person", value)')
        is_expected.to include('Jade::Interop::Boundary.string("String", h["name"], ".name")')
        is_expected.to include('Jade::Interop::Boundary.integer("Int", h["age"], ".age")')
      end

      it 'emits an encode_<Module>__<Name> helper that returns a hash literal' do
        is_expected.to include("def self.encode_Test__Person(p)")
        is_expected.to include('"name" => p.name')
        is_expected.to include('"age" => p.age')
      end

      it 'routes the public wrapper through the helpers, naming the argument' do
        is_expected.to include('encode_Test__Person(Internal.identity(')
        is_expected.to include(
          'Jade::Interop::Boundary.at("Test.identity(person)") { decode_Test__Person(person) }',
        )
      end

      it 'skips the descriptor cache for the specialized type' do
        is_expected.not_to include("BOUNDARY_DEC_")
        is_expected.not_to include("BOUNDARY_ENC_")
      end
    end

    context 'boundary specialization for a struct with a nested struct field' do
      let(:text) do
        <<~JADE
          module Test exposing (Person, identity)

          struct Address = {
            street: String,
            city: String,
          }

          struct Person = {
            name: String,
            address: Address,
          }

          def identity(person: Person) -> Person
            person
          end
        JADE
      end

      it 'emits helpers for both the outer and the nested struct' do
        is_expected.to include("def self.decode_Test__Person(value)")
        is_expected.to include("def self.decode_Test__Address(value)")
        is_expected.to include("def self.encode_Test__Person(p)")
        is_expected.to include("def self.encode_Test__Address(p)")
      end

      it 'chains the outer helper through the nested helper' do
        is_expected.to include("decode_Test__Address(h[\"address\"])")
        is_expected.to include('"address" => encode_Test__Address(p.address)')
      end

      it 'still skips the descriptor cache' do
        is_expected.not_to include("BOUNDARY_DEC_")
        is_expected.not_to include("BOUNDARY_ENC_")
      end
    end

    context 'boundary specialization for List(struct)' do
      let(:text) do
        <<~JADE
          module Test exposing (Todo, list_todos)

          struct Todo = {
            id: Int,
            title: String,
          }

          def list_todos(todos: List(Todo)) -> List(Todo)
            todos
          end
        JADE
      end

      it 'emits decode_Test__Todo and encode_Test__Todo helpers' do
        is_expected.to include("def self.decode_Test__Todo(value)")
        is_expected.to include("def self.encode_Test__Todo(p)")
      end

      it 'maps decode_Test__Todo over the input array' do
        is_expected.to include(
          'Jade::Interop::Boundary.elements(' \
            'Jade::Interop::Boundary.array("List(Todo)", todos, "Test.list_todos(todos)"), ' \
            '"Test.list_todos(todos)") { |item| decode_Test__Todo(item) }'
        )
      end

      it 'maps encode_Test__Todo over the return array' do
        is_expected.to include(".map { |item| encode_Test__Todo(item) }")
      end

      it 'skips the descriptor cache' do
        is_expected.not_to include("BOUNDARY_DEC_")
        is_expected.not_to include("BOUNDARY_ENC_")
      end
    end

    context 'boundary specialization for Maybe(struct)' do
      let(:text) do
        <<~JADE
          module Test exposing (Todo, find_first)

          struct Todo = {
            id: Int,
            title: String,
          }

          def find_first(todos: List(Todo)) -> Maybe(Todo)
            List.head(todos)
          end
        JADE
      end

      it 'binds the receiver via .then for the Maybe encode' do
        is_expected.to include(
          ".then { |value| value.is_a?(::Jade::Maybe::Just) ? encode_Test__Todo(value._1) : nil }"
        )
      end

      it 'still emits encode_Test__Todo / decode_Test__Todo helpers' do
        is_expected.to include("def self.encode_Test__Todo(p)")
        is_expected.to include("def self.decode_Test__Todo(value)")
      end

      it 'skips the descriptor cache' do
        is_expected.not_to include("BOUNDARY_DEC_")
        is_expected.not_to include("BOUNDARY_ENC_")
      end
    end

    context 'if then else' do
      let(:text) do
        <<~JADE
          String.empty?("") ? 1 : 2
        JADE
      end

      it { is_expected.to eql "if (\"\".empty?)\n  1\nelse\n  2\nend" }
    end

    context 'case of' do
      let(:text) do
        <<~JADE
          case 1
          in 1 then 1
          else 2
          end
        JADE
      end

      it { is_expected.to eql "case 1\nwhen 1 then 1\nelse 2\nend" }

      context 'with variable binding branches' do
        let(:text) do
          <<~JADE
            case 1
            in 1 then 1
            in x then x
            end
          JADE
        end

        it { is_expected.to eql "case 1\nin 1 then 1\nin x then x\nend" }
      end

      context 'with constructor branches' do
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

        it { is_expected.to include "in ::__Test__::Nothing then 0\nin ::__Test__::Just(x) then x\nend" }
      end

      context 'with record pattern' do
        let(:text) do
          <<~JADE
            case { name: "Pepe" }
            in { name: "Pepe" } then True
            else False
            end
          JADE
        end

        it { is_expected.to include 'in { name: "Pepe" } then true' }
      end
    end

    describe 'a match in a function' do
      let(:text) do
        <<~JADE
          module Matches exposing (Box, Shape(..), Tag(..), area, band, boxed, corner, first, flag, full, label, nested, sized)

          type Shape
            = Circle(Int)
            | Rectangle(Int, Int)
            | Empty


          type Tag
            = Named({ name: String, size: Int })
            | Plain


          struct Box = { size: Maybe(Int) }


          def box(n: Int) -> Box
            Box(Just(n))
          end


          def boxed(n: Int) -> Int
            case box(n).size
            in Just(made) then made
            in Nothing then 0
            end
          end


          def sized(b: Box) -> Int
            case b.size
            in Just(held) then held
            in Nothing then 0
            end
          end


          def full(shape: Shape) -> Bool
            case area(shape)
            in ..0 then False
            in 1.. then True
            end
          end


          def area(shape: Shape) -> Int
            case shape
            in Circle(r) then r
            in Rectangle(w, _) then w
            in Empty then 0
            end
          end


          def band(age: Int) -> String
            case age
            in ..-1 then "unborn"
            in 0..17 then "child"
            in 18.. then "adult"
            end
          end


          def corner(shape: Shape) -> Int
            case shape
            in Circle(0) then 0
            else 1
            end
          end


          def first(xs: List(Int)) -> Int
            case xs
            in [x | _] then x
            in [] then 0
            end
          end


          def flag(n: Int) -> Int
            case n
            in 0 then 1
            in other then other
            end
          end


          def label(tag: Tag) -> String
            case tag
            in Named({ name: n }) then n
            in Plain then "plain"
            end
          end


          def nested(shape: Shape) -> Int
            case area(shape)
            in 0 then 0
            in n then n
            end
          end

        JADE
      end

      it 'tests the constructor and reads its fields' do
        is_expected.to include Codegen::Pretty.indent(<<~RUBY, 3)
          case shape
          when ::Matches::Circle then
            r = shape._1
            r
          when ::Matches::Rectangle then
            w = shape._1
            w
          when ::Matches::Empty then 0
          else ::Kernel.raise ::NoMatchingPatternError, shape.inspect
          end
        RUBY
      end

      it 'tests ranges' do
        is_expected.to include %(when ..-1 then "unborn"\n)
        is_expected.to include %(when 18.. then "adult"\n)
      end

      it 'reads the fields of a keyed variant by name' do
        is_expected.to include "n = tag.name\n"
      end

      it 'binds the whole value in the last branch' do
        is_expected.to include Codegen::Pretty.indent("else\n  other = n\n  other\nend", 3)
      end

      it 'keeps case/in for a pattern inside a pattern' do
        is_expected.to include 'in ::Matches::Circle(0) then 0'
      end

      it 'keeps case/in for a list pattern' do
        is_expected.to include 'in [x, *] then x'
      end

      it 'tests a field of a variable' do
        is_expected.to include 'held = b.size._1'
      end

      it 'keeps case/in for a call it would have to repeat' do
        is_expected.to include 'in n then n'
        is_expected.to include 'in ::Jade::Maybe::Just(made) then made'
        is_expected.to include 'in ..0 then false'
      end
    end

    describe 'lambda' do
      let(:text) do
        <<~JADE
          (a, b) -> { a + b }
        JADE
      end

      it { is_expected.to eql "->(a, b) { (a + b) }" }

      context 'with a constructor pattern param' do
        let(:text) do
          <<~JADE
            type Box(a) = Box(a)

            fn = (Box(x)) -> { x }
          JADE
        end

        it { is_expected.to include "->(__p0__) {\n  __p0__ => ::__Test__::Box(x)\n  x\n}" }
      end

      context 'with a wildcard param' do
        let(:text) do
          <<~JADE
            (_) -> { 42 }
          JADE
        end

        it { is_expected.to eql "->(_) { 42 }" }
      end
    end

    describe 'infix and groupings' do
      let(:text) do
        <<~JADE
          1 * 2 + 3 * 4
        JADE
      end

      it { is_expected.to eql "((1 * 2) + (3 * 4))" }

      context 'with grouping' do
        let(:text) do
          <<~JADE
            1 * (2 + 3) * 4
          JADE
        end


        it { is_expected.to eql "((1 * ((2 + 3))) * 4)" }
      end
    end

    describe 'record literal' do
      let(:text) do
        <<~JADE
          {
            a: "hello",
            b: 42,
          }
        JADE
      end

      it { is_expected.to eql "Jade::Runtime.record(:a, :b)[\"hello\", 42]" }
    end

    describe 'record access' do
      let(:text) do
        <<~JADE
          {
            a: "hello",
            b: 42,
          }.a
        JADE
      end

      it { is_expected.to eql "Jade::Runtime.record(:a, :b)[\"hello\", 42].a" }
    end

    # A dictionary built from concrete implementations is the same object
    # on every call, so building it per call was pure allocation.
    describe 'a constant dictionary' do
      let(:text) do
        <<~JADE
          module Totals exposing (one, two)

          def one(xs: List(Int)) -> Int
            List.sum(xs)
          end


          def two(xs: List(Int)) -> Int
            List.sum(xs) + 1
          end
        JADE
      end

      it 'is built once and shared by both call sites' do
        expect(subject).to include 'def self.dict_0'
        expect(subject).to include '@dict_0 ||= [{ "(+)" =>'
        expect(subject.scan('.call(::Totals.dict_0)').size).to eq 2
      end

      it 'is frozen, since two call sites now hold the same object' do
        expect(subject).to match(/@dict_0 \|\|= .*\.freeze/)
      end

      # A dictionary can hold the result of calling a module function whose
      # own body names another dictionary. Built at load in the order they
      # are written, that second one could still be undefined.
      it 'is built on first use, not while the module is loading' do
        expect(subject).to include '@dict_0 = nil'
        expect(subject).not_to match(/^\s*DICT_0 =/)
      end
    end

    describe 'a dictionary the caller supplies' do
      let(:text) do
        <<~JADE
          module Totals exposing (largest)

          def larger(a: a, b: a) -> a
            case compare(a, b)
            in GT then a
            else b
            end
          end


          def largest(xs: List(Int), seed: Int) -> Int
            List.fold(xs, seed, larger)
          end
        JADE
      end

      it 'stays hoisted where the type is known' do
        expect(subject).to include '@dict_0 ||= { "compare" =>'
      end

      it 'keeps the parameter where it is not' do
        expect(subject).to include '__dict0__'
      end
    end

    describe 'using an interop import' do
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

      it 'emits a task_call with the resolved decoders' do
        expect(subject).to include 'Jade::Runtime.task_call(Jade::Date, :today,'
        expect(subject).to include "Jade::Runtime.intr('Decode.int').call()"
        expect(subject).to include 'Jade::Decode::Desc::Pass[]'
      end
    end

    describe 'struct declaration' do
      let(:text) do
        <<~JADE
          struct Person = {
            name: String,
            age: Int
          }
          Person("Guybrush", 28)
        JADE
      end

      it { is_expected.to eql "Person = Data.define(:name, :age)\n::__Test__::Person[\"Guybrush\", 28]" }
    end

    describe 'tuple' do
      context 'two elements' do
        let(:text) do
          <<~JADE
            (1, 2)
          JADE
        end

        it { is_expected.to eql "::Jade::Tuple::Tuple2[1, 2]" }
      end

      context 'three elements' do
        let(:text) do
          <<~JADE
            (1, 2, 3)
          JADE
        end

        it { is_expected.to eql "::Jade::Tuple::Tuple3[1, 2, 3]" }
      end

      context 'four elements' do
        let(:text) do
          <<~JADE
            (1, 2, 3, 4)
          JADE
        end

        it { is_expected.to eql "::Jade::Tuple::Tuple4[1, 2, 3, 4]" }
      end
    end

    describe 'stdlib with codgen as' do
      context 'with grouping' do
        let(:text) do
          <<~JADE
            not(False)
          JADE
        end


        it { is_expected.to eql "(!false)" }
      end
    end

    describe 'calling a record field that is a function' do
      let(:text) do
        <<~JADE
          record_w_fn = { some_fn: (n) -> { n + 2 } }

          record_w_fn.some_fn(1)
        JADE
      end

      it { is_expected.to eql "record_w_fn = Jade::Runtime.record(:some_fn)[->(n) { (n + 2) }]\nrecord_w_fn.some_fn.call(1)" }
    end

    describe 'eq constraint' do
      let(:text) do
        <<~JADE
          1 == 2
          False == True
        JADE
      end

      it { is_expected.to eql "(1 == 2)\n(false == true)" }

      context 'using != (free constrained function)' do
        let(:text) do
          <<~JADE
            1 != 2
          JADE
        end

        it { is_expected.to eql "(1 != 2)" }
      end

      context 'without implementation' do
        context 'for type applications' do
          let(:text) do
            <<~JADE
              def test -> Bool
                Nothing == Just(1)
              end
            JADE
          end

          it { is_expected.to eql "def test\n  (::Jade::Maybe::Nothing[] == ::Jade::Maybe::Just[1])\nend" }

          context 'when calling !=' do
            let(:text) do
              <<~JADE
                def test -> Bool
                  Nothing != Just(1)
                end
              JADE
            end

            it { is_expected.to eql "def test\n  (::Jade::Maybe::Nothing[] != ::Jade::Maybe::Just[1])\nend" }
          end

          context 'with a type with different type params per variant' do
            let(:text) do
              <<~JADE
                def test -> Bool
                  Ok("OK") != Err(404)
                end
              JADE
            end

            it { is_expected.to eql "def test\n  (::Jade::Result::Ok[\"OK\"] != ::Jade::Result::Err[404])\nend" }
          end
        end

        context 'for anonymous records' do
          let(:text) do
            <<~JADE
              def test -> Bool
                {
                  salute: "Hola",
                  n: 1,
                } == {
                  salute: "Hei",
                  n: 2,
                }
              end
            JADE
          end

          it { is_expected.to eql "def test\n  (Jade::Runtime.record(:n, :salute)[1, \"Hola\"] == Jade::Runtime.record(:n, :salute)[2, \"Hei\"])\nend" }
        end
      end

      describe 'implementation' do
        context 'with an inline lambda' do
          let(:text) do
            <<~JADE
              type Pepe = Pepe(Int)
              implements Eq(Pepe) with
                (==): (pepe, other_pepe) -> { True }
              end
            JADE
          end

          it 'emits a `==` method on the type class' do
            is_expected.to include("class ::__Test__::Pepe\n  def ==(other_pepe)\n    true\n  end\nend")
          end

          it 'emits register_impl alongside the method' do
            is_expected.to include('Jade::Runtime.register_impl("Basics.Eq"')
          end
        end

        context 'with an inline lambda that dispatches to another interface' do
          let(:text) do
            <<~JADE
              struct Person = {
                id: Int,
                name: String
              }
              implements Eq(Person) with
                (==): (one, other) -> { one.id == other.id }
              end
            JADE
          end

          it 'emits a `==` method with operator-dispatched body' do
            is_expected.to include("class ::__Test__::Person\n  def ==(other)\n    (self.id == other.id)\n  end\nend")
          end

          it 'emits register_impl alongside the method' do
            is_expected.to include('Jade::Runtime.register_impl("Basics.Eq"')
          end
        end

        context 'with a function reference' do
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

          it 'emits a `==` method delegating to the standalone fn' do
            is_expected.to include("class ::__Test__::Pepe\n  def ==(other)\n    ::__Test__::Internal.eq_pepe(self, other)\n  end\nend")
          end

          it 'emits register_impl alongside the method' do
            is_expected.to include('Jade::Runtime.register_impl("Basics.Eq"')
          end
        end

        context 'with a complex first-param pattern' do
          let(:text) do
            <<~JADE
              type Pepe = Pepe(Int)
              implements Eq(Pepe) with
                (==): (Pepe(x), Pepe(y)) -> { x == y }
              end
            JADE
          end

          it 'falls back to register_impl without emitting an invalid def' do
            is_expected.not_to match(/def ==\(.*\)\n\s+__Test__::Pepe\(/)
            is_expected.to include('Jade::Runtime.register_impl("Basics.Eq"')
          end
        end
      end
    end

    describe 'comparable constraint' do
      context '(<)' do
        let(:text) { "1 < 2" }

        it { is_expected.to eql "(1 < 2)" }
      end

      context '(>)' do
        let(:text) { "1 > 2" }

        it { is_expected.to eql "(1 > 2)" }
      end

      context '(<=)' do
        let(:text) { "1 <= 2" }

        it { is_expected.to eql "(1 <= 2)" }
      end

      context '(>=)' do
        let(:text) { "1 >= 2" }

        it { is_expected.to eql "(1 >= 2)" }
      end
    end
  end
end
