require 'spec_helper'

module Jade
  describe Capabilities::Declarations do
    include_context 'with a project that declares effects'

    context 'when the line matches' do
      let(:app) { app_with('uses Store.read', 'fetch(k)') }

      it 'says nothing' do
        expect(messages).to be_empty
      end

      it 'takes every tag of a port, and the qualified name of an untagged one' do
        expect(messages('Store')).to be_empty
      end

      it 'compiles' do
        expect { load }.not_to raise_error
      end
    end

    context 'without a line' do
      let(:app) { app_with('', 'put_twice(k)') }

      it 'says nothing' do
        expect(messages).to be_empty
      end
    end

    context 'when the line misses an effect' do
      let(:app) { app_with('uses Store.read', 'Task.and_then(fetch(k), put_twice)') }

      it 'names it, for a callback too' do
        expect(messages).to eq ['`go` reaches `Store.write`, but its `uses` does not list it']
      end

      it 'says how it gets there' do
        expect(notes).to eq ['it gets there through Store.put_twice -> Kv.put']
      end

      it 'fails the compilation' do
        expect { load }.to raise_error(CompilationError, /reaches `Store.write`/)
      end
    end

    context 'when the line lists an effect it never reaches' do
      let(:app) { app_with('uses Store.read, Store.write', 'fetch(k)') }

      it 'names it' do
        expect(messages).to eq ['`go` says it uses `Store.write`, but never reaches it']
      end
    end

    context 'when the line misspells an effect' do
      let(:app) { app_with('uses Store.raed', 'fetch(k)') }

      it 'suggests the one it reaches' do
        expect(notes).to include 'did you mean `Store.read`?'
      end
    end

    context 'when a port has two tags and the line lists one' do
      let(:swapped_uses) { 'uses Store.read' }
      let(:app) { app_with('', 'fetch(k)') }

      it 'asks for the other' do
        expect(messages('Store')).to eq ['`swapped` reaches `Store.write`, but its `uses` does not list it']
      end
    end

    context 'when `uses ()` covers a function that' do
      context 'has no effects' do
        let(:app) { app_with('uses ()', 'String.reverse(k)', returns: 'String') }

        it('is accepted') { expect(messages).to be_empty }
      end

      context 'runs a task and returns a plain value' do
        let(:app) { app_with('uses ()', 'Task.run(fetch(k))', returns: 'Result(String, String)') }

        it 'is refused' do
          expect(messages).to eq ['`go` reaches `Store.read`, but its `uses` does not list it']
        end
      end

      context 'reaches a port through an implementation written as a lambda' do
        let(:app) { app_with('uses ()', 'save(Box(k))') }

        it 'is refused, naming the implementation' do
          expect(notes).to eq ['it gets there through Saves(Store.Box).save -> Kv.put']
        end
      end
    end

    context 'when the module says `uses ()`' do
      let(:app) do
        <<~JADE
          module App exposing (go) uses ()

          import Store exposing (Saves, fetch, put_twice)


          struct Crate = { v: String }


          implements Saves(Crate) with
            save: (c) -> { put_twice(c.v) }
          end


          def go(n: Int) -> Int
            n + 1
          end


          def hidden(k: String) -> Task(String, String)
            fetch(k)
          end
        JADE
      end

      it 'refuses an effect anywhere in it, exposed or not' do
        expect(messages).to contain_exactly(
          '`hidden` reaches `Store.read`, but its module says `uses ()`',
          '`Saves(App.Crate).save` reaches `Store.write`, but its module says `uses ()`',
        )
      end
    end

    context 'when functions of a `uses ()` module call one another' do
      let(:app) do
        <<~JADE
          module App exposing (go) uses ()

          import Store exposing (fetch)


          def go(k: String) -> Task(String, String)
            middle(k)
          end


          def middle(k: String) -> Task(String, String)
            fetch(k)
          end
        JADE
      end

      it 'reports the one that brings the effect in' do
        expect(messages).to eq ['`middle` reaches `Store.read`, but its module says `uses ()`']
      end
    end

    context 'when something it reaches did not compile' do
      let(:app) { app_with('uses ()', 'k', returns: 'String') }

      it 'says it cannot be checked' do
        load(tolerant: true)
          .then { |registry| registry.update_module(registry.get('App').with(usage_index: nil)) }
          .then { described_class.check(it) }
          .then { |(_, errors)| expect(errors.fetch('App').map(&:message)).to match [/cannot be checked/] }
      end
    end

    context 'when a cached module gains an effect in a dependency' do
      let(:app) { app_with('uses Store.read', 'fetch(k)') }

      it 'notices without recompiling the module' do
        Dir.mktmpdir do |cache_dir|
          load(cache_dir:)
          write('store', store.sub("  get(k)\n", "  swap(k)\n"))

          expect { ModuleLoader.load(@root, 'app.jd', cache_dir:) }
            .to raise_error(CompilationError, /reaches `Store.write`/)
        end
      end
    end
  end
end
