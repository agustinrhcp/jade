require 'spec_helper'

require 'jade'
require 'jade/module_loader'

module Jade
  describe 'Recordss' do
    include_context 'with test compiler'

    describe 'record literal' do
      let(:pepe_source) do
        <<~JADE
          module Pepe exposing (person)

          def person -> { name: String, age: Int }
            {
              name: "Paul",
              age: 55,
            }
          end
        JADE
      end

      it 'generates a person with the right attributes' do
        expect { test_compiler.require(pepe_source) }.to_not raise_error

        expect(Pepe::Internal.person()).to have_attributes(name: 'Paul', age: 55)
      end

      context 'when signature does not match' do
        let(:pepe_source) do
          <<~JADE
            module Pepe exposing (person)

            def person -> { name: String, age: Float }
              {
                name: "Paul",
                age: 55,
              }
            end
          JADE
        end

        it 'fails with type mismatch' do
          expect { test_compiler.require(pepe_source) }
            .to raise_error(CompilationError, /it returns { name : String, age : Int } but its signature says it should be { name : String, age : Float }/)
        end
      end

      context 'accessing a field' do
        let(:pepe_source) do
          <<~JADE
            module Pepe exposing (paul, pauls_age)

            def paul -> { name: String, age: Int }
              {
                name: "Paul",
                age: 55,
              }
            end


            def pauls_age -> Int
              paul.age
            end
          JADE
        end

        it 'returns the age' do
          expect { test_compiler.require(pepe_source) }.to_not raise_error

          expect(Pepe.pauls_age()).to eql 55
        end

        context 'sugar acces to a' do
          let(:pepe_source) do
            <<~JADE
              module Pepe exposing (paul, pauls_age)

              def paul -> { name: String, age: Int }
                {
                  name: "Paul",
                  age: 55,
                }
              end


              def pauls_age -> Int
                paul |> .age
              end
            JADE
          end

          it 'returns the age' do
            expect { test_compiler.require(pepe_source) }.to_not raise_error

            expect(Pepe.pauls_age()).to eql 55
          end
        end

        context 'accessing a field that does not exist' do
          let(:pepe_source) do
            <<~JADE
              module Pepe exposing (paul, pauls_age)

              def paul -> { name: String, age: Int }
                {
                  name: "Paul",
                  age: 55,
                }
              end


              def pauls_age -> Int
                paul.ate
              end
            JADE
          end

          it 'fails with type mismatch' do
            expect { test_compiler.require(pepe_source) }
              .to raise_error(CompilationError, /it expects { a | ate : Int } but found { name : String, age : Int }>/)
          end
        end
      end

      describe 'updating a field' do
        let(:pepe_source) do
          <<~JADE
            module Pepe exposing (paul, pauls_birthday)

            def paul -> { name: String, age: Int }
              {
                name: "Paul",
                age: 55,
              }
            end


            def pauls_birthday -> { name: String, age: Int }
              paul_before_today = paul
              { paul_before_today | age: paul_before_today.age + 1 }
            end
          JADE
        end

        it 'updates the record' do
          expect { test_compiler.require(pepe_source) }.to_not raise_error

          expect(Pepe::Internal.pauls_birthday()).to have_attributes(name: 'Paul', age: 56)
        end
      end

      # The unification that closes an update had no error block, so a
      # result the surrounding code cannot accept reached `block.call` with
      # nothing there and took the compiler out.
      describe 'updating into a type that cannot hold the result' do
        it 'reports the mismatch rather than crashing' do
          source = <<~JADE
            module Rv exposing (Box(..), name)

            struct Box(a) = {
              tag: String,
              held: a
            }


            def name(b: Box(Int)) -> String
              { b | tag: "x" }
            end
          JADE

          expect { test_compiler.require(source) }
            .to raise_error(CompilationError, /This update produces Box\(Int\), but String was expected/)
        end

        it 'reports a field whose new value the record cannot hold' do
          source = <<~JADE
            module Ru exposing (Box(..), widen)

            struct Box(a) = {
              tag: String,
              held: a
            }


            def widen(b: Box(Int)) -> Box(String)
              { b | held: "now a string" }
            end
          JADE

          expect { test_compiler.require(source) }
            .to raise_error(CompilationError, /record access/)
        end
      end

      describe 'updating a field with sugar on top' do
        let(:pepe_source) do
          <<~JADE
            module Pepe exposing (paul, pauls_birthday)

            def paul -> { name: String, age: Int }
              {
                name: "Paul",
                age: 55,
              }
            end


            def pauls_birthday -> { name: String, age: Int }
              paul_before_today = paul
              paul_before_today |> .age=(paul_before_today.age + 1)
            end
          JADE
        end

        it 'updates the record' do
          expect { test_compiler.require(pepe_source) }.to_not raise_error

          expect(Pepe::Internal.pauls_birthday()).to have_attributes(name: 'Paul', age: 56)
        end
      end

      describe 'with type params' do
        let(:pepe_source) do
          <<~JADE
            module Pepe exposing (franks_id, pauls_id)

            def id(rec: { a | id: id }) -> id
              rec.id
            end


            def pauls_id -> Int
              {
                name: "Paul",
                id: 10,
              } |> id
            end


            def franks_id -> String
              {
                name: "Paul",
                id: "f10",
              } |> id
            end
          JADE
        end

        it 'updates the record' do
          expect { test_compiler.require(pepe_source) }.to_not raise_error

          expect(Pepe.pauls_id()).to eql(10)
          expect(Pepe.franks_id()).to eql("f10")
        end
      end

      describe 'pattern matching' do
        let(:pepe_source) do
          <<~JADE
            module Pepe exposing (frank_is_paul, paul_is_paul)

            def is_paul(person: { name: String, id: Int }) -> Bool
              case person
              in { name: "Paul" } then True
              else False
              end
            end


            def paul_is_paul -> Bool
              {
                name: "Paul",
                id: 10,
              } |> is_paul
            end


            def frank_is_paul -> Bool
              {
                name: "Frank",
                id: 20,
              } |> is_paul
            end
          JADE
        end

        it 'updates the record' do
          expect { test_compiler.require(pepe_source) }.to_not raise_error

          expect(Pepe.paul_is_paul()).to be true
          expect(Pepe.frank_is_paul()).to be false
        end

        context "with wrong field type" do
          let(:pepe_source) do
            <<~JADE
              module Pepe exposing (is_paul)

              def is_paul(person: { name: String, id: Int }) -> Bool
                case person
                in { name: 1 } then True
                else False
                end
              end
            JADE
          end

          it 'fails with type mismatch' do
            expect { test_compiler.require(pepe_source) }
              .to raise_error(CompilationError, /Pattern is trying to match { name : String, id : Int } with { t11 | name : Int }/)
          end
        end

        context "with wrong constructor type" do
          let(:pepe_source) do
            <<~JADE
              module Pepe exposing (is_paul)

              def is_paul(person: { name: String, id: Int }) -> Bool
                case person
                in { name: Just("Pepe") } then True
                else False
                end
              end
            JADE
          end

          it 'fails with type mismatch' do
            expect { test_compiler.require(pepe_source) }
              .to raise_error(CompilationError, /Pattern is trying to match { name : String, id : Int } with { a | name : Maybe(String) }/)
          end
        end
      end
    end

    describe 'struct' do
      let(:pepe_source) do
        <<~JADE
          module Pepe exposing (person)

          struct Person = {
            name: String,
            age: Int
          }


          def person -> Person
            Person("Paul", 55)
          end
        JADE
      end

      it 'generates a person with the right attributes' do
        expect { test_compiler.require(pepe_source) }.to_not raise_error

        expect(Pepe::Internal.person()).to have_attributes(name: 'Paul', age: 55)
      end

      context 'accessor' do
        let(:pepe_source) do
          <<~JADE
            module Pepe exposing (pauls_name)

            struct Person = {
              name: String,
              age: Int
            }


            def named(thing: { a | name: String }) -> String
              thing.name
            end


            def pauls_name -> String
              Person("Paul", 55) |> named()
            end
          JADE
        end

        it 'generates a person with the right attributes' do
          expect { test_compiler.require(pepe_source) }.to_not raise_error

          expect(Pepe.pauls_name()).to eql('Paul')
        end
      end

      context 'with type params' do
        let(:pepe_source) do
          <<~JADE
            module Pepe exposing (frank, identified, paul)

            struct Person(a) = {
              name: String,
              id: a
            }


            def paul -> Person(Int)
              Person("Paul", 1)
            end


            def frank -> Person(String)
              Person("Frank", "f10")
            end


            def identified(ided: { a | id: id }) -> id
              ided.id
            end
          JADE
        end

        it 'generates a person with the right attributes' do
          expect { test_compiler.require(pepe_source) }.to_not raise_error

          expect(Pepe::Internal.paul().id).to eql(1)
          expect(Pepe::Internal.frank().id).to eql('f10')
        end
      end

      describe 'pattern matching' do
        let(:pepe_source) do
          <<~JADE
            module Pepe exposing (frank_is_paul, paul_is_paul)

            struct Person = {
              name: String,
              id: Int
            }


            def is_paul(person: Person) -> Bool
              case person
              in { name: "Paul" } then True
              else False
              end
            end


            def paul_is_paul -> Bool
              Person("Paul", 10) |> is_paul
            end


            def frank_is_paul -> Bool
              Person("Frank", 20) |> is_paul
            end
          JADE
        end

        it 'updates the record' do
          expect { test_compiler.require(pepe_source) }.to_not raise_error

          expect(Pepe.paul_is_paul()).to be true
          expect(Pepe.frank_is_paul()).to be false
        end
      end

      describe 'pipe-sugar update on a struct returns the struct' do
        let(:pepe_source) do
          <<~JADE
            module Pepe exposing (birthday)

            struct Person = {
              name: String,
              age: Int
            }


            def birthday(p: Person) -> Person
              p |> .age=(p.age + 1)
            end
          JADE
        end

        it 'preserves the nominal struct type through the pipe' do
          expect { test_compiler.require(pepe_source) }.not_to raise_error

          paul = Pepe::Person['Paul', 55]
          expect(Pepe::Internal.birthday(paul)).to eql Pepe::Person['Paul', 56]
        end
      end

      describe 'referencing a nullary function from another function' do
        let(:pepe_source) do
          <<~JADE
            module Pepe exposing (name_of_paul)

            struct Person = {
              name: String,
              age: Int
            }


            def paul -> Person
              Person("Paul", 55)
            end


            def name_of_paul -> String
              paul.name
            end
          JADE
        end

        it 'reads `paul` as a value (bare reference)' do
          expect { test_compiler.require(pepe_source) }.not_to raise_error
          expect(Pepe.name_of_paul()).to eql 'Paul'
        end
      end

      describe 'passing the result of a nullary call to a polymorphic function' do
        let(:pepe_source) do
          <<~JADE
            module Pepe exposing (query)

            struct Table(c) = { val: c }


            def get_val(t: Table(c)) -> c
              t.val
            end


            def persons -> Table(Int)
              Table(42)
            end


            def query -> Int
              get_val(persons)
            end
          JADE
        end

        it 'instantiates the type parameter from the call result' do
          expect { test_compiler.require(pepe_source) }.not_to raise_error
          expect(Pepe.query()).to eql 42
        end
      end

      describe 'wrapping a record literal in a struct constructor is rejected' do
        let(:pepe_source) do
          <<~JADE
            module Pepe exposing (paul)

            struct Person = {
              name: String,
              age: Int
            }


            def paul -> Person
              Person({
                name: "Paul",
                age: 55,
              })
            end
          JADE
        end

        it 'fails to compile' do
          expect { test_compiler.require(pepe_source) }
            .to raise_error(CompilationError, /Function call mismatch/)
        end
      end

      describe 'wrapping a record update in a struct constructor is rejected' do
        let(:pepe_source) do
          <<~JADE
            module Pepe exposing (older_paul)

            struct Person = {
              name: String,
              age: Int
            }


            def paul -> Person
              Person("Paul", 55)
            end


            def older_paul -> Person
              Person({ paul | age: 56 })
            end
          JADE
        end

        it 'fails to compile' do
          expect { test_compiler.require(pepe_source) }
            .to raise_error(CompilationError, /Function call mismatch/)
        end
      end

      describe 'parameterized struct with a record-typed param accepts anon record' do
        let(:pepe_source) do
          <<~JADE
            module Pepe exposing (wrap)

            struct Wrapper(a) = { wrapped: a }


            def wrap -> Wrapper({ val: Int })
              Wrapper({ val: 42 })
            end
          JADE
        end

        it 'positional construction with the record as the type-param value' do
          expect { test_compiler.require(pepe_source) }.not_to raise_error
          expect(Pepe::Internal.wrap().wrapped.val).to eql(42)
        end
      end

      describe 'construction forms (catalogue)' do
        let(:working_source) do
          <<~JADE
            module Forms exposing (kwargs, nested, positional, update)

            struct Address = {
              street: String,
              city: String
            }


            struct Wrapper = { addr: Address }


            struct Person = {
              name: String,
              age: Int
            }


            def positional -> Person
              Person("Paul", 55)
            end


            def kwargs -> Person
              Person(name: "Paul", age: 55)
            end


            def update -> Person
              base = Person("Paul", 55)
              { base | age: 56 }
            end


            def nested -> Wrapper
              Wrapper(Address("Main", "Paris"))
            end
          JADE
        end

        it 'positional, kwargs, update, and nested all work' do
          test_compiler.require(working_source)

          expected_person = Forms::Person['Paul', 55]
          expect(Forms::Internal.positional).to eql expected_person
          expect(Forms::Internal.kwargs).to     eql expected_person

          expect(Forms::Internal.update).to eql Forms::Person['Paul', 56]
          expect(Forms::Internal.nested).to eql Forms::Wrapper[Forms::Address['Main', 'Paris']]
        end

        it 'compares equal across modules when the shape matches' do
          test_compiler.require(<<~JADE)
            module Maker exposing (make)

            def make -> { x: Int, y: String }
              { x: 1, y: "a" }
            end
          JADE

          test_compiler.require(<<~JADE)
            module Consumer exposing (same?)

            import Maker


            def same? -> Bool
              { x: 1, y: "a" } == Maker.make
            end
          JADE

          expect(Consumer::Internal.same?).to be true
        end

        it 'anonymous record cannot stand in for a nominal struct' do
          source = <<~JADE
            module Forms exposing (bad)

            struct Address = {
              street: String,
              city: String
            }


            struct Wrapper = { addr: Address }


            def bad -> Wrapper
              Wrapper({
                street: "Main",
                city: "Paris",
              })
            end
          JADE

          expect { test_compiler.require(source) }
            .to raise_error(CompilationError, /Address/)
        end
      end

      describe 'kwargs on a constructor written with its module' do
        before do
          test_compiler.write(<<~JADE)
            module Shape exposing (Point(..), Kind(..), width)

            struct Point = {
              x: Int,
              y: Int
            }


            type Kind
              = Box({ w: Int })


            def width(kind: Kind) -> Int
              case kind
              in Box({ w: }) then w
              end
            end
          JADE
        end

        def compile(result, body)
          test_compiler.require(<<~JADE)
            module M exposing (f)

            import Shape as S


            def f -> #{result}
              #{body}
            end
          JADE
        end

        it 'builds a struct, whatever the order of the fields' do
          compile('Int', 'S.Point(y: 2, x: 1).x')

          expect(M.f).to eql 1
        end

        it 'builds a variant' do
          compile('Int', 'S.width(S.Box(w: 3))')

          expect(M.f).to eql 3
        end

        it 'takes placeholders' do
          compile('Int', '(1 |> S.Point(y: 0, x: _)).x')

          expect(M.f).to eql 1
        end

        it 'checks the fields' do
          expect { compile('Int', 'S.Point(x: 1, y: 2, z: 3).x') }
            .to raise_error(CompilationError, /`Point` has no field `z`/)
        end

        it 'is refused on a tuple' do
          expect { compile('Int', 'Tuple.first(Tuple.Tuple2(a: 1, b: 2))') }
            .to raise_error(CompilationError, /`Tuple2` has no field `a`/)
        end

        it 'is refused on a function' do
          expect { compile('Int', 'S.width(kind: S.Box(w: 1))') }
            .to raise_error(CompilationError, /Keyword-argument syntax is only valid/)
        end
      end

      describe 'kwargs validation' do
        def compile(body)
          source = <<~JADE
            module M exposing (f)

            struct Person = {
              name: String,
              age: Int
            }


            def f -> Person
              #{body}
            end
          JADE

          test_compiler.require(source)
        end

        def messages(body)
          compile(body)
          []
        rescue CompilationError => e
          e.diagnostics.items.map(&:message)
        end

        it 'rejects unknown fields with a pointed error' do
          expect { compile('Person(name: "Paul", age: 55, nickname: "Pablo")') }
            .to raise_error(CompilationError, /`Person` has no field `nickname` \(has: `name`, `age`\)/)
        end

        it 'rejects missing fields' do
          expect { compile('Person(name: "Paul")') }
            .to raise_error(CompilationError, /`Person` is missing field `age:`/)
        end

        it 'rejects duplicate fields' do
          expect { compile('Person(name: "Paul", name: "Bob", age: 55)') }
            .to raise_error(CompilationError, /Field `name:` was given more than once/)
        end

        it 'says only that the name is unknown' do
          expect(messages('Point(x: 1)'))
            .to match [/I cannot find a `Point` constructor/]
        end

        it 'says only that the qualified name is unknown' do
          expect(messages('String.Point(x: 1)'))
            .to match [/I cannot find a `String\.Point` variable/]
        end

        it 'says which modules an ambiguous name comes from' do
          %w[Alpha Beta].each do |name|
            test_compiler.write(<<~JADE)
              module #{name} exposing (Point(..))

              struct Point = { x: Int }
            JADE
          end

          expect { test_compiler.require(<<~JADE) }
            module M exposing (f)

            import Alpha exposing (Point(..))
            import Beta exposing (Point(..))


            def f -> Int
              Point(x: 1).x
            end
          JADE
            .to raise_error(CompilationError, /`Point` is imported from both Alpha and Beta/)
        end

        it 'checks the fields of an unknown name, but not placeholders' do
          expect(messages('Point(x: nope, y: _)'))
            .to match [
              /I cannot find a `Point` constructor/,
              /Undefined variable nope/,
            ]
        end

        it 'rejects kwargs syntax on a regular function call' do
          source = <<~JADE
            module M exposing (f)

            def add(a: Int, b: Int) -> Int
              a + b
            end


            def f -> Int
              add(a: 1, b: 2)
            end
          JADE
          expect { test_compiler.require(source) }
            .to raise_error(CompilationError, /Keyword-argument syntax is only valid/)
        end
      end
    end

    describe 'two records of the same type, made in different places' do
      before { test_compiler.require(source) }

      let(:source) do
        <<~JADE
          module Orders exposing (parsed_is, passed_is)

          import Decode


          type alias Order = {
            total: Int,
            code: String
          }


          def parsed_is(json: String, code: String) -> Bool
            case parse(json)
            in Ok(order) then order == { total: 1, code: code }
            in Err(_) then False
            end
          end


          def parse(json: String) -> Result(Order, Decode.DecodeError)
            Decode.from_json(json)
          end


          def passed_is(order: Order, code: String) -> Bool
            order == { total: 1, code: code }
          end
        JADE
      end

      it 'compares one read from JSON with one written in Jade' do
        expect(Orders.parsed_is('{"total":1,"code":"a"}', 'a')).to be true
        expect(Orders.parsed_is('{"total":1,"code":"a"}', 'b')).to be false
      end

      it 'compares one passed from Ruby with one written in Jade' do
        expect(Orders.passed_is({ 'total' => 1, 'code' => 'a' }, 'a')).to be true
        expect(Orders.passed_is({ 'total' => 1, 'code' => 'a' }, 'b')).to be false
      end
    end

    describe 'records whose field names run together the same way' do
      before { test_compiler.require(source) }

      let(:source) do
        <<~JADE
          module Runs exposing (first, ready, second, waiting)

          def first -> Int
            { a_b: 1, c: 2 }.a_b
          end


          def second -> Int
            { a: 3, b_c: 4 }.b_c
          end


          def ready -> Bool
            { ready?: True, a: 1 }.ready?
          end


          def waiting -> Int
            { ready: 5, a: 1 }.ready
          end
        JADE
      end

      it 'keeps them apart' do
        expect(Runs.first).to eq 1
        expect(Runs.second).to eq 4
      end

      it 'takes a field ending in a question mark' do
        expect(Runs.ready).to be true
        expect(Runs.waiting).to eq 5
      end
    end

    describe 'a struct whose only field is a record' do
      before { test_compiler.require(source) }

      let(:source) do
        <<~JADE
          module Boxes exposing (boxed, by_name, filled, piped, square)

          type alias Size = {
            width: Int,
            height: Int
          }


          struct Box = { size: { width: Int, height: Int } }


          type Rect = Rect(width: Int, height: Int)


          def boxed(size: Size) -> Size
            Box(size).size
          end


          def by_name(width: Int) -> Size
            Box(size: { width: width, height: 2 }).size
          end


          def piped(width: Int) -> Size
            ({ width: width, height: 2 } |> Box).size
          end


          def filled(width: Int) -> Size
            Box({ height: 2, width: width }).size
          end


          def square(width: Int) -> Int
            case Rect({ height: width, width: width })
            in Rect(size) then size.width * size.height
            end
          end
        JADE
      end

      let(:size) { { 'width' => 1, 'height' => 2 } }

      it 'keeps the record in the field' do
        expect(Boxes.filled(1)).to eq size
        expect(Boxes.by_name(1)).to eq size
        expect(Boxes.piped(1)).to eq size
        expect(Boxes.boxed(size)).to eq size
      end

      it 'still spreads the record over a variant with named fields' do
        expect(Boxes.square(3)).to eq 9
      end
    end
  end
end
