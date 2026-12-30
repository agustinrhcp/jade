require 'spec_helper'
require 'tmpdir'
require 'fileutils'

require 'jade/cli/check'

module Jade
  describe CLI::Check do
    let(:root) { Dir.mktmpdir('jade-check-spec') }
    let(:project) { Project.find(root) }

    before do
      FileUtils.mkdir_p(File.join(root, 'lib'))
      File.write(File.join(root, 'jade.json'), JSON.generate(source_roots: ['lib']))
    end

    after { FileUtils.rm_rf(root) }

    def write(name, source)
      File.write(File.join(root, 'lib', "#{name}.jd"), source)
    end

    def messages(*files)
      CLI::Check
        .diagnose(project, files)
        .map(&:message)
    end

    let(:good) do
      <<~JADE
        module Good exposing (shout)

        def shout(m: Maybe(String)) -> String
          m |> Maybe.with_default("nothing")
        end
      JADE
    end

    let(:invented) do
      <<~JADE
        module Bad exposing (total)

        def total(xs: List(Int)) -> Int
          xs |> List.fold_left(0, (a, b) -> { a + b })
        end
      JADE
    end

    describe 'a name that is not found' do
      let(:kind) { "module Kind exposing (Kind(..))\n\n\ntype Kind\n  = Asset\n  | Debt\n" }

      def helps(*files)
        CLI::Check
          .diagnose(project, files)
          .flat_map(&:annotations)
          .map(&:message)
      end

      it 'comes with the import, even from a module checked later' do
        write('a', "module A exposing (f)\n\ndef f(k: Kind) -> Int\n  1\nend\n")
        write('kind', kind)

        expect(helps).to eql ['import Kind exposing (Kind)']
      end

      it 'comes with the stdlib import when one file is checked' do
        write('a', "module A exposing (f)\n\ndef f -> String\n  Show.show(1)\nend\n")

        expect(helps('a.jd')).to eql ['import Show']
      end

      it 'comes with what to add to an import that is there' do
        write('a', "module A exposing (f)\n\nimport Kind as K\n\ndef f(k: Kind) -> Int\n  1\nend\n")
        write('kind', kind)

        expect(helps).to eql ['add Kind to import Kind']
      end

      it 'comes with three imports at most' do
        %w[b c d e].each do |name|
          write(name, "module #{name.upcase} exposing (T)\n\n\ntype T\n  = T\n")
        end
        write('a', "module A exposing (f)\n\ndef f(t: T) -> Int\n  1\nend\n")

        expect(helps)
          .to eql ['import B exposing (T) or import C exposing (T) or import D exposing (T)']
      end

      it 'comes with the constructors of a stdlib module that is imported' do
        write('a', "module A exposing (f)\n\nimport Calendar\n\ndef f -> Int\n  Mon\nend\n")

        expect(helps).to eql ['add Weekday(..) to import Calendar']
      end

      [
        ['the import has another name', 'import Show as S', 'def f -> String', 'Show.show(1)'],
        [
          'the import has a name already',
          'import Decode.Params as P',
          'def f(p: Params.Params) -> Int',
          '1',
        ],
        [
          'a new name would break the full one',
          'import Decode.Params',
          'def f(p: Decode.Params.Params, q: Params.Params) -> Int',
          '1',
        ],
      ].each do |(reason, import, signature, body)|
        it "comes with nothing when #{reason}" do
          write('a', "module A exposing (f)\n\n#{import}\n\n#{signature}\n  #{body}\nend\n")

          expect(messages).to have(1).item
          expect(helps).to be_empty
        end
      end

      it 'comes with nothing when two files share a module name' do
        write('foo1', "module Foo1 exposing (f)\n\ndef f -> String\n  Show.show(1)\nend\n")
        write('foo_1', "module Foo1 exposing (f)\n\ndef f -> Int\n  1\nend\n")

        expect(messages).to eql ['I cannot find a `Show.show` variable']
        expect(helps).to be_empty
      end

      it 'comes with the import after the project moves' do
        write('a', "module A exposing (f)\n\ndef f(k: Kind) -> Int\n  1\nend\n")
        write('kind', kind)
        CLI::Check.diagnose(project, [])
        moved = "#{root}-moved"
        FileUtils.mv(root, moved)

        expect(CLI::Check.diagnose(Project.find(moved), []).flat_map(&:annotations).map(&:message))
          .to eql ['import Kind exposing (Kind)']
      ensure
        FileUtils.rm_rf(moved)
      end

      it 'does not repeat what the message already says' do
        write('a', <<~JADE)
          module A exposing (f)

          import Kind exposing (Kind)


          def f -> Kind
            Asset
          end
        JADE
        write('kind', kind)
        write('other', kind.sub('module Kind', 'module Other'))

        expect(messages).to match [/add `Kind\(\.\.\)`/]
        expect(helps).to be_empty
      end
    end

    it 'is quiet when everything checks' do
      write('good', good)

      expect(messages).to be_empty
    end

    it 'points at an import of a module that does not exist' do
      write('lost', <<~JADE)
        module Lost exposing (one)

        import Nope

        def one -> Int
          1
        end
      JADE

      CLI::Check.diagnose(project, []) => [diagnostic]

      expect(diagnostic.message)
        .to eql 'You are trying to import a module named `Nope` but I cannot find it'
      expect(diagnostic.primary.source.uri).to eql 'lost.jd'
      expect(diagnostic.primary.source.text.byteslice(diagnostic.primary.span))
        .to eql 'import Nope'
    end

    it 'blames the module that imports it, not the one checked' do
      write('top', "module Top exposing (..)\n\nimport Middle\n")
      write('middle', "module Middle exposing (..)\n\nimport Nope\n")

      CLI::Check.diagnose(project, ['top.jd']) => [diagnostic]

      expect(diagnostic.primary.source.uri).to eql 'middle.jd'
    end

    it 'catches a stdlib function that does not exist' do
      write('bad', invented)

      expect(messages).to include(/List\.fold_left/)
    end

    it 'checks every source when given no files' do
      write('good', good)
      write('bad', invented)

      expect(messages).to include(/List\.fold_left/)
    end

    it 'checks only what it is given' do
      write('good', good)
      write('bad', invented)

      expect(messages('lib/good.jd')).to be_empty
    end

    it 'takes a path relative to the source root as well as the project root' do
      write('bad', invented)

      expect(messages('bad.jd')).to eql messages('lib/bad.jd')
    end

    it 'refuses a path that is not there rather than checking nothing' do
      expect { messages('nope.jd') }.to raise_error(/no such file/)
    end

    it 'still checks the files around one that does not parse' do
      write('bad', invented)
      write('broken', "module Broken exposing (one)\n\ndef one -> Int\n")
      write('worse', invented.sub('module Bad', 'module Worse'))

      expect(CLI::Check.diagnose(project, []).map { it.primary.source.uri }.uniq)
        .to eql ['bad.jd', 'broken.jd', 'worse.jd']
    end

    it 'carries what it compiled past a file that does not parse' do
      write('bad', invented)
      write('broken', "module Broken exposing (one)\n\ndef one -> Int\n")
      write('good', good)

      registry, _ = CLI::Check.compile_each(project, ['bad.jd', 'broken.jd', 'good.jd'])

      expect(registry.memory.compiled.keys).to contain_exactly('Bad', 'Good')
    end

    # Both entries reach Bad, and each load reports its diagnostics.
    it 'reports a shared broken module once' do
      write('bad', invented)
      write('uses_bad', <<~JADE)
        module UsesBad exposing (go)

        import Bad


        def go -> Int
          Bad.total([1, 2])
        end
      JADE

      expect(messages.grep(/List\.fold_left/)).to have(1).item
    end
  end
end
