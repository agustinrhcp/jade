require 'spec_helper'

require 'jade'
require 'jade/module_loader'

module Jade
  describe 'a value on a line of its own' do
    def errors(body, result: 'Int')
      errors_in(<<~JADE)
        module Shop exposing (go)


        def save(n: Int) -> Task(Int, String)
          Task.succeed(n)
        end


        def check(n: Int) -> Result(Int, String)
          n > 0 ? Ok(n) : Err("no")
        end


        def go(n: Int) -> #{result}
        #{body.gsub(/^/, '  ').rstrip}
        end
      JADE
    end

    def errors_in(source)
      Dir.mktmpdir do |root|
        File.write(File.join(root, 'shop.jd'), source)
        ModuleLoader
          .load(root, 'shop.jd', tolerant: true)
          .modules
          .each_value
          .reject { Stdlib.is_stdlib?(it) }
          .flat_map { it.diagnostics.items }
          .select(&:error?)
          .map(&:message)
      end
    end

    let(:ignored_task) { 'This `Task` is ignored, so it never runs.' }
    let(:ignored_result) do
      'This `Result` is ignored, so an `Err` in it would be lost.'
    end

    it 'refuses a Task' do
      expect(errors("save(n)\nn")).to eq [ignored_task]
    end

    it 'refuses a Result' do
      expect(errors("check(n)\nn")).to eq [ignored_result]
    end

    it 'refuses each one' do
      expect(errors("save(n)\ncheck(n)\nn")).to eq [ignored_task, ignored_result]
    end

    it 'refuses a Task between binds' do
      expect(errors(<<~BODY, result: 'Task(Int, String)')).to eq [ignored_task]
        a <- save(n)
        save(a)
        save(a + 1)
      BODY
    end

    it 'refuses one in a branch' do
      expect(errors(<<~BODY)).to eq [ignored_task]
        if n > 0 then
          save(n)
          n
        else
          0
        end
      BODY
    end

    it 'refuses one whose type is only known from the call around it' do
      expect(errors(<<~BODY, result: 'List(Int)')).to eq [ignored_task]
        List.map([save], (f) -> {
          f(n)
          n
        })
      BODY
    end

    it 'refuses one thrown away with `_ =`' do
      expect(errors("_ = save(n)\n_ = check(n)\nn")).to eq [ignored_task, ignored_result]
    end

    it 'accepts a plain value thrown away with `_ =`' do
      expect(errors("_ = n + 1\nn")).to be_empty
    end

    it 'accepts one that is bound with `_ <-`' do
      expect(errors(<<~BODY, result: 'Task(Int, String)')).to be_empty
        _ <- save(n)
        save(n)
      BODY
    end

    it 'accepts one that is the answer' do
      expect(errors('save(n)', result: 'Task(Int, String)')).to be_empty
    end

    it 'reports only the mistake inside one that does not type-check' do
      expect(errors(<<~BODY)).to contain_exactly(/Task.*but found Result/)
        if n > 0 then
          save(n)
        else
          check(n)
        end
        n
      BODY
    end

    it 'refuses one named by an alias, in an implementation' do
      expect(errors_in(<<~JADE)).to eq [ignored_task]
        module Shop exposing (Basket(..))


        type alias Saved = Task(Int, String)


        interface Sized(a) with
          size : a -> Int
        end


        struct Basket = { count: Int }


        def save(n: Int) -> Saved
          Task.succeed(n)
        end


        implements Sized(Basket) with
          size: (b) -> {
            save(b.count)
            b.count
          }
        end
      JADE
    end

    # `selector` in `cols_projection` gives `projection` a requirement it does
    # not declare, and the module is then checked a second time.
    context 'in a module that is checked twice' do
      def errors_after(declaration)
        errors_in(<<~JADE)
          module Shop exposing (go)


          struct Sel(a) = { names: List(String) }


          interface Selectable(a) with
            selector : Sel(a)
          end


          interface Fetchable(x) with
            projection : x -> Sel(a)
          end


          struct Cols = { id: String }


          def cols_projection(c: Cols) -> Sel(a)
            selector
          end


          implements Fetchable(Cols) with
            projection: cols_projection
          end


          #{declaration.gsub(/\n(?=.)/, "\n          ").strip}
        JADE
      end

      it 'still refuses an ignored Task' do
        expect(errors_after(<<~JADE)).to eq [ignored_task]
          def go(n: Int) -> Int
            Task.succeed(n)
            n
          end
        JADE
      end

      it 'still refuses a missing branch' do
        expect(errors_after(<<~JADE)).to contain_exactly(/Nothing/)
          def go(m: Maybe(Int)) -> Int
            case m
            in Just(n) then n
            end
          end
        JADE
      end
    end
  end
end
