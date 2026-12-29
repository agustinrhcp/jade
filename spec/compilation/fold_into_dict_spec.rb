require 'spec_helper'

require 'jade'
require 'jade/module_loader'

module Jade
  describe 'a fold that builds a Dict' do
    include_context 'with test compiler'

    before { test_compiler.require(source) }

    let(:source) do
      <<~JADE
        module Tally exposing (
          always_size,
          count,
          forget,
          from,
          group,
          later,
          nested,
          pairs,
          positive,
          twice,
        )

        import Dict exposing (Dict)


        struct Later = { run: Int -> Int }


        def count(words: List(String)) -> Dict(String, Int)
          List.fold(words, Dict.empty, (acc, word) -> {
            Dict.insert(acc, word, Maybe.with_default(Dict.get(acc, word), 0) + 1)
          })
        end


        def group(words: List(String)) -> Dict(Int, List(String))
          List.fold(words, Dict.empty, (acc, word) -> {
            size = String.length(word)

            case Dict.get(acc, size)
            in Just(existing) then Dict.insert(acc, size, existing ++ [word])
            in Nothing then Dict.insert(acc, size, [word])
            end
          })
        end


        def positive(ns: List(Int)) -> Dict(Int, Int)
          List.fold(ns, Dict.empty, (acc, n) -> {
            n > 0 ? Dict.insert(acc, n, n) : acc
          })
        end


        def from(start: Dict(String, Int), words: List(String)) -> Dict(String, Int)
          List.fold(words, start, (acc, word) -> { Dict.insert(acc, word, 0) })
        end


        def forget(start: Dict(String, Int), words: List(String)) -> Dict(String, Int)
          List.fold(words, start, (acc, word) -> { Dict.remove(acc, word) })
        end


        def twice(words: List(String)) -> Dict(String, Int)
          List.fold(words, Dict.empty, (acc, word) -> {
            Dict.insert(
              Dict.insert(acc, word, 1),
              word ++ "!",
              Maybe.with_default(Dict.get(acc, word), 0),
            )
          })
        end


        def nested(words: List(String)) -> Dict(String, Int)
          List.fold(words, Dict.empty, (acc, word) -> {
            acc
              |> Dict.remove(word)
              |> Dict.insert(word ++ "!", 1)
          })
        end


        def pairs(xs: List((String, Int))) -> Dict(String, Int)
          List.fold(xs, Dict.empty, (acc, (k, v)) -> { Dict.insert(acc, k, v) })
        end


        def always_size(words: List(String)) -> List(Int)
          List.fold(words, Dict.empty, (acc, word) -> {
            Dict.insert(acc, word, always(Dict.size(acc)))
          })
            |> Dict.values
            |> List.map((size) -> { size(0) })
        end


        def later(words: List(String)) -> Dict(String, Later)
          List.fold(words, Dict.empty, (acc, word) -> {
            Dict.insert(acc, word, Later((n) -> { n + Dict.size(acc) }))
          })
        end
      JADE
    end

    def entries(name, *args)
      Tally::Internal.public_send(name, *args).entries
    end

    def emitted(name)
      test_compiler.generated_source('Tally')[/    def #{name}\(.*?^    end$/m]
    end

    it 'gives the same Dict as inserting one at a time' do
      expect(entries(:count, %w[a b a])).to eql({ 'a' => 2, 'b' => 1 })
      expect(entries(:group, %w[aa b cc])).to eql({ 2 => %w[aa cc], 1 => %w[b] })
      expect(entries(:positive, [1, -2, 3])).to eql({ 1 => 1, 3 => 3 })
      expect(entries(:nested, %w[a a! b])).to eql({ 'a!!' => 1, 'b!' => 1 })
      expect(entries(:pairs, [Tuple::Tuple2['a', 1], Tuple::Tuple2['a', 2]])).to eql({ 'a' => 2 })
    end

    it 'changes one Dict in place' do
      %i[count group positive from forget nested pairs].each do |name|
        expect(emitted(name))
          .to include('each_with_object').and(satisfy { !it.match?(/merge|except/) })
      end
    end

    it 'leaves the Dict it starts from alone' do
      start = Dict::Dict[{ 'a' => 1 }.freeze]

      expect(entries(:from, start, %w[b])).to eql({ 'a' => 1, 'b' => 0 })
      expect(entries(:forget, start, %w[a])).to eql({})
      expect(start.entries).to eql({ 'a' => 1 })
    end

    it 'copies when a later insert reads the Dict from before an earlier one' do
      expect(entries(:twice, %w[a])).to eql({ 'a' => 1, 'a!' => 0 })
      expect(emitted(:twice)).not_to include 'each_with_object'
    end

    it 'copies when a function that runs later reads the Dict' do
      expect(entries(:later, %w[a b]).transform_values { it.run.call(10) })
        .to eql({ 'a' => 10, 'b' => 11 })
      expect(emitted(:later)).not_to include 'each_with_object'
    end

    it 'reads the Dict before the insert when the value is wrapped in always' do
      expect(Tally::Internal.always_size(%w[a b c])).to eql [0, 1, 2]
    end

    context 'when the lambda does more with the Dict than read it and write to it' do
      let(:source) do
        <<~JADE
          module Copies exposing (
            fresh,
            matched,
            other_case,
            other_else,
            other_then,
            renamed,
            stored_read,
          )

          import Dict exposing (Dict)


          struct Lookup = { run: String -> Bool }


          def renamed(words: List(String)) -> Dict(String, Int)
            List.fold(words, Dict.empty, (acc, word) -> {
              old = acc
              Dict.insert(Dict.insert(acc, word, 1), "n", Dict.size(old))
            })
          end


          def matched(words: List(String)) -> Dict(String, Int)
            List.fold(words, Dict.empty, (acc, word) -> {
              case Just(acc)
              in Just(old) then Dict.insert(Dict.insert(acc, word, 1), "n", Dict.size(old))
              in Nothing then acc
              end
            })
          end


          def stored_read(words: List(String)) -> Dict(String, Lookup)
            List.fold(words, Dict.empty, (acc, word) -> {
              seen = (k) -> { Dict.member?(acc, k) }
              Dict.insert(acc, word, Lookup(seen))
            })
          end


          def other_then(
            words: List(String),
            other: Dict(String, Int),
          ) -> Dict(String, Int)
            List.fold(words, Dict.empty, (acc, word) -> {
              word == "a" ? other : Dict.insert(acc, word, 1)
            })
          end


          def other_else(
            words: List(String),
            other: Dict(String, Int),
          ) -> Dict(String, Int)
            List.fold(words, Dict.empty, (acc, word) -> {
              word != "a" ? Dict.insert(acc, word, 1) : other
            })
          end


          def other_case(
            words: List(String),
            other: Dict(String, Int),
          ) -> Dict(String, Int)
            List.fold(words, Dict.empty, (acc, word) -> {
              case word
              in "a" then other
              else Dict.insert(acc, word, 1)
              end
            })
          end


          def fresh(words: List(String)) -> Dict(String, Int)
            List.fold(words, Dict.empty, (acc, word) -> {
              word == "a" ? Dict.insert(Dict.empty, word, 1) : Dict.insert(acc, word, 2)
            })
          end
        JADE
      end

      let(:words) { %w[b a c] }

      def built(name, *args)
        Copies::Internal.public_send(name, *args).entries
      end

      it 'keeps the old Dict under another name' do
        expect(built(:renamed, words)['n']).to eql 3
        expect(built(:matched, words)['n']).to eql 3
      end

      it 'keeps the old Dict for a function that reads it later' do
        expect(built(:stored_read, words)['a'].run.call('b')).to be true
        expect(built(:stored_read, words)['a'].run.call('c')).to be false
      end

      it 'takes a different Dict when a branch returns one' do
        other = Dict::Dict[{ 'z' => 9 }]

        %i[other_then other_else other_case].each do |name|
          expect(built(name, words, other)).to eql({ 'z' => 9, 'c' => 1 })
        end
        expect(built(:fresh, words)).to eql({ 'a' => 1, 'c' => 2 })
      end
    end
  end
end
