require 'spec_helper'

require 'jade'
require 'jade/module_loader'

module Jade
  describe 'structs whose names are alike' do
    include_context 'with test compiler'

    context 'when they come from two modules' do
      before do
        test_compiler.require(<<~JADE.strip)
          module Staff.People exposing (User(..))

          struct User = { badge: Int }
        JADE

        test_compiler.require(<<~JADE.strip)
          module Guests.People exposing (User(..))

          struct User = { room: Int }
        JADE

        test_compiler.require(<<~JADE.strip)
          module Doors exposing (badge, hire, room)

          import Guests.People as Guests
          import Staff.People as Staff


          def badge(user: Staff.User) -> Int
            user.badge
          end


          def room(user: Guests.User) -> Int
            user.room
          end


          def hire(badge_number: Int) -> Staff.User
            Staff.User(badge_number)
          end
        JADE
      end

      it 'reads each one as itself' do
        expect(Doors.badge('badge' => 1)).to eq 1
        expect(Doors.room('room' => 2)).to eq 2
      end

      it 'writes each one as itself' do
        expect(Doors.hire(3)).to eq('badge' => 3)
      end
    end

    it 'tells apart two that differ only in case' do
      test_compiler.require(<<~JADE.strip)
        module Ids exposing (UserID(..), UserId(..), issue, long, short)

        struct UserID = { long: Int }


        struct UserId = { short: Int }


        def long(user: UserID) -> Int
          user.long
        end


        def short(user: UserId) -> Int
          user.short
        end


        def issue(number: Int) -> UserID
          UserID(number)
        end
      JADE

      expect(Ids.long('long' => 1)).to eq 1
      expect(Ids.short('short' => 2)).to eq 2
      expect(Ids.issue(3)).to eq('long' => 3)
    end

    it 'tells apart a nested module and a struct with underscores' do
      test_compiler.require(<<~JADE.strip)
        module Shed.Tools exposing (Saw(..))

        struct Saw = { teeth: Int }
      JADE

      test_compiler.require(<<~JADE.strip)
        module Shed exposing (Tools__Saw(..))

        struct Tools__Saw = { price: Int }
      JADE

      test_compiler.require(<<~JADE.strip)
        module Yard exposing (price, teeth)

        import Shed
        import Shed.Tools as Tools


        def teeth(saw: Tools.Saw) -> Int
          saw.teeth
        end


        def price(saw: Shed.Tools__Saw) -> Int
          saw.price
        end
      JADE

      expect(Yard.teeth('teeth' => 1)).to eq 1
      expect(Yard.price('price' => 2)).to eq 2
    end

    it "leaves the module's own decode_user and encode_user alone" do
      test_compiler.require(<<~JADE.strip)
        module Desk exposing (User(..), decode_user, encode_user)

        struct User = { id: Int }


        def decode_user(text: String) -> String
          text
        end


        def encode_user(user: User) -> Int
          user.id
        end
      JADE

      expect(Desk.decode_user('x')).to eq 'x'
      expect(Desk.encode_user('id' => 5)).to eq 5
    end
  end
end
