require 'spec_helper'

module Jade
  describe Capabilities::Dispatch do
    include_context 'with an analyzed module'

    describe 'an implementation written as a lambda' do
      let(:text) do
        <<~JADE
          module M exposing (store, label)

          uses KeyValue with
            put : String -> Task(Bool, String)
          end


          struct Box = { v: String }


          interface Saves(a) with
            save : a -> Task(Bool, String),
            describe : a -> String
          end


          implements Saves(Box) with
            save: (b) -> { put(b.v) },
            describe: (b) -> { b.v }
          end


          def store(b: Box) -> Task(Bool, String)
            save(b)
          end


          def label(b: Box) -> String
            describe(b)
          end
        JADE
      end

      it 'charges the caller of the interface function' do
        expect(names_of('store')).to eq ['KeyValue.put']
      end

      it 'does not charge it for a sibling function of the implementation' do
        expect(reach.fetch(['M', 'label'])).to be_pure
      end
    end

    describe 'an implementation that a stdlib function runs' do
      let(:text) do
        <<~JADE
          module M exposing (sorted, less, numbers, wrapped, wrapping)

          uses KeyValue with
            put : String -> Task(String, String)
          end


          struct Box = { v: String }


          implements Comparable(Box) with
            compare: (a, b) -> { compare(Result.with_default(Task.run(put(a.v)), a.v), b.v) }
          end


          def sorted(xs: List(Box)) -> List(Box)
            List.sort(xs)
          end


          def less(a: Box, b: Box) -> Bool
            a < b
          end


          def numbers(xs: List(Int)) -> List(Int)
            List.sort(xs)
          end


          def wrapped(xs: List(Box)) -> Maybe(Box)
            wrapping(xs)
          end


          def wrapping(xs: List(a)) -> Maybe(a)
            List.maximum(xs)
          end
        JADE
      end

      it 'charges the caller' do
        expect(names_of('sorted')).to eq ['KeyValue.put']
        expect(names_of('less')).to eq ['KeyValue.put']
      end

      it 'does not charge a caller that uses the interface for another type' do
        expect(reach.fetch(%w[M numbers])).to be_pure
      end

      it 'charges whoever picks the type of a generic function, and not the function' do
        expect(names_of('wrapped')).to eq ['KeyValue.put']
        expect(reach.fetch(%w[M wrapping])).to be_pure
      end
    end

    describe 'an implementation chosen for part of a type' do
      let(:text) do
        <<~JADE
          module M exposing (listed, listing, walked)

          uses KeyValue with
            put : String -> Task(String, String)
          end


          struct Box = { v: String }


          struct Pair(a) = { one: a, other: a }


          interface Walk(t) with
            walk : t, a -> Bool with Comparable(a)
          end


          implements Eq(Box) with
            (==): (a, b) -> { Result.with_default(Task.run(put(a.v)), a.v) == b.v }
          end


          implements Walk(Pair(b)) with
            walk: (pair, x) -> { pair.one == pair.other && x < x }
          end


          def listed(a: Box, b: Box) -> Bool
            listing(a, b)
          end


          def listing(a: a, b: a) -> Bool
            [a] == [b]
          end


          def walked(b: Box) -> Bool
            walk(Pair(b, b), 1)
          end
        JADE
      end

      it 'charges the caller of a function that compares a list of its type variable' do
        expect(names_of('listed')).to eq ['KeyValue.put']
      end

      it 'charges the caller of a method for the type inside the one it is implemented for' do
        expect(names_of('walked')).to eq ['KeyValue.put']
      end
    end

    describe 'an implementation that names an imported function' do
      let(:text) do
        <<~JADE
          module M exposing (go, still)

          import Clock exposing (Duration, in_millis)
          import Debug exposing (log)


          interface Sized(a) with
            size : a -> Int,
            note : String, a -> a
          end


          implements Sized(Duration) with
            size: in_millis,
            note: log
          end


          def go(d: Duration) -> Duration
            note("d", d)
          end


          def still(d: Duration) -> Int
            size(d)
          end
        JADE
      end

      it 'charges the caller for what the import reaches' do
        expect(names_of('go')).to eq ['Debug.log']
      end

      it 'leaves a pure import pure' do
        expect(reach.fetch(['M', 'still'])).to be_pure
      end
    end
  end
end
