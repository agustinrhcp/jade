require 'spec_helper'

require 'jade'
require 'jade/module_loader'

module Jade
  # Generated blocks name their own values, and an argument written inside
  # one of them must still mean what it meant in the author's code.
  describe 'names the author shares with generated Ruby' do
    include_context 'with test compiler'

    before do
      test_compiler.require(<<~JADE.strip)
        module Names exposing (bytes, count, grid, indexed, just, lookup)

        import Dict


        struct Cell = { size: Int }


        def lookup(h: String) -> Maybe(Int)
          Dict.from_list([("a", 7)]) |> Dict.get(h)
        end


        def indexed(names: List(String)) -> List(String)
          x = (index, name) -> { String.from_int(index) ++ name }
          List.indexed_map(names, x)
        end


        def just(it: Int) -> Maybe(Int)
          Just(it)
        end


        def bytes(it: Int) -> Maybe(String)
          "a"
            |> String.repeat(it)
            |> Bytes.from_string
            |> Bytes.to_string
        end


        def grid(sizes: List(Int)) -> List(List(Cell))
          [List.map(sizes, Cell(_))]
        end


        def count(rows: List(List(Cell))) -> List(Int)
          List.map(rows, (row) -> {
            row
              |> List.map((c) -> { c.size })
              |> List.sum
          })
        end
      JADE
    end

    it 'finds a Dict key held in `h`' do
      expect(Names.lookup('a')).to eq 7
    end

    it 'calls a function held in `x` from List.indexed_map' do
      expect(Names.indexed(%w[a b])).to eq %w[0a 1b]
    end

    it 'returns a Maybe from a function that takes `it`' do
      expect(Names.just(5)).to eq 5
    end

    it 'reads bytes as text in a function that takes `it`' do
      expect(Names.bytes(2)).to eq 'aa'
    end

    it 'writes a list of lists of structs' do
      expect(Names.grid([1, 2])).to eq [[{ 'size' => 1 }, { 'size' => 2 }]]
    end

    it 'reads a list of lists of structs' do
      expect(Names.count([[{ 'size' => 1 }, { 'size' => 2 }], []])).to eq [3, 0]
    end

    it 'says where a bad one is in a list of lists' do
      expect { Names.count([[], [{ 'size' => 1 }, { 'size' => 'x' }]]) }
        .to raise_error(
          Interop::DecodeError,
          'Names.count(rows)[1][1].size: expected Int, got String ("x")',
        )
    end
  end
end
