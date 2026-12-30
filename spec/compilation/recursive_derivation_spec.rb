require 'spec_helper'
require 'timeout'

require 'jade'
require 'jade/module_loader'

module Jade
  # A derived instance is built by asking for its components' instances, so a
  # type that contains itself asks for the one being built. Every case here
  # used to exhaust the Ruby stack at compile time.
  describe 'Deriving for a type that contains itself' do
    include_context 'with test compiler'

    describe 'equality on a recursive union' do
      before { test_compiler.require(source) }

      let(:source) do
        <<~JADE
          module TreeEq exposing (deep_diff, deep_same, different_nodes, same_leaves, same_nodes)

          type Tree
            = Leaf
            | Node(Tree, Tree)


          def same_leaves -> Bool
            Leaf == Leaf
          end


          def same_nodes -> Bool
            Node(Leaf, Leaf) == Node(Leaf, Leaf)
          end


          def different_nodes -> Bool
            Node(Leaf, Leaf) == Leaf
          end


          def deep_same -> Bool
            Node(Node(Leaf, Leaf), Leaf) == Node(Node(Leaf, Leaf), Leaf)
          end


          def deep_diff -> Bool
            Node(Node(Leaf, Leaf), Leaf) == Node(Leaf, Node(Leaf, Leaf))
          end
        JADE
      end

      it 'compares the shallow cases' do
        expect(TreeEq.same_leaves).to be true
        expect(TreeEq.same_nodes).to be true
        expect(TreeEq.different_nodes).to be false
      end

      it 'compares all the way down' do
        expect(TreeEq.deep_same).to be true
        expect(TreeEq.deep_diff).to be false
      end
    end

    # Equality falls back to Ruby's `==`, and that is only right because a
    # hand-written `implements Eq` emits a real `==` on the Ruby class — so
    # `Data#==` on the outer value dispatches to it rather than comparing
    # members structurally behind its back.
    describe 'a component of a recursive union with its own equality' do
      before { test_compiler.require(source) }

      let(:source) do
        <<~JADE
          module CustomEq exposing (Tag, deep, ignores_note, shallow, tag_eq)

          struct Tag = {
            id: Int,
            note: String
          }


          implements Eq(Tag) with
            (==): tag_eq
          end


          def tag_eq(a: Tag, b: Tag) -> Bool
            a.id == b.id
          end


          type Tree
            = Leaf(Tag)
            | Node(Tree, Tree)


          def ignores_note -> Bool
            Tag(1, "x") == Tag(1, "y")
          end


          def shallow -> Bool
            Leaf(Tag(1, "x")) == Leaf(Tag(1, "y"))
          end


          def deep -> Bool
            Node(Leaf(Tag(1, "x")), Leaf(Tag(2, "p"))) == Node(Leaf(Tag(1, "y")), Leaf(Tag(2, "q")))
          end
        JADE
      end

      it 'uses that equality, not a structural comparison of the fields' do
        expect(CustomEq.ignores_note).to be true
        expect(CustomEq.shallow).to be true
        expect(CustomEq.deep).to be true
      end
    end

    describe 'a struct that reaches itself through a Maybe' do
      let(:source) do
        <<~JADE
          module RecStruct exposing (depth_of_two, empty)

          struct Pepe = { pepe: Maybe(Pepe) }


          def empty -> Pepe
            Pepe(Nothing)
          end


          def depth_of_two -> Int
            depth(Pepe(Just(Pepe(Nothing))))
          end


          def depth(p: Pepe) -> Int
            case p.pepe
            in Just(inner) then 1 + depth(inner)
            in Nothing then 0
            end
          end
        JADE
      end

      before { test_compiler.require(source) }

      it 'is a perfectly good type inside Jade' do
        expect(RecStruct.depth_of_two).to eql 1
      end

      it 'says so rather than crossing, since no encoder can be derived' do
        expect { RecStruct.empty }
          .to raise_error(Interop::NotExposed, /has no Encodable instance/)
      end
    end

    describe 'asking for a derived decoder by hand' do
      let(:source) do
        <<~JADE
          module RecDecode exposing (parse)

          import Decode


          struct Pepe = { pepe: Maybe(Pepe) }


          def parse(s: String) -> Int
            case Decode.from_json(s)
            in Ok(p) then depth(p)
            in Err(_) then -1
            end
          end


          def depth(p: Pepe) -> Int
            case p.pepe
            in Just(inner) then 1 + depth(inner)
            in Nothing then 0
            end
          end
        JADE
      end

      it 'names the type and points at the way out' do
        expect { test_compiler.require(source) }
          .to raise_error(
            CompilationError,
            /Decode.Decodable cannot be derived for Pepe because it contains itself/,
          )
      end
    end

    describe 'a port that returns one' do
      let(:source) do
        <<~JADE
          module Family exposing (oldest)

          import Decode exposing (Decodable, Decoder)


          struct Person = {
            name: String,
            parent: Maybe(Person)
          }


          #{instance}uses FamilyPort with
            find : Int -> Task(Person, String)
          end


          def oldest(id: Int) -> Task(String, String)
            find(id) |> Task.map(root)
          end


          def root(person: Person) -> String
            case person.parent
            in Just(parent) then root(parent)
            in Nothing then person.name
            end
          end
        JADE
      end

      context 'with no decoder of its own' do
        let(:instance) { '' }

        it 'says there is none' do
          expect { test_compiler.require(source) }
            .to raise_error(CompilationError, /`find` cannot decode its ok arm \(`Person`\)/)
        end
      end

      context 'with a decoder written by hand' do
        let(:instance) do
          <<~JADE
            implements Decodable(Person) with
              decoder: person_decoder
            end


            def person_decoder -> Decoder(Person)
              Decode.field("name", Decode.string)
                |> Decode.and_then((name) -> { person_named(name) })
            end


            def person_named(name: String) -> Decoder(Person)
              Decode.field("parent", Decode.nullable(person_decoder))
                |> Decode.map((parent) -> { Person(name, parent) })
            end


          JADE
        end

        before do
          stub_const('FamilyPort', Module.new do
            extend Jade::Port

            task(:find) do |t, _|
              t.ok({ 'name' => 'Ana', 'parent' => { 'name' => 'Eva', 'parent' => nil } })
            end
          end)

          test_compiler.require(source)
        end

        it 'reads it all the way down' do
          expect(Family.oldest!(1)).to eq 'Eva'
        end
      end
    end

    describe 'a port that takes one' do
      let(:source) do
        <<~JADE
          module Census exposing (register)

          import Decode exposing (Value)
          import Encode exposing (Encodable)


          struct Person = {
            name: String,
            parent: Maybe(Person)
          }


          implements Encodable(Person) with
            encoder: person_encoder
          end


          def person_encoder(person: Person) -> Value
            Encode.object([
              ("name", Encode.string(person.name)),
              ("parent", Encode.nullable(person_encoder, person.parent)),
            ])
          end


          uses CensusPort with
            register_person : Person -> Task(String, String)
          end


          def register -> Task(String, String)
            register_person(Person("Ana", Just(Person("Eva", Nothing))))
          end
        JADE
      end

      before do
        stub_const('CensusPort', Module.new do
          extend Jade::Port

          task(:register_person) { |t, person| t.ok(person.inspect) }
        end)

        test_compiler.require(source)
      end

      it 'writes it all the way down with its own encoder' do
        expect(Census.register!)
          .to eq({ 'name' => 'Ana', 'parent' => { 'name' => 'Eva', 'parent' => nil } }.inspect)
      end
    end

    describe 'a port that returns one holding a function' do
      let(:source) do
        <<~JADE
          module Steps exposing (first)

          import Decode exposing (Decodable)


          struct Step = {
            next: Maybe(Step),
            run: Int -> Int
          }


          implements Decodable(Step) with
            decoder: -> { Decode.fail("no") }
          end


          uses StepPort with
            find : Int -> Task(Step, String)
          end


          def first(id: Int) -> Task(Int, String)
            find(id) |> Task.map((step) -> { step.run(1) })
          end
        JADE
      end

      it 'refuses the function' do
        expect { test_compiler.require(source) }
          .to raise_error(CompilationError, /inline function type\) cannot be lowered/)
      end
    end

    describe 'a type that does not contain itself' do
      before { test_compiler.require(source) }

      let(:source) do
        <<~JADE
          module StillFine exposing (pairs, tagged)

          import Encode


          struct Pair = {
            a: Int,
            b: Int
          }


          type Colour
            = Red
            | Tagged(Int)


          def pairs -> Bool
            Pair(1, 2) == Pair(1, 2)
          end


          def tagged -> Bool
            Tagged(1) == Red
          end
        JADE
      end

      # Two fields of one type ask for the same instance twice, side by side
      # rather than nested. Cutting on the wrong signal would break this.
      it 'derives as it always did' do
        expect(StillFine.pairs).to be true
        expect(StillFine.tagged).to be false
      end
    end
  end
end
