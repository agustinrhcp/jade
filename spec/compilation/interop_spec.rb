require 'spec_helper'

require 'jade'
require 'jade/module_loader'

module Jade
  describe 'Interop' do
    include_context 'with test compiler'

    module TestDate
      extend Jade::Port

      require 'date'

      TODAY = ::Date.new(2026, 1, 31).freeze

      def self.to_i(date)
        (date.year.to_s +
          date.month.to_s.rjust(2, '0') +
          date.day.to_s.rjust(2, '0')).to_i
      end

      task :internal_today do |t|
        t.ok(to_i(TODAY))
      end

      task :internal_today_plus_n_days do |t, n|
        t.ok(to_i(TODAY + n))
      end
    end

    let(:with_interop_source) do
      <<~JADE
        module WithInterop exposing (today)

        uses Jade::TestDate with
          internal_today : Task(Int, Never),
          internal_today_plus_n_days : Int -> Task(Int, Never)
        end


        def today -> Task(Int, Never)
          internal_today()
        end


        def today_plus_n_days(n: Int) -> Task(Int, Never)
          internal_today_plus_n_days(n)
        end
      JADE
    end

    it 'returns an Int wrapped in Task' do
      test_compiler.require(with_interop_source)
      expect(WithInterop::Internal.today().run).to be_ok(20260131)
      expect(WithInterop::Internal.today_plus_n_days(1).run).to be_ok(20260201)
    end

    context 'when a module exposes its ports' do
      let(:exposed_ports_source) do
        <<~JADE
          module ExposedPorts exposing (internal_today, internal_today_plus_n_days)

          uses Jade::TestDate with
            internal_today : Task(Int, Never),
            internal_today_plus_n_days : Int -> Task(Int, Never)
          end
        JADE
      end

      let(:importing_source) do
        <<~JADE
          module UsesExposedPorts exposing (today, tomorrow)

          import ExposedPorts exposing (internal_today, internal_today_plus_n_days)


          def today -> Task(Int, Never)
            internal_today()
          end


          def tomorrow -> Task(Int, Never)
            internal_today_plus_n_days(1)
          end
        JADE
      end

      it 'lets another module call every one of them' do
        test_compiler.write(exposed_ports_source)
        test_compiler.require(importing_source)
        expect(UsesExposedPorts::Internal.today.run).to be_ok(20260131)
        expect(UsesExposedPorts::Internal.tomorrow.run).to be_ok(20260201)
      end
    end

    context 'more elaborate date' do
      module TestBetterDate
        extend Jade::Port

        require 'date'

        TODAY = ::Date.new(2026, 1, 31).freeze

        task :internal_today do |t|
          t.ok({ year: TODAY.year, month: TODAY.month, day: TODAY.day })
        end
      end

      let(:with_interop_source) do
        <<~JADE
          module WithInterop exposing (today)

          uses Jade::TestBetterDate with
            internal_today : Task({ year: Int, month: Int, day: Int }, Never)
          end


          def today -> Task({ year: Int, month: Int, day: Int }, Never)
            internal_today()
          end
        JADE
      end

      it 'returns a record wrapped in Task' do
        test_compiler.require(with_interop_source)

        expect(WithInterop::Internal.today().run)
          .to be_ok(have_attributes(year: 2026, month: 1, day: 31))
      end

      context 'when expecting a type variable in a return-position-only caller' do
        let(:with_interop_source) do
          <<~JADE
            module WithInterop exposing (today)

            uses Jade::TestBetterDate with
              internal_today : Task(a, Never)
            end


            def today -> Task(a, Never)
              internal_today()
            end
          JADE
        end

        it 'compiles but the fn raises NotExposed when called from Ruby' do
          test_compiler.require(with_interop_source)
          expect { WithInterop.today }
            .to raise_error(Jade::Interop::NotExposed, /WithInterop\.today is not exposed/)
        end
      end

      context 'when the Task err arm has no Encodable impl' do
        let(:with_interop_source) do
          <<~JADE
            module WithInterop exposing (run_)

            def run_(n: Int) -> Task(Int, Char)
              Task.succeed(n)
            end
          JADE
        end

        it 'compiles but the fn raises NotExposed when called from Ruby' do
          test_compiler.require(with_interop_source)
          expect { WithInterop.run_(1) }
            .to raise_error(
              Jade::Interop::NotExposed,
              /WithInterop\.run_ is not exposed.*Char.*Encodable/,
            )
        end
      end

      context 'when expecting a named struct' do
        module TestStructDate
          extend Jade::Port

          require 'date'

          TODAY = ::Date.new(2026, 1, 31).freeze

          task :internal_today do |t|
            t.ok({ year: TODAY.year, month: TODAY.month, day: TODAY.day })
          end
        end

        let(:with_interop_source) do
          <<~JADE
            module WithInterop exposing (today)

            struct Date = {
              year: Int,
              month: Int,
              day: Int
            }


            uses Jade::TestStructDate with
              internal_today : Task(Date, Never)
            end


            def today -> Task(Date, Never)
              internal_today()
            end
          JADE
        end

        it 'coerces the hash into a struct' do
          test_compiler.require(with_interop_source)

          expect(WithInterop::Internal.today().run)
            .to be_ok(have_attributes(year: 2026, month: 1, day: 31))
        end
      end

      context 'when expecting a non literal constructor' do
        let(:with_interop_source) do
          <<~JADE
            module WithInterop exposing (today)

            type Date = Date(Int, Int, Int)


            uses Jade::TestBetterDate with
              internal_today : Task(Date, Never)
            end


            def today -> Task(Date, Never)
              internal_today()
            end
          JADE
        end

        it 'fails — Decodable cannot be derived and the user did not implement it' do
          expect { test_compiler.require(with_interop_source) }
            .to raise_error(CompilationError, /Port `internal_today` cannot decode its ok arm \(`Date`\): no Decodable instance/)
        end
      end

      context 'when expecting a Maybe value' do
        module TestMaybeDate
          extend Jade::Port

          require 'date'

          TODAY = ::Date.new(2026, 1, 31).freeze

          task :internal_today do |t|
            t.ok({ year: TODAY.year, month: TODAY.month, day: TODAY.day })
          end
        end

        let(:with_interop_source) do
          <<~JADE
            module WithInterop exposing (today)

            uses Jade::TestMaybeDate with
              internal_today : Task(Maybe({ year: Int, month: Int, day: Int }), Never)
            end


            def today -> Task(Maybe({ year: Int, month: Int, day: Int }), Never)
              internal_today()
            end
          JADE
        end

        it 'returns a Just wrapped in Task' do
          test_compiler.require(with_interop_source)

          expect(WithInterop::Internal.today().run).to be_ok(look_like(:Just, anything))
        end
      end

      context 'when a port does not return Task' do
        let(:with_interop_source) do
          <<~JADE
            module WithInterop exposing (today)

            uses Jade::TestBetterDate with
              internal_today : { year: Int, month: Int, day: Int }
            end


            def today -> { year: Int, month: Int, day: Int }
              internal_today()
            end
          JADE
        end

        it 'fails with NonTaskPort error' do
          expect { test_compiler.require(with_interop_source) }
            .to raise_error(CompilationError, /Port `internal_today` must return a Task type/)
        end
      end

      context 'when a port declares a Task whose Ok arm is itself a Task' do
        let(:with_interop_source) do
          <<~JADE
            module WithInterop exposing (today)

            uses Jade::TestBetterDate with
              internal_today : Task(Task(Int, Never), Never)
            end


            def today -> Task(Task(Int, Never), Never)
              internal_today()
            end
          JADE
        end

        it 'fails with NestedTaskPort error' do
          expect { test_compiler.require(with_interop_source) }
            .to raise_error(CompilationError, /tasks must not return tasks/)
        end
      end
    end

    context 'task that errors' do
      module TestFallible
        extend Jade::Port

        task :fetch_data do |t|
          t.err("not found")
        end
      end

      let(:with_interop_source) do
        <<~JADE
          module WithInterop exposing (fetch)

          uses Jade::TestFallible with
            fetch_data : Task(Int, String)
          end


          def fetch -> Task(Int, String)
            fetch_data()
          end
        JADE
      end

      it 'returns an Err wrapped in Task' do
        test_compiler.require(with_interop_source)
        expect(WithInterop::Internal.fetch().run).to be_err("not found")
      end
    end

    context 'task where the port is not registered as a Task' do
      module TestBadPort
        extend self

        def fetch_number
          42
        end
      end

      let(:with_interop_source) do
        <<~JADE
          module WithInterop exposing (fetch)

          uses Jade::TestBadPort with
            fetch_number : Task(Int, Never)
          end


          def fetch -> Task(Int, Never)
            fetch_number()
          end
        JADE
      end

      it 'raises immediately when called' do
        test_compiler.require(with_interop_source)
        expect { WithInterop::Internal.fetch() }
          .to raise_error(Jade::Interop::PortNotRegistered, /not a Jade port/)
      end
    end

    context 'task where the inner value does not match the declared type' do
      module TestWrongInner
        extend Jade::Port

        task :fetch_number do |t|
          t.ok("oops, a string")
        end
      end

      let(:with_interop_source) do
        <<~JADE
          module WithInterop exposing (fetch)

          uses Jade::TestWrongInner with
            fetch_number : Task(Int, Never)
          end


          def fetch -> Task(Int, Never)
            fetch_number()
          end
        JADE
      end

      it 'raises a decode error lazily when run' do
        test_compiler.require(with_interop_source)
        task = WithInterop::Internal.fetch()
        expect { task.run }
          .to raise_error(Jade::Interop::DecodeError, /expected Int, got String/)
      end
    end

    context 'chaining port tasks with <-' do
      module TestArithmetic
        extend Jade::Port

        task(:get_one)   { |t| t.ok(1) }
        task(:get_two)   { |t| t.ok(2) }
        task(:get_error) { |t| t.err("port failed") }
      end

      let(:with_interop_source) do
        <<~JADE
          module WithInterop exposing (short_circuits, sum)

          uses Jade::TestArithmetic with
            get_one : Task(Int, String),
            get_two : Task(Int, String),
            get_error : Task(Int, String)
          end


          def sum -> Task(Int, String)
            one <- get_one()
            two <- get_two()
            Task.succeed(one + two)
          end


          def short_circuits -> Task(Int, String)
            one <- get_error()
            two <- get_two()
            Task.succeed(one + two)
          end
        JADE
      end

      before { test_compiler.require(with_interop_source) }

      it 'chains port tasks and returns the combined result' do
        expect(WithInterop::Internal.sum().run).to be_ok(3)
      end

      it 'short-circuits when a port task fails' do
        expect(WithInterop::Internal.short_circuits().run).to be_err("port failed")
      end

      it 'is lazy — no Ruby code runs until .run' do
        task = WithInterop::Internal.sum()
        expect(task).to be_a(Jade::Task)
      end
    end

    context 'a port using Decode.Value opts out of decoding' do
      module TestPassThrough
        extend Jade::Port

        task :fetch_anything do |t|
          t.ok({ totally: 'arbitrary', nested: { stuff: [1, 2, 3] } })
        end
      end

      let(:with_interop_source) do
        <<~JADE
          module WithInterop exposing (fetch)

          import Decode exposing (Value)


          uses Jade::TestPassThrough with
            fetch_anything : Task(Value, Never)
          end


          def fetch -> Task(Value, Never)
            fetch_anything()
          end
        JADE
      end

      it 'passes the raw Ruby value through unchanged' do
        test_compiler.require(with_interop_source)
        result = WithInterop::Internal.fetch().run
        expect(result).to be_ok
        expect(result._1).to eql({ totally: 'arbitrary', nested: { stuff: [1, 2, 3] } })
      end

      # `Value` has instances on both sides, so the opt-out survives being
      # nested — a list of them, a field holding one.
      context 'nested in a list, on both sides of the port' do
        module TestPassThroughList
          extend Jade::Port

          task(:query_raw) { |t, sql, params| t.ok([sql, *params]) }
        end

        let(:with_interop_source) do
          <<~JADE
            module WithInterop exposing (query)

            import Decode exposing (Value)


            uses Jade::TestPassThroughList with
              query_raw : String, List(Value) -> Task(List(Value), Never)
            end


            def query(sql: String, params: List(Value)) -> Task(List(Value), Never)
              query_raw(sql, params)
            end
          JADE
        end

        it 'hands Ruby the values untouched and takes them back the same way' do
          test_compiler.require(with_interop_source)

          result = WithInterop::Internal.query('select 1', [1, 'two', nil]).run

          expect(result).to be_ok
          expect(result._1).to eql(['select 1', 1, 'two', nil])
        end
      end
    end

    context 'a named struct produces an instance of the struct class' do
      module TestNamedStruct
        extend Jade::Port

        task :fetch_user do |t|
          t.ok({ name: 'Ada', age: 36 })
        end
      end

      let(:with_interop_source) do
        <<~JADE
          module WithInterop exposing (fetch)

          struct User = {
            name: String,
            age: Int
          }


          uses Jade::TestNamedStruct with
            fetch_user : Task(User, Never)
          end


          def fetch -> Task(User, Never)
            fetch_user()
          end
        JADE
      end

      it 'returns the struct as the named class' do
        test_compiler.require(with_interop_source)
        result = WithInterop::Internal.fetch().run
        expect(result).to be_ok
        expect(result._1).to be_a(WithInterop::User)
        expect(result._1.name).to eql 'Ada'
        expect(result._1.age).to eql 36
      end
    end

    context 'a port with a missing field surfaces the path' do
      module TestMissingField
        extend Jade::Port

        task :fetch_user do |t|
          t.ok({ name: 'Ada' })
        end
      end

      let(:with_interop_source) do
        <<~JADE
          module WithInterop exposing (fetch)

          struct User = {
            name: String,
            age: Int
          }


          uses Jade::TestMissingField with
            fetch_user : Task(User, Never)
          end


          def fetch -> Task(User, Never)
            fetch_user()
          end
        JADE
      end

      it 'raises with a path-aware message' do
        test_compiler.require(with_interop_source)
        expect { WithInterop::Internal.fetch().run }
          .to raise_error(Jade::Interop::DecodeError, /missing field `age`/)
      end
    end

    context 'a port with a union type uses the user-implemented Decodable' do
      module TestUnionPort
        extend Jade::Port

        task(:fetch_active)   { |t| t.ok('active') }
        task(:fetch_inactive) { |t| t.ok('inactive') }
        task(:fetch_bogus)    { |t| t.ok('weird') }
      end

      let(:with_interop_source) do
        <<~JADE
          module WithInterop exposing (active, bogus, inactive)

          import Decode exposing (Decodable, Decoder)


          type Status
            = Active
            | Inactive


          def status_decoder -> Decoder(Status)
            Decode.and_then(
              Decode.string,
              (s) -> {
                case s
                in "active" then Decode.succeed(Active)
                in "inactive" then Decode.succeed(Inactive)
                else Decode.fail("unknown status: " ++ s)
                end
              },
            )
          end


          implements Decodable(Status) with
            decoder: status_decoder
          end


          uses Jade::TestUnionPort with
            fetch_active : Task(Status, Never),
            fetch_inactive : Task(Status, Never),
            fetch_bogus : Task(Status, Never)
          end


          def active -> Task(Status, Never)
            fetch_active()
          end


          def inactive -> Task(Status, Never)
            fetch_inactive()
          end


          def bogus -> Task(Status, Never)
            fetch_bogus()
          end
        JADE
      end

      before { test_compiler.require(with_interop_source) }

      it 'decodes the active variant' do
        result = WithInterop::Internal.active().run
        expect(result).to be_ok
        expect(result._1).to look_like(:Active)
      end

      it 'decodes the inactive variant' do
        result = WithInterop::Internal.inactive().run
        expect(result).to be_ok
        expect(result._1).to look_like(:Inactive)
      end

      it 'raises when the decoder rejects the value' do
        expect { WithInterop::Internal.bogus().run }
          .to raise_error(Jade::Interop::DecodeError, /unknown status: weird/)
      end
    end

    context 'polymorphic ports' do
      module TestPolyPort
        extend Jade::Port

        task(:fetch_patient) { |t| t.ok({ name: 'Alice', age: 31 }) }
        task(:fetch_bad)     { |t| t.ok({ name: 'Alice' }) }
        task(:echo)          { |t, x| t.ok(x) }
      end

      let(:with_interop_source) do
        <<~JADE
          module WithInterop exposing (bad, echo_patient, patient)

          struct Patient = {
            name: String,
            age: Int
          }


          uses Jade::TestPolyPort with
            fetch_patient : Task(a, Never),
            fetch_bad : Task(a, Never),
            echo : Patient -> Task(a, a)
          end


          def patient -> Task(Patient, Never)
            fetch_patient()
          end


          def bad -> Task(Patient, Never)
            fetch_bad()
          end


          def echo_patient(p: Patient) -> Task(Patient, Patient)
            echo(p)
          end
        JADE
      end

      before { test_compiler.require(with_interop_source) }

      it 'decodes a polymorphic port with the caller-side concrete type' do
        result = WithInterop::Internal.patient().run
        expect(result).to be_ok
        expect(result._1).to look_like(:Patient, name: 'Alice', age: 31)
      end

      it 'raises DecodeError when the stub data does not match the caller type' do
        expect { WithInterop::Internal.bad().run }
          .to raise_error(Jade::Interop::DecodeError)
      end

      it 'dedupes the Decodable constraint when the same var appears in both arms' do
        p = WithInterop::Patient[name: 'Cara', age: 22]
        result = WithInterop::Internal.echo_patient(p).run
        expect(result).to be_ok
        expect(result._1).to look_like(:Patient, name: 'Cara', age: 22)
      end

      context 'both arms polymorphic: Task(a, e)' do
        module TestPolyBothArms
          extend Jade::Port

          task(:try_fetch_ok)  { |t| t.ok({ name: 'Dan', age: 11 }) }
          task(:try_fetch_err) { |t| t.err(42) }
        end

        let(:both_arms_source) do
          <<~JADE
            module BothArms exposing (parse_err, parse_ok)

            struct Patient = {
              name: String,
              age: Int
            }


            uses Jade::TestPolyBothArms with
              try_fetch_ok : Task(a, e),
              try_fetch_err : Task(a, e)
            end


            def parse_ok -> Task(Patient, Int)
              try_fetch_ok()
            end


            def parse_err -> Task(Patient, Int)
              try_fetch_err()
            end
          JADE
        end

        before { test_compiler.require(both_arms_source) }

        it 'decodes the ok arm into the caller-side ok type' do
          result = BothArms::Internal.parse_ok().run
          expect(result).to be_ok
          expect(result._1).to look_like('BothArms::Patient', name: 'Dan', age: 11)
        end

        it 'decodes the err arm into the caller-side err type' do
          result = BothArms::Internal.parse_err().run
          expect(result).to be_err(42)
        end
      end

      context 'nested-var arm (tier-2): Maybe(a)' do
        module TestPolyMaybe
          extend Jade::Port

          task(:fetch_some) { |t| t.ok({ name: 'Alice', age: 31 }) }
          task(:fetch_none) { |t| t.ok(nil) }
        end

        let(:maybe_source) do
          <<~JADE
            module MaybeNested exposing (none, some)

            struct Patient = {
              name: String,
              age: Int
            }


            uses Jade::TestPolyMaybe with
              fetch_some : Task(Maybe(a), Never),
              fetch_none : Task(Maybe(a), Never)
            end


            def some -> Task(Maybe(Patient), Never)
              fetch_some()
            end


            def none -> Task(Maybe(Patient), Never)
              fetch_none()
            end
          JADE
        end

        before { test_compiler.require(maybe_source) }

        it 'composes Decode.nullable around the caller-side decoder' do
          result = MaybeNested::Internal.some().run
          expect(result).to be_ok
          expect(result._1).to look_like(:Just, look_like('MaybeNested::Patient', name: 'Alice', age: 31))
        end

        it 'decodes nil as Nothing' do
          result = MaybeNested::Internal.none().run
          expect(result).to be_ok
          expect(result._1).to look_like(:Nothing)
        end
      end

      context 'doubly nested arm (tier-2): List(Maybe(a))' do
        module TestPolyListMaybe
          extend Jade::Port

          task(:fetch_list_maybe) { |t| t.ok([{ name: 'A', age: 1 }, nil, { name: 'C', age: 3 }]) }
        end

        let(:doubly_source) do
          <<~JADE
            module DoublyNested exposing (fetch)

            struct Patient = {
              name: String,
              age: Int
            }


            uses Jade::TestPolyListMaybe with
              fetch_list_maybe : Task(List(Maybe(a)), Never)
            end


            def fetch -> Task(List(Maybe(Patient)), Never)
              fetch_list_maybe()
            end
          JADE
        end

        it 'composes Decode.list and Decode.nullable around the caller-side decoder' do
          test_compiler.require(doubly_source)
          result = DoublyNested::Internal.fetch().run
          expect(result).to be_ok
          expect(result._1.length).to eql 3
          expect(result._1[0]).to look_like(:Just, look_like('DoublyNested::Patient', name: 'A', age: 1))
          expect(result._1[1]).to look_like(:Nothing)
          expect(result._1[2]).to look_like(:Just, look_like('DoublyNested::Patient', name: 'C', age: 3))
        end
      end

      context 'nested-var arm (tier-2): List(a)' do
        module TestPolyList
          extend Jade::Port

          task(:fetch_list) do |t|
            t.ok([{ name: 'Alice', age: 31 }, { name: 'Bob', age: 42 }])
          end
        end

        let(:nested_source) do
          <<~JADE
            module Nested exposing (fetch)

            struct Patient = {
              name: String,
              age: Int
            }


            uses Jade::TestPolyList with
              fetch_list : Task(List(a), Never)
            end


            def fetch -> Task(List(Patient), Never)
              fetch_list()
            end
          JADE
        end

        it 'composes Decode.list around the caller-side decoder' do
          test_compiler.require(nested_source)
          result = Nested::Internal.fetch().run
          expect(result).to be_ok
          expect(result._1.length).to eql 2
          expect(result._1[0]).to look_like('Nested::Patient', name: 'Alice', age: 31)
          expect(result._1[1]).to look_like('Nested::Patient', name: 'Bob', age: 42)
        end
      end
    end

    context 'stdlib date' do
      module Stdlib
        require 'date'

        module Date
          extend Jade::Port

          TODAY = ::Date.new(2026, 2, 5).freeze

          task :today_ do |t|
            t.ok({ year: TODAY.year, month: TODAY.month, day: TODAY.day })
          end
        end
      end

      let(:stdlib_date) do
        <<~JADE
          module StdlibDate exposing (today, year)

          uses Jade::Stdlib::Date with
            today_ : Task({ year: Int, month: Int, day: Int }, Never)
          end


          def today -> Task({ year: Int, month: Int, day: Int }, Never)
            today_()
          end


          def year(date: { year: Int, month: Int, day: Int }) -> Int
            date.year
          end
        JADE
      end

      it 'returns a Task with the date' do
        test_compiler.require(stdlib_date)
        result = StdlibDate::Internal.today().run
        expect(result).to be_ok
        expect(StdlibDate::Internal.year(result._1)).to eql 2026
      end
    end

    context 'port arguments are encoded on the way out' do
      module TestArgEncoding
        extend Jade::Port

        task(:shift_months) { |t, iso, months| t.ok(iso.sub('2026', (2026 + months).to_s)) }
        task(:rename_user)  { |t, user| t.ok(user.merge('name' => 'Grace')) }
        task(:echo)         { |t, x| t.ok(x) }
        task(:raw)          { |t, x| t.ok(x.fetch(:kept)) }
      end

      let(:with_interop_source) do
        <<~JADE
          module ArgEncoding exposing (echo_list, next_year, raw_field, rename)

          import Clock exposing (Instant)
          import Decode exposing (Value)


          struct User = {
            name: String,
            age: Int
          }


          uses Jade::TestArgEncoding with
            shift_months : Instant, Int -> Task(Instant, Never),
            rename_user : User -> Task(User, Never),
            echo : a -> Task(a, Never),
            raw : Value -> Task(String, Never)
          end


          def next_year(i: Instant) -> Task(Instant, Never)
            shift_months(i, 1)
          end


          def rename(u: User) -> Task(User, Never)
            rename_user(u)
          end


          def echo_list(xs: List(Int)) -> Task(List(Int), Never)
            echo(xs)
          end


          def raw_field(v: Value) -> Task(String, Never)
            raw(v)
          end
        JADE
      end

      before { test_compiler.require(with_interop_source) }

      it 'hands Ruby the wire form of a rich type, and takes it back' do
        ArgEncoding::Internal
          .next_year(Jade::Clock::Instant[1785585600000])
          .run
          .then do |result|
            expect(result).to be_ok
            expect(result._1).to be_a(Jade::Clock::Instant)
            expect(Jade::Clock::Internal.to_iso(result._1)).to start_with('2027-')
          end
      end

      it 'encodes a struct argument to a hash' do
        ArgEncoding::User[name: 'Ada', age: 36]
          .then { ArgEncoding::Internal.rename(it).run }
          .then do |result|
            expect(result).to be_ok
            expect(result._1).to be_a(ArgEncoding::User)
            expect(result._1.name).to eql 'Grace'
          end
      end

      it 'encodes a polymorphic argument with the call site instance' do
        expect(ArgEncoding::Internal.echo_list([1, 2, 3]).run).to be_ok([1, 2, 3])
      end

      it 'leaves a Decode.Value argument untouched' do
        expect(ArgEncoding::Internal.raw_field({ kept: 'as is' }).run).to be_ok('as is')
      end
    end

    context 'a port carrying a tuple, a dict and a set' do
      module TestStructuralPort
        extend Jade::Port

        task(:echo_pair) { |t, pair| t.ok(pair) }
        task(:echo_dict) { |t, dict| t.ok(dict) }
        task(:echo_set)  { |t, set| t.ok(set) }
      end

      let(:with_interop_source) do
        <<~JADE
          module Structural exposing (dict, pair, set)

          import Dict exposing (Dict)
          import Set exposing (Set)


          uses Jade::TestStructuralPort with
            echo_pair : (String, Int) -> Task((String, Int), Never),
            echo_dict : Dict(String, Int) -> Task(Dict(String, Int), Never),
            echo_set : Set(Int) -> Task(Set(Int), Never)
          end


          def pair(p: (String, Int)) -> Task((String, Int), Never)
            echo_pair(p)
          end


          def dict(d: Dict(String, Int)) -> Task(Dict(String, Int), Never)
            echo_dict(d)
          end


          def set(s: Set(Int)) -> Task(Set(Int), Never)
            echo_set(s)
          end
        JADE
      end

      before { test_compiler.require(with_interop_source) }

      it 'hands Ruby a positional array for a tuple' do
        Structural::Internal
          .pair(Jade::Tuple::Tuple2['a', 1])
          .run
          .then { expect(it).to be_ok(look_like(:Tuple2, 'a', 1)) }
      end

      it 'hands Ruby a list of pairs for a dict' do
        Structural::Internal
          .dict(Jade::Dict::Dict[{ 'k' => 2 }])
          .run
          .then { expect(it).to be_ok(have_attributes(entries: { 'k' => 2 })) }
      end

      it 'hands Ruby an array for a set' do
        Structural::Internal
          .set(Jade::Set::Set[{ 1 => true }])
          .run
          .then { expect(it).to be_ok(have_attributes(entries: { 1 => true })) }
      end
    end

    context 'a port argument with no Encodable instance' do
      let(:with_interop_source) do
        <<~JADE
          module NoEncoder exposing (send)

          type Shape
            = Circle(Int)
            | Square(Int)


          uses Jade::TestArgEncoding with
            echo : Shape -> Task(Int, Never)
          end


          def send(s: Shape) -> Task(Int, Never)
            echo(s)
          end
        JADE
      end

      it 'is a compile error naming the argument' do
        expect { test_compiler.require(with_interop_source) }
          .to raise_error(
            CompilationError,
            /Port `echo` cannot encode argument 1 \(`Shape`\): no Encodable instance/,
          )
      end
    end

    context 'a port returning an anonymous record' do
      module TestAnonRecord
        extend Jade::Port

        task :fetch_pair do |t|
          t.ok({ 'x' => 1, 'y' => 'a' })
        end
      end

      let(:with_interop_source) do
        <<~JADE
          module AnonRecord exposing (pair)

          uses Jade::TestAnonRecord with
            fetch_pair : Task({ x: Int, y: String }, Never)
          end


          def pair -> Task({ x: Int, y: String }, Never)
            fetch_pair()
          end
        JADE
      end

      before { test_compiler.require(with_interop_source) }

      def decode_pair
        AnonRecord::Internal.pair.run.then { |r| r.deconstruct.first }
      end

      it 'decodes two records of the same shape to equal values' do
        expect(decode_pair).to eq decode_pair
      end

      it 'decodes the fields' do
        expect(decode_pair).to have_attributes(x: 1, y: 'a')
      end
    end
  end
end
