require 'spec_helper'

require 'jade'
require 'jade/module_loader'

module Jade
  # What a Ruby caller sees when a value does not cross. They may not know
  # Jade, so the message has to name the call, the argument and the type.
  describe 'a rejected value' do
    include_context 'with test compiler'

    before do
      test_compiler.require(<<~JADE.strip)
        module Shop exposing (Item(..), Order(..), price, ship, sum, total)

        struct Item = {
          sku: String,
          cents: Int
        }


        struct Order = {
          buyer: String,
          items: List(Item),
          note: Maybe(String)
        }


        def price(item: Item) -> Int
          item.cents
        end


        def total(items: List(Item)) -> Int
          List.sum(List.map(items, price))
        end


        def sum(numbers: List(Int)) -> Int
          List.sum(numbers)
        end


        def ship(order: Order) -> Int
          total(order.items)
        end
      JADE
    end

    def message
      yield
      raise 'expected a rejection'
    rescue Interop::Error => e
      e.message
    end

    it 'names the call and the argument' do
      expect(message { Shop.price('nope') })
        .to eq 'Shop.price(item): expected Item, got String ("nope")'
    end

    it 'says nil rather than null' do
      expect(message { Shop.price(nil) }).to eq 'Shop.price(item): expected Item, got nil'
    end

    it 'names the field that did not decode' do
      expect(message { Shop.price('sku' => 'a', 'cents' => 'lots') })
        .to eq 'Shop.price(item).cents: expected Int, got String ("lots")'
    end

    it 'says a field is missing rather than blaming its type' do
      expect(message { Shop.price('sku' => 'a') })
        .to eq 'Shop.price(item).cents: missing field `cents`'
    end

    it 'points at the element that did not decode' do
      expect(message { Shop.total([{ 'sku' => 'a', 'cents' => 1 }, 'nope']) })
        .to eq 'Shop.total(items)[1]: expected Item, got String ("nope")'
    end

    it 'points inside an element' do
      expect(message { Shop.total([{ 'sku' => 'a', 'cents' => 'lots' }]) })
        .to eq 'Shop.total(items)[0].cents: expected Int, got String ("lots")'
    end

    it 'walks into a nested struct' do
      expect(message { Shop.ship('buyer' => 'ann', 'items' => [{ 'sku' => 'a' }]) })
        .to eq 'Shop.ship(order).items[0].cents: missing field `cents`'
    end

    it 'leaves an absent optional field alone' do
      expect(message { Shop.ship('buyer' => 'ann', 'items' => 'nope') })
        .to eq 'Shop.ship(order).items: expected List(Item), got String ("nope")'
    end

    it 'keeps the symbol-keys message, which already says what to do' do
      expect(message { Shop.price(sku: 'a', cents: 1) })
        .to include 'expects a Hash with string keys', 'try "sku" rather than :sku'
    end

    it 'points at the element of a plain list that did not decode' do
      expect(message { Shop.sum([1, 2, 'three']) })
        .to eq 'Shop.sum(numbers)[2]: expected Int, got String ("three")'
    end

    it "names an object's class and prints nothing in it" do
      expect(message { Shop.total([::Set['000']]) })
        .to eq 'Shop.total(items)[0]: expected Item, got Set'
    end

    context 'when a struct holds a union' do
      before do
        test_compiler.require(<<~JADE.strip)
          module Clinic exposing (Status(..), Visit(..), count, count_by_name, count_lists)

          import Dict exposing (Dict)


          type Status
            = Open
            | Done


          struct Visit = {
            id: Int,
            name: String,
            status: Status
          }


          def count(visits: List(Visit)) -> Int
            List.length(visits)
          end


          def count_by_name(visits: Dict(String, Visit)) -> Int
            Dict.size(visits)
          end


          def count_lists(lists: Dict(String, List(Int))) -> Int
            Dict.size(lists)
          end
        JADE
      end

      let(:good) { { 'id' => 1, 'name' => 'ann', 'status' => 'open' } }

      it 'names the field without printing the rows' do
        expect(message { Clinic.count([good, good.merge('id' => 'x')]) })
          .to eq 'Clinic.count(visits)[1].id: expected Int, got String'
      end

      it 'says where each of two failures is' do
        expect(message { Clinic.count([good, good.merge('id' => 'x', 'name' => 2)]) })
          .to eq 'Clinic.count(visits)[1].id: expected Int, got String; ' \
            'Clinic.count(visits)[1].name: expected String, got Int'
      end

      it 'names a missing field' do
        expect(message { Clinic.count([good, good.except('id')]) })
          .to eq 'Clinic.count(visits)[1]: missing field `id`'
      end

      it 'says which variants it wanted' do
        expect(message { Clinic.count([good.merge('status' => 'late')]) })
          .to eq 'Clinic.count(visits)[0].status: expected one of open, done, got "late"'
      end

      it 'names the field in a Dict sent as pairs' do
        expect(message { Clinic.count_by_name([['ann', good.merge('id' => 'x')]]) })
          .to eq 'Clinic.count_by_name(visits)[0].id: expected Int, got String'
      end

      it 'does not print the key of a Dict whose value failed' do
        expect(message { Clinic.count_lists([['ann', ['x']]]) })
          .to eq 'Clinic.count_lists(lists)[0][0]: expected Int, got String'
      end
    end
  end
end
