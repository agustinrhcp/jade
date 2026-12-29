require 'spec_helper'

require 'jade'
require 'jade/module_loader'

module Jade
  describe 'case' do
    include_context 'with test compiler'

    before { test_compiler.require(source) }

    let(:source) do
      <<~JADE
        module Shapes exposing (Shape(..), Tag(..), area, doubled, last, name)

        type Shape
          = Circle(Int)
          | Rectangle(Int, Int)
          | Empty


        type Tag
          = Named(name: String, size: Int)
          | Plain


        def area(shape: Shape) -> Int
          case shape
          in Circle(r) then r * r
          in Rectangle(w, h) then w * h
          in Empty then 0
          end
        end


        def name(tag: Tag) -> String
          case tag
          in Named(whole) then whole.name
          in Plain then "plain"
          end
        end


        def doubled(shapes: List(Shape)) -> List(Int)
          List.map(shapes, (shape) -> {
            case shape
            in Circle(r) then r * 2
            else 0
            end
          })
        end


        def last(shape: Shape) -> Int
          case shape
          in Circle(r) then last(Rectangle(r, 0))
          in Rectangle(w, _) then w
          in Empty then 0
          end
        end
      JADE
    end

    it 'takes the branch of the variant and binds its fields' do
      expect(Shapes::Internal.area(Shapes::Circle[3])).to eql 9
      expect(Shapes::Internal.area(Shapes::Rectangle[2, 5])).to eql 10
      expect(Shapes::Internal.area(Shapes::Empty[])).to eql 0
    end

    it 'binds the whole of a keyed variant' do
      expect(Shapes::Internal.name(Shapes::Named['box', 1])).to eql 'box'
    end

    it 'takes the branch inside a lambda' do
      expect(Shapes::Internal.doubled([Shapes::Circle[4], Shapes::Empty[]])).to eql [8, 0]
    end

    it 'takes the branch in a tail call' do
      expect(Shapes::Internal.last(Shapes::Circle[4])).to eql 4
    end

    it 'raises on a value that is none of the variants' do
      expect { Shapes::Internal.area(:square) }.to raise_error(NoMatchingPatternError, ':square')
      expect { Shapes::Internal.last(:square) }.to raise_error(NoMatchingPatternError, ':square')
    end

    context 'on a field of the value an operator is called on' do
      let(:source) do
        <<~JADE
          module Boxes exposing (Box, Num)

          struct Num = { n: Int }


          struct Box = {
            value: Maybe(Int),
            size: Int
          }


          implements Eq(Num) with
            (==): (a, b) -> {
              case a.n
              in 0 then False
              in n then n == 5
              end
            }
          end


          implements Eq(Box) with
            (==): (a, b) -> {
              case a.value
              in Just(size) then size == a.size
              in Nothing then False
              end
            }
          end
        JADE
      end

      it 'keeps a binding apart from a field with the same name' do
        expect(Boxes::Num[5] == Boxes::Num[5]).to be true
        expect(Boxes::Box[Jade::Maybe::Just[7], 1] == Boxes::Box[Jade::Maybe::Just[7], 1]).to be false
        expect(Boxes::Box[Jade::Maybe::Just[1], 1] == Boxes::Box[Jade::Maybe::Just[1], 1]).to be true
      end
    end

    context 'with a single branch that catches everything' do
      let(:source) do
        <<~JADE
          module Only exposing (same, two)

          def two(n: Int) -> Int
            case n
            else 2
            end
          end


          def same(n: Int) -> Int
            case n
            in m then m
            end
          end
        JADE
      end

      it 'takes it' do
        expect(Only::Internal.two(1)).to eql 2
        expect(Only::Internal.same(1)).to eql 1
      end
    end

    context 'in a module with a function called raise' do
      let(:source) do
        <<~JADE
          module Poker exposing (raise, stake)

          def raise(bet: Int, by: Int) -> Int
            bet + by
          end


          def stake(bet: Maybe(Int)) -> Int
            case bet
            in Just(n) then raise(n, 1)
            in Nothing then 0
            end
          end
        JADE
      end

      it 'still raises on a value that is none of the variants' do
        expect(Poker::Internal.stake(Jade::Maybe::Just[2])).to eql 3
        expect { Poker::Internal.stake(:bad) }.to raise_error(NoMatchingPatternError, ':bad')
      end
    end
  end
end
