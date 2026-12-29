require 'spec_helper'

module Jade
  describe Capabilities::Declarations do
    include_context 'with a project that declares effects'

    context 'when an implementation it cannot see has an effect' do
      let(:app) do
        <<~JADE
          module App exposing (go)

          import Pure exposing (keep)
          import Store exposing (Box(..))


          def go(k: String) -> Task(String, String)
            uses ()

            keep(Box(k))
          end
        JADE
      end

      let(:store) do
        <<~JADE
          module Store exposing (Box(..))

          import Pure exposing (Saves)


          uses Kv with
            put as write : String -> Task(String, String)
          end


          struct Box = { v: String }


          implements Saves(Box) with
            save: (b) -> { put(b.v) }
          end
        JADE
      end

      before do
        write('pure', <<~JADE)
          module Pure exposing (Saves, keep, save) uses ()

          interface Saves(a) with
            save : a -> Task(String, String)
          end


          def keep(x: a) -> Task(String, String)
            save(x)
          end
        JADE
      end

      it 'charges the caller that has the type, not the polymorphic function' do
        expect(messages('Pure')).to be_empty
        expect(messages('App')).to eq ['`go` reaches `Store.write`, but its `uses` does not list it']
      end
    end

    context 'when a stdlib function runs an implementation that has an effect' do
      let(:store) do
        <<~JADE
          module Store exposing (Box(..), Crate(..), largest)

          import Debug exposing (log)
          import Decode exposing (Decodable)
          import Encode exposing (Encodable)


          struct Box = { v: Int }


          struct Crate = { box: Box }


          implements Comparable(Box) with
            compare: (a, b) -> { compare(log("a", a.v), b.v) }
          end


          implements Eq(Box) with
            (==): (a, b) -> { log("a", a.v) == b.v }
          end


          implements Encodable(Box) with
            encoder: (b) -> { Encode.int(log("b", b.v)) }
          end


          implements Decodable(Box) with
            decoder: -> { Decode.map(Decode.int, (n) -> { Box(log("n", n)) }) }
          end


          def largest(xs: List(a)) -> Maybe(a)
            List.maximum(xs)
          end
        JADE
      end

      let(:app) do
        <<~JADE
          module App exposing (go)

          import Decode exposing (DecodeError, Value)
          import Dict
          import Encode
          import Store exposing (Box(..), Crate(..), largest)


          def go(k: Int) -> #{returns}
            uses ()

            #{body}
          end
        JADE
      end

      {
        'an operator written in terms of compare' => ['Bool', 'Box(k) < Box(1)'],
        'an operator written in terms of ==' => ['Bool', 'Box(k) != Box(1)'],
        'a list function' => ['List(Box)', 'List.sort([Box(k)])'],
        'a function passed as a value' => ['List(List(Box))', 'List.map([[Box(k)]], List.sort)'],
        'a derived implementation' => ['Bool', 'Crate(Box(k)) == Crate(Box(1))'],
        'equality on a Dict of them' => ['Bool', 'Dict.singleton(1, Box(k)) == Dict.singleton(1, Box(1))'],
        'a derived encoder' => ['Value', 'Encode.encode(Crate(Box(k)))'],
        'a decoder picked by the return type' => ['Result(Box, DecodeError)', 'Decode.from_json("1")'],
        'a generic function in another module' => ['Maybe(Box)', 'largest([Box(k)])'],
      }.each do |what, (type, expression)|
        context "through #{what}" do
          let(:returns) { type }
          let(:body) { expression }

          it 'is refused' do
            expect(messages).to eq ['`go` reaches `Debug.log`, but its `uses` does not list it']
          end
        end
      end

      context 'for another type than the one it is called with' do
        let(:returns) { 'Bool' }
        let(:body) { 'List.member?([k], 1) && k < 2 && k != 3' }

        it('is accepted') { expect(messages).to be_empty }
      end

      it 'does not charge the generic function' do
        write('store', store.sub("Maybe(a)\n", "Maybe(a)\n  uses ()\n\n"))

        expect(ModuleLoader.load(@root, 'store.jd', tolerant: true).get('Store').diagnostics).not_to be_any_errors
      end
    end

    context 'when a port converts with an implementation that has an effect' do
      let(:app) do
        <<~JADE
          module App exposing (go)

          import Debug exposing (log)
          import Decode exposing (Decodable)


          uses Kv with
            load as read : String -> Task(Box, String)
          end


          struct Box = { v: Int }


          implements Decodable(Box) with
            decoder: -> { Decode.map(Decode.int, (n) -> { Box(log("n", n)) }) }
          end


          def go(k: String) -> Task(Box, String)
            uses App.read

            load(k)
          end
        JADE
      end

      it 'charges the call' do
        expect(messages).to eq ['`go` reaches `Debug.log`, but its `uses` does not list it']
      end
    end

    context 'when a module implements an interface for two types of one name' do
      let(:app) do
        <<~JADE
          module App exposing (Saves) uses ()

          import One
          import Store
          import Two


          interface Saves(a) with
            save : a -> Task(String, String)
          end


          implements Saves(One.Box) with
            save: (b) -> { Store.fetch(b.v) }
          end


          implements Saves(Two.Box) with
            save: (b) -> { Task.succeed(b.v) }
          end
        JADE
      end

      before do
        write('one', "module One exposing (Box)\n\nstruct Box = { v: String }\n")
        write('two', "module Two exposing (Box)\n\nstruct Box = { v: String }\n")
      end

      it 'checks both' do
        expect(messages).to include '`Saves(One.Box).save` reaches `Store.read`, but its module says `uses ()`'
      end
    end
  end
end
