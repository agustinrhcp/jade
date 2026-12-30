require 'spec_helper'

require 'jade'
require 'jade/module_loader'

module Jade
  describe 'a Maybe of a struct, passed from Ruby' do
    include_context 'with test compiler'

    before do
      test_compiler.require(<<~JADE.strip)
        module Clinic exposing (Slot(..), Visit(..), hour, hour_twice, hours, slot_hour)

        struct Slot = { hour: Int }


        struct Visit = {
          doctor: String,
          slot: Maybe(Slot)
        }


        def hour(slot: Maybe(Slot)) -> Int
          slot
            |> Maybe.map((s) -> { s.hour })
            |> Maybe.with_default(0)
        end


        def slot_hour(visit: Visit) -> Int
          hour(visit.slot)
        end


        def hour_twice(slot: Maybe(Maybe(Slot))) -> Int
          slot
            |> Maybe.with_default(Nothing)
            |> hour
        end


        def hours(visits: Maybe(List(Visit))) -> List(Int)
          visits
            |> Maybe.with_default([])
            |> List.map(slot_hour)
        end
      JADE
    end

    it 'takes one' do
      expect(Clinic.hour('hour' => 9)).to eq 9
    end

    it 'takes nil' do
      expect(Clinic.hour(nil)).to eq 0
    end

    it 'takes one in a field' do
      expect(Clinic.slot_hour('doctor' => 'ann', 'slot' => { 'hour' => 9 })).to eq 9
    end

    it 'takes one inside another Maybe' do
      expect(Clinic.hour_twice('hour' => 9)).to eq 9
    end

    it 'takes one in a field, in a list' do
      visits = [
        { 'doctor' => 'ann', 'slot' => { 'hour' => 9 } },
        { 'doctor' => 'bob', 'slot' => nil },
      ]

      expect(Clinic.hours(visits)).to eq [9, 0]
    end

    it 'says where a bad one is' do
      expect { Clinic.slot_hour('doctor' => 'ann', 'slot' => { 'hour' => 'x' }) }
        .to raise_error(
          Interop::DecodeError,
          'Clinic.slot_hour(visit).slot.hour: expected Int, got String ("x")',
        )
    end
  end
end
