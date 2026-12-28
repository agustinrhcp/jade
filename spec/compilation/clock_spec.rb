require 'spec_helper'

require 'jade'
require 'jade/module_loader'

module Jade
  describe 'Clock' do
    include_context 'with test compiler'

    let(:source) do
      <<~JADE
        module Use exposing (
          advance,
          at_ms,
          before,
          day_to,
          epoch,
          equal,
          hr_to,
          iso,
          min_to,
          ms_to,
          now,
          parse_iso,
          parts,
          sec_to,
          since_epoch_ms,
          span,
          time_of_day,
          to_date,
          to_day,
          to_hr,
          to_min,
          to_ms,
          to_sec,
        )

        import Clock exposing (Duration, Instant)
        import Calendar exposing (Date, Month(..))


        def now -> Task(Instant, Never)
          Clock.now
        end


        def epoch -> Instant
          Clock.epoch
        end


        def at_ms(n: Int) -> Instant
          Clock.add(Clock.epoch, Clock.millis(n))
        end


        def since_epoch_ms(i: Instant) -> Int
          Clock.diff(Clock.epoch, i) |> Clock.in_millis
        end


        def ms_to(n: Int) -> Duration
          Clock.millis(n)
        end


        def to_ms(d: Duration) -> Int
          Clock.in_millis(d)
        end


        def sec_to(n: Int) -> Duration
          Clock.seconds(n)
        end


        def to_sec(d: Duration) -> Int
          Clock.in_seconds(d)
        end


        def min_to(n: Int) -> Duration
          Clock.minutes(n)
        end


        def to_min(d: Duration) -> Int
          Clock.in_minutes(d)
        end


        def hr_to(n: Int) -> Duration
          Clock.hours(n)
        end


        def to_hr(d: Duration) -> Int
          Clock.in_hours(d)
        end


        def day_to(n: Int) -> Duration
          Clock.days(n)
        end


        def to_day(d: Duration) -> Int
          Clock.in_days(d)
        end


        def parts(d: Duration) -> {
          days: Int,
          hours: Int,
          minutes: Int,
          seconds: Int,
          millis: Int,
        }
          Clock.parts(d)
        end


        def time_of_day(i: Instant) -> {
          hour: Int,
          minute: Int,
          second: Int,
          millisecond: Int,
        }
          Clock.at_time(i)
        end


        def advance(i: Instant, d: Duration) -> Instant
          Clock.add(i, d)
        end


        def span(a: Instant, b: Instant) -> Duration
          Clock.diff(a, b)
        end


        def iso(i: Instant) -> String
          Clock.to_iso(i)
        end


        def parse_iso(s: String) -> Result(Instant, String)
          Clock.from_iso(s)
        end


        def to_date(i: Instant) -> Date
          Clock.on_date(i)
        end


        def before(a: Instant, b: Instant) -> Bool
          a < b
        end


        def equal(a: Instant, b: Instant) -> Bool
          a == b
        end
      JADE
    end

    def duration(n) = Clock::Duration[n]

    before { test_compiler.require(source) }

    it 'now() returns a Task that resolves to an Instant after the epoch' do
      result = Use::Internal.now.run
      expect(result).to be_ok
      expect(Use::Internal.since_epoch_ms(result._1)).to be > 0
    end

    it 'epoch is 1970-01-01T00:00:00Z' do
      expect(Use::Internal.iso(Use::Internal.epoch)).to eql '1970-01-01T00:00:00Z'
    end

    it 'add(epoch, from_millis(n)) reaches a specific Instant' do
      i = Use::Internal.at_ms(1_700_000_000_000)
      expect(Use::Internal.since_epoch_ms(i)).to eql 1_700_000_000_000
    end

    describe 'Duration unit constructors and accessors' do
      it 'from_millis / to_millis round-trip' do
        expect(Use::Internal.to_ms(Use::Internal.ms_to(500))).to eql 500
      end

      it 'from_seconds / to_seconds' do
        expect(Use::Internal.to_ms(Use::Internal.sec_to(60))).to eql 60_000
        expect(Use::Internal.to_sec(Use::Internal.ms_to(2_500))).to eql 2
      end

      it 'from_minutes / to_minutes' do
        expect(Use::Internal.to_ms(Use::Internal.min_to(2))).to eql 120_000
        expect(Use::Internal.to_min(Use::Internal.ms_to(120_500))).to eql 2
      end

      it 'from_hours / to_hours' do
        expect(Use::Internal.to_ms(Use::Internal.hr_to(1))).to eql 3_600_000
        expect(Use::Internal.to_hr(Use::Internal.ms_to(7_260_000))).to eql 2
      end

      it 'from_days / to_days' do
        expect(Use::Internal.to_ms(Use::Internal.day_to(1))).to eql 86_400_000
        expect(Use::Internal.to_day(Use::Internal.ms_to(2 * 86_400_000 + 100))).to eql 2
      end
    end

    describe 'to_parts on a Duration' do
      it 'breaks a complex duration into named components' do
        d = duration(1 * 86_400_000 + 2 * 3_600_000 + 3 * 60_000 + 4 * 1_000 + 5)
        parts = Use::Internal.parts(d)
        expect(parts.days).to    eql 1
        expect(parts.hours).to   eql 2
        expect(parts.minutes).to eql 3
        expect(parts.seconds).to eql 4
        expect(parts.millis).to  eql 5
      end

      it 'zeros out parts smaller than the duration' do
        parts = Use::Internal.parts(duration(500))
        expect(parts.days).to    eql 0
        expect(parts.hours).to   eql 0
        expect(parts.minutes).to eql 0
        expect(parts.seconds).to eql 0
        expect(parts.millis).to  eql 500
      end
    end

    describe 'to_time_of_day on an Instant' do
      it 'extracts wall-clock parts from epoch millis' do
        tod = Use::Internal.time_of_day(Use::Internal.at_ms(1_700_000_000_123))
        expect(tod.hour).to        eql 22
        expect(tod.minute).to      eql 13
        expect(tod.second).to      eql 20
        expect(tod.millisecond).to eql 123
      end

      it 'returns midnight for the epoch' do
        tod = Use::Internal.time_of_day(Use::Internal.epoch)
        expect(tod.hour).to        eql 0
        expect(tod.minute).to      eql 0
        expect(tod.second).to      eql 0
        expect(tod.millisecond).to eql 0
      end
    end

    describe 'add / diff' do
      it 'add(instant, duration) returns a shifted instant' do
        i = Use::Internal.at_ms(1_000_000)
        d = duration(500)
        expect(Use::Internal.since_epoch_ms(Use::Internal.advance(i, d))).to eql 1_000_500
      end

      it 'diff(a, b) returns a Duration in millis' do
        a = Use::Internal.at_ms(1_000_000)
        b = Use::Internal.at_ms(1_000_500)
        expect(Use::Internal.to_ms(Use::Internal.span(a, b))).to eql 500
      end
    end

    describe 'ISO 8601 formatting and parsing' do
      it 'formats a known epoch into an ISO string' do
        expect(Use::Internal.iso(Use::Internal.at_ms(1_700_000_000_000))).to eql '2023-11-14T22:13:20Z'
      end

      it 'parses an ISO 8601 UTC string' do
        result = Use::Internal.parse_iso('1970-01-01T00:00:00Z')
        expect(result).to be_ok
        expect(Use::Internal.since_epoch_ms(result._1)).to eql 0
      end

      describe 'instants before the epoch' do
        it 'renders the millisecond before the epoch as the last of 1969' do
          expect(Use::Internal.iso(Use::Internal.at_ms(-1))).to eql '1969-12-31T23:59:59Z'
        end

        it 'renders exact midnight the day before' do
          expect(Use::Internal.iso(Use::Internal.at_ms(-86_400_000))).to eql '1969-12-31T00:00:00Z'
        end

        it 'renders a whole day earlier still' do
          expect(Use::Internal.iso(Use::Internal.at_ms(-86_400_001))).to eql '1969-12-30T23:59:59Z'
        end
      end

      it 'parses with a space separator (PostgreSQL style)' do
        result = Use::Internal.parse_iso('2023-11-14 22:13:20Z')
        expect(result).to be_ok
        expect(Use::Internal.since_epoch_ms(result._1)).to eql 1_700_000_000_000
      end

      it 'parses sub-second precision' do
        result = Use::Internal.parse_iso('2023-11-14T22:13:20.123Z')
        expect(result).to be_ok
        expect(Use::Internal.since_epoch_ms(result._1)).to eql 1_700_000_000_123
      end

      it 'parses zero-padded hour/minute/second fields' do
        result = Use::Internal.parse_iso('2026-05-22T09:08:07Z')
        expect(result).to be_ok
      end

      it 'returns Err for an invalid timestamp' do
        expect(Use::Internal.parse_iso('not-a-time')).to be_err
      end

      it 'returns Err for a date the calendar does not have' do
        expect(Use::Internal.parse_iso('2023-02-29T12:00:00Z')).to be_err
        expect(Use::Internal.parse_iso('2023-13-01T12:00:00Z')).to be_err
      end

      it 'projects an Instant onto a Calendar Date' do
        d = Use::Internal.to_date(Use::Internal.at_ms(1_700_000_000_000))
        expect(d).to have_attributes(year: 2023, day: 14)
        expect(d.month).to be_nov
      end
    end

    describe 'Comparable / Eq on Instant' do
      it 'orders instants' do
        a = Use::Internal.at_ms(100)
        b = Use::Internal.at_ms(200)
        expect(Use::Internal.before(a, b)).to be true
        expect(Use::Internal.before(b, a)).to be false
      end

      it 'compares for equality' do
        a = Use::Internal.at_ms(100)
        b = Use::Internal.at_ms(100)
        c = Use::Internal.at_ms(101)
        expect(Use::Internal.equal(a, b)).to be true
        expect(Use::Internal.equal(a, c)).to be false
      end
    end

    describe 'Encodable / Decodable' do
      let(:source) do
        <<~JADE
          module Json exposing (
            duration_from_json,
            duration_to_json,
            instant_from_json,
            instant_to_json,
            make_duration,
          )

          import Clock exposing (Duration, Instant)
          import Encode
          import Decode exposing (DecodeError)


          def make_duration(ms: Int) -> Duration
            Clock.millis(ms)
          end


          def instant_to_json(i: Instant) -> String
            Encode.encode_to_string(Encode.encode(i))
          end


          def instant_from_json(s: String) -> Result(Instant, DecodeError)
            Decode.from_json(s)
          end


          def duration_to_json(d: Duration) -> String
            Encode.encode_to_string(Encode.encode(d))
          end


          def duration_from_json(s: String) -> Result(Duration, DecodeError)
            Decode.from_json(s)
          end
        JADE
      end

      before { test_compiler.require(source) }

      it 'encodes an Instant as ISO 8601' do
        i = Use::Internal.at_ms(1_700_000_000_000)
        expect(Json::Internal.instant_to_json(i)).to eql '"2023-11-14T22:13:20Z"'
      end

      it 'decodes an Instant from ISO 8601' do
        result = Json::Internal.instant_from_json('"2023-11-14T22:13:20Z"')
        expect(result).to be_ok
        expect(Use::Internal.since_epoch_ms(result._1)).to eql 1_700_000_000_000
      end

      it 'fails decoding an invalid Instant' do
        expect(Json::Internal.instant_from_json('"nope"')).to be_err
      end

      # Decodable(Instant) reads the wire form in Ruby (Stdlib::Text)
      # while `Clock.from_iso` is still the Jade parser. They have to accept
      # exactly the same strings and produce exactly the same Instants, so
      # compare them rather than restate whatever the grammar happens to be.
      # Timezone offsets are in the list because neither one accepts them.
      describe 'the native wire parser against Clock.from_iso' do
        let(:instant_strings) do
          [
            '2023-11-14T22:13:20Z', '2023-11-14 22:13:20', '2023-11-14T22:13:20',
            '2023-11-14T22:13:20.5Z', '2023-11-14T22:13:20.25Z',
            '2023-11-14T22:13:20.250Z', '2023-11-14T22:13:20.123456Z',
            '1970-01-01T00:00:00Z', '0001-01-01T00:00:00Z', '9999-12-31T23:59:59Z',
            '2024-02-29T12:00:00Z', '1900-02-28T12:00:00Z',
            '2023-1-4T2:3:4Z', '2023-11-14T24:99:99Z',
            '2023-13-99T12:00:00Z', '2023-00-00T12:00:00Z',
            '2023-02-29T12:00:00Z', '1900-02-29T12:00:00Z',
            '2023-11-14T12:00:00+02:00', '2023-11-14T12:00:00-05:00',
            '2023-11-14T12:00', '2023-11-14T', '2023-11-14',
            '2023-11-14TT12:00:00Z', '2023-11-14T12:00:00ZZ',
            '2023-11-14T12:00:00.', 'T12:00:00Z', '', 'nope',
            '-2023-11-14T00:00:00Z',
          ]
        end

        def jade_parse(str)
          case Use::Internal.parse_iso(str)
          in Jade::Result::Ok[instant] then instant
          in Jade::Result::Err then nil
          end
        end

        it 'accepts and rejects exactly the same strings' do
          disagreements = instant_strings.reject do |str|
            Jade::Stdlib::Text.to_instant(str) == jade_parse(str)
          end

          expect(disagreements).to be_empty
        end

        it 'covers both outcomes, so the comparison is not vacuous' do
          expect(instant_strings.map { jade_parse(it).nil? }.uniq).to contain_exactly(true, false)
        end
      end

      it 'encodes a Duration as Int milliseconds' do
        d = Json::Internal.make_duration(5000)
        expect(Json::Internal.duration_to_json(d)).to eql '5000'
      end

      it 'decodes a Duration from Int milliseconds' do
        result = Json::Internal.duration_from_json('5000')
        expect(result).to be_ok
        expect(result._1).to eql Json::Internal.make_duration(5000)
      end
    end
  end
end
