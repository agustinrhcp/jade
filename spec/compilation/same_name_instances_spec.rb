require 'spec_helper'

require 'jade'
require 'jade/module_loader'

module Jade
  describe 'one module implementing an interface for two same-named types' do
    include_context 'with test compiler'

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
        module Labels exposing (guest_label, staff_label)

        import Guests.People as Guests
        import Staff.People as Staff


        interface Labelled(a) with
          label : a -> Int
        end


        implements Labelled(Staff.User) with
          label: (user) -> { user.badge }
        end


        implements Labelled(Guests.User) with
          label: (user) -> { user.room }
        end


        def staff_label(badge: Int) -> Int
          label(Staff.User(badge))
        end


        def guest_label(room: Int) -> Int
          label(Guests.User(room))
        end
      JADE
    end

    it 'uses the one written for each type' do
      expect(Labels.staff_label(1)).to eq 1
      expect(Labels.guest_label(2)).to eq 2
    end

    context 'when the names differ only in where the underscores fall' do
      before do
        test_compiler.require(<<~JADE.strip)
          module Tags exposing (long_x_tag, short_tag, short_x_tag)

          interface Tagged(a) with
            tag : a -> Int,
            x__tag : a -> Int
          end


          struct User = { n: Int }


          struct User__x = { n: Int }


          implements Tagged(User) with
            tag: (user) -> { user.n + 1 },
            x__tag: (user) -> { user.n + 2 }
          end


          implements Tagged(User__x) with
            tag: (user) -> { user.n + 3 },
            x__tag: (user) -> { user.n + 4 }
          end


          def short_tag(n: Int) -> Int
            tag(User(n))
          end


          def short_x_tag(n: Int) -> Int
            x__tag(User(n))
          end


          def long_x_tag(n: Int) -> Int
            x__tag(User__x(n))
          end
        JADE
      end

      it 'keeps them apart' do
        expect(Tags.short_tag(0)).to eq 1
        expect(Tags.short_x_tag(0)).to eq 2
        expect(Tags.long_x_tag(0)).to eq 4
      end
    end

    context 'when two interfaces share a function name for one type' do
      before do
        test_compiler.require(<<~JADE.strip)
          module One exposing (Labelled, label)

          interface Labelled(a) with
            label : a -> Int
          end
        JADE

        test_compiler.require(<<~JADE.strip)
          module Two exposing (Tagged, label)

          interface Tagged(a) with
            label : a -> Int
          end
        JADE

        test_compiler.require(<<~JADE.strip)
          module Both exposing (one, two)

          import One exposing (Labelled)
          import Two exposing (Tagged)


          struct User = { n: Int }


          implements Labelled(User) with
            label: (user) -> { user.n + 1 }
          end


          implements Tagged(User) with
            label: (user) -> { user.n + 2 }
          end


          def one(n: Int) -> Int
            One.label(User(n))
          end


          def two(n: Int) -> Int
            Two.label(User(n))
          end
        JADE
      end

      it 'uses the one for the interface called' do
        expect(Both.one(0)).to eq 1
        expect(Both.two(0)).to eq 2
      end
    end
  end
end
