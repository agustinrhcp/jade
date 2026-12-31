require 'spec_helper'

require 'jade'

module Jade
  describe ModuleLoader::Memory do
    let(:leaf) do
      <<~JADE
        module Leaf exposing (n)

        def n -> Int
          42
        end
      JADE
    end

    let(:root) do
      <<~JADE
        module Root exposing (m)

        import Leaf exposing (n)


        def m -> Int
          n
        end
      JADE
    end

    def load(leaf:, root:, previous: Registry.new)
      ModuleLoader.load(
        '/nowhere',
        'root.jd',
        tolerant: true,
        overlays: { 'leaf.jd' => leaf, 'root.jd' => root },
        previous:,
      )
    end

    def messages(registry, name)
      registry.modules[name].diagnostics.items.map(&:message)
    end

    let(:first) { load(leaf:, root:) }

    it 'reuses every module when nothing changed' do
      second = load(leaf:, root:, previous: first)

      expect(second.modules['Leaf'].equal?(first.modules['Leaf'])).to be true
      expect(second.modules['Root'].equal?(first.modules['Root'])).to be true
    end

    it 'parses only the module that was edited' do
      second = load(leaf:, root: root.sub("  n\n", "  n + 1\n"), previous: first)

      expect(second.memory.parsed['Leaf'].equal?(first.memory.parsed['Leaf'])).to be true
      expect(second.memory.parsed['Root'].equal?(first.memory.parsed['Root'])).to be false
    end

    it 'recompiles an edited module and reuses the module it imports' do
      second = load(leaf:, root: root.sub("  n\n", "  n + 1\n"), previous: first)

      expect(second.modules['Leaf'].equal?(first.modules['Leaf'])).to be true
      expect(second.modules['Root'].equal?(first.modules['Root'])).to be false
    end

    it 'reuses a consumer when only the body of its import changed' do
      second = load(leaf: leaf.sub('42', '43'), root:, previous: first)

      expect(second.modules['Leaf'].generated).to include('43')
      expect(second.modules['Root'].equal?(first.modules['Root'])).to be true
    end

    it 'reports the same diagnostics as a fresh load when an import changes type' do
      edited = leaf.sub('Int', 'String').sub('42', '"a"')
      second = load(leaf: edited, root:, previous: first)

      expect(messages(second, 'Root')).not_to be_empty
      expect(messages(second, 'Root')).to eq messages(load(leaf: edited, root:), 'Root')
    end

    it 'holds one version of each module' do
      second = load(leaf: leaf.sub('42', '43'), root:, previous: first)

      expect(second.memory.parsed.keys).to contain_exactly('Leaf', 'Root')
      expect(second.memory.compiled.keys).to contain_exactly('Leaf', 'Root')
    end

    context 'with a module that says `uses ()`' do
      let(:leaf) do
        <<~JADE
          module Leaf exposing (n)

          import Debug


          def n -> Int
            42
          end
        JADE
      end

      let(:root) do
        <<~JADE
          module Root exposing (m)
          uses ()

          import Leaf exposing (n)


          def m -> Int
            n
          end
        JADE
      end

      let(:logging) { leaf.sub('42', 'Debug.log("n", 42)') }

      it 'follows an effect that comes and goes in the body of an import' do
        gained = load(leaf: logging, root:, previous: first)
        unchanged = load(leaf: logging, root:, previous: gained)
        lost = load(leaf:, root:, previous: unchanged)

        expect(messages(first, 'Root')).to be_empty
        expect(messages(gained, 'Root')).to contain_exactly(/reaches `Debug.log`/)
        expect(messages(unchanged, 'Root')).to eq messages(gained, 'Root')
        expect(messages(lost, 'Root')).to be_empty
      end

      it 'collects calls again only in the module that was edited' do
        second = load(leaf: logging, root:, previous: first)

        expect(second.memory.calls['Root'].equal?(first.memory.calls['Root'])).to be true
        expect(second.memory.calls['Leaf'].equal?(first.memory.calls['Leaf'])).to be false
      end

      it 'checks a module again only when something it can see changed' do
        second = load(leaf:, root:, previous: first)
        third = load(leaf: logging, root:, previous: second)

        expect(second.memory.uses['Root'].equal?(first.memory.uses['Root'])).to be true
        expect(third.memory.uses['Root'].equal?(second.memory.uses['Root'])).to be false
      end
    end
  end
end
