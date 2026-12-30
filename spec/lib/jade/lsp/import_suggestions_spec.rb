require 'spec_helper'
require 'tmpdir'
require 'fileutils'

require 'jade/lsp'

module Jade
  module LSP
    describe ImportSuggestions do
      let(:root) { Dir.mktmpdir('jade-import-suggestions-spec') }

      before do
        write('domain/kind', <<~JADE)
          module Domain.Kind exposing (Kind(..), label)


          type Kind
            = Asset
            | Debt


          def label(kind: Kind) -> String
            "kind"
          end
        JADE
      end

      after { FileUtils.rm_rf(root) }

      def write(path, text)
        File
          .join(root, "#{path}.jd")
          .tap { FileUtils.mkdir_p(File.dirname(it)) }
          .then { File.write(it, text) }
      end

      def uri
        "file://#{root}/use.jd"
      end

      def opened(text)
        write('use', text)

        [
          ['initialize', { 'rootUri' => "file://#{root}" }],
          ['textDocument/didOpen', { 'textDocument' => { 'uri' => uri, 'text' => text } }],
        ]
          .reduce(State.empty) do |state, (method, params)|
            Handlers.dispatch(state, { 'method' => method, 'id' => 1, 'params' => params }).first
          end
      end

      def edited(state, text)
        Handlers.dispatch(state, {
          'method' => 'textDocument/didChange',
          'params' => {
            'textDocument' => { 'uri' => uri },
            'contentChanges' => [{ 'text' => text }],
          },
        })
      end

      def errors(state, text)
        edited(state, text) => [_, outbound]

        outbound
          .find { it[:params][:uri] == uri }
          .then { it[:params][:diagnostics].map { |diagnostic| diagnostic[:message] } }
      end

      def actions(state, text, at)
        text[0...text.index(at)]
          .lines
          .then { { 'line' => it.size - 1, 'character' => it.last.bytesize } }
          .then { { 'textDocument' => { 'uri' => uri }, 'range' => { 'start' => it, 'end' => it } } }
          .then { { 'method' => 'textDocument/codeAction', 'id' => 2, 'params' => it } }
          .then { Handlers.dispatch(state, it) } => [_, [{ result: }]]

        result
      end

      def suggested(text, at:)
        state = opened(text)

        actions(state, text, at)
          .map { [it[:title], applied(text, it)] }
          .each do |(_, result)|
            expect(errors(state, result)).not_to include(*errors(state, text))
          end
          .to_h
      end

      def applied(text, action)
        action.dig(:edit, :changes, uri) => [{ range: { start: { line:, character: } }, newText: }]

        text
          .lines
          .then { [*it.take(line), inserted(it[line], character, newText), *it.drop(line + 1)] }
          .join
      end

      def inserted(line, offset, text)
        line.byteslice(0, offset) + text + line.byteslice(offset..)
      end

      def use(imports, signature, body)
        "module Use exposing (go)\n\n#{imports}\n\n#{signature}\n  #{body}\nend\n"
      end

      it 'shows the import in the error' do
        text = use("import Show\n", 'def go(kind: Kind) -> Int', '1')

        expect(errors(opened(text), text))
          .to eql ["Type `Kind` is not defined\nhelp: import Domain.Kind exposing (Kind)"]
      end

      it 'imports a type' do
        text = use("import Show\n", 'def go(kind: Kind) -> Int', '1')

        expect(suggested(text, at: 'Kind)')).to eql(
          'import Domain.Kind exposing (Kind)' =>
            text.sub('import Show', "import Show\nimport Domain.Kind exposing (Kind)"),
        )
      end

      it 'puts the first import under the module header' do
        text = "module Use exposing (go)\n\ndef go(kind: Kind) -> Int\n  1\nend\n"

        expect(suggested(text, at: 'Kind)').values).to eql [<<~JADE]
          module Use exposing (go)

          import Domain.Kind exposing (Kind)


          def go(kind: Kind) -> Int
            1
          end
        JADE
      end

      it 'finds the end of a header that lists constructors over several lines' do
        text = <<~JADE
          module Use exposing (
            Own(..),
            go,
          )


          type Own
            = Own


          def go(kind: Kind) -> Int
            1
          end
        JADE

        expect(suggested(text, at: 'Kind)').values.first)
          .to start_with("module Use exposing (\n  Own(..),\n  go,\n)\n\nimport Domain.Kind")
      end

      it 'imports the type a constructor belongs to' do
        text = use("import Show\n", 'def go -> Int', 'Asset')

        expect(suggested(text, at: 'Asset').keys)
          .to eql ['import Domain.Kind exposing (Kind(..))']
      end

      it 'imports a function' do
        text = use("import Show\n", 'def go -> String', 'label(1)')

        expect(suggested(text, at: 'label').keys)
          .to eql ['import Domain.Kind exposing (label)']
      end

      it 'imports the module a qualified name starts with' do
        text = use("import Encode\n", 'def go -> String', 'Show.show(1)')

        expect(suggested(text, at: 'Show.show').keys).to eql ['import Show']
      end

      it 'names the module after the last part of its path' do
        text = use("import Show\n", 'def go -> String', 'Kind.label(1)')

        expect(suggested(text, at: 'Kind.label').keys)
          .to eql ['import Domain.Kind as Kind']
      end

      it 'names the module after several parts of its path' do
        text = use("import Show\n", 'def go -> String', 'DomainKind.label(1)')

        expect(suggested(text, at: 'DomainKind.label').keys)
          .to eql ['import Domain.Kind as DomainKind']
      end

      it 'adds an exposing list to an import that has none' do
        text = use("import Domain.Kind as Kind\n", 'def go(kind: Kind) -> Int', '1')

        expect(suggested(text, at: 'Kind)')).to eql(
          'add Kind to import Domain.Kind' =>
            text.sub('as Kind', 'as Kind exposing (Kind)'),
        )
      end

      it 'adds to the exposing list an import already has' do
        text = use("import Domain.Kind exposing (Kind(..))\n", 'def go -> String', 'label(Asset)')

        expect(suggested(text, at: 'label')).to eql(
          'add label to import Domain.Kind' =>
            text.sub('(Kind(..))', '(label, Kind(..))'),
        )
      end

      it 'opens up a type whose constructors were not imported' do
        text = use("import Domain.Kind exposing (Kind)\n", 'def go -> Kind', 'Asset')

        expect(suggested(text, at: 'Asset')).to eql(
          'add Kind(..) to import Domain.Kind' => text.sub('(Kind)', '(Kind(..))'),
        )
      end

      it 'gives a name to an import that has none' do
        text = use("import Domain.Kind exposing (Kind)\n", 'def go(k: Kind) -> String', 'Kind.label(k)')

        expect(suggested(text, at: 'Kind.label')).to eql(
          'add as Kind to import Domain.Kind' =>
            text.sub('Domain.Kind', 'Domain.Kind as Kind'),
        )
      end

      it 'does not take a name another import has' do
        write('other/kind', "module Other.Kind exposing (n)\n\ndef n -> Int\n  1\nend\n")
        text = use("import Other.Kind as Kind\n", 'def go -> String', 'Kind.label(1)')

        expect(suggested(text, at: 'Kind.label')).to be_empty
      end

      describe 'a module that leads back to this one' do
        let(:valid)   { use("import Show\n", 'def go -> Int', '1') }
        let(:missing) { valid.sub('def go', 'def go(extra: Extra)') }
        let(:back)    { "module Back exposing (Extra(..))\n\n\ntype Extra\n  = Extra\n" }
        let(:cyclic)  { back.sub("\n\n\n", "\n\nimport Use\n\n\n") }

        def offered_after(state)
          edited(state, missing) => [changed, _]
          actions(changed, missing, 'Extra)').map { it[:title] }
        end

        it 'is offered while it does not' do
          write('back', back)
          expect(offered_after(opened(valid))).to eql ['import Back exposing (Extra)']
        end

        it 'is left out' do
          write('back', cyclic)
          expect(offered_after(opened(valid))).to be_empty
        end

        it 'is left out when it starts to after this one breaks' do
          write('back', back)
          edited(opened(valid), missing) => [broken, _]
          write('back', cyclic)

          Handlers.dispatch(broken, {
            'method' => 'textDocument/didOpen',
            'params' => { 'textDocument' => { 'uri' => "file://#{root}/back.jd", 'text' => cyclic } },
          }) => [state, _]

          expect(offered_after(state)).to be_empty
        end
      end

      it 'leaves out a module whose file is gone' do
        text = use("import Show\n", 'def go(kind: Kind) -> Int', '1')
        state = opened(text)
        FileUtils.rm(File.join(root, 'domain/kind.jd'))

        expect(actions(state, text, 'Kind)')).to be_empty
      end

      it 'offers project modules before the stdlib' do
        write('zed', "module Zed exposing (show)\n\ndef show(n: Int) -> String\n  \"n\"\nend\n")
        text = use("import Encode\n", 'def go -> String', 'show(1)')

        expect(suggested(text, at: 'show(1)').keys)
          .to eql ['import Zed exposing (show)', 'import Show exposing (show)']
      end

      it 'suggests nothing for a name the module does not expose' do
        text = use("import Show\n", 'def go -> String', 'Kind.nope(1)')

        expect(suggested(text, at: 'Kind.nope')).to be_empty
      end

      it 'does not take a type for a constructor' do
        write('domain/point', "module Domain.Point exposing (Point)\n\n\ntype Point\n  = Hidden\n")
        text = use("import Show\n", 'def go -> Int', 'Point.Point')

        expect(suggested(text, at: 'Point.Point')).to be_empty
      end

      it 'does not rename an import whose full name is in use' do
        text = use(
          "import Domain.Kind\n",
          'def go(k: Domain.Kind.Kind) -> String',
          'Kind.label(k)',
        )

        expect(suggested(text, at: 'Kind.label')).to be_empty
      end

      it 'offers one edit when a selection covers two constructors of a type' do
        text = use("import Show\n", 'def go -> List(Int)', '[Asset, Debt]')
        state = opened(text)
        line = text.lines.index { it.include?('Asset') }

        Handlers.dispatch(state, {
          'method' => 'textDocument/codeAction',
          'id' => 2,
          'params' => {
            'textDocument' => { 'uri' => uri },
            'range' => {
              'start' => { 'line' => line, 'character' => 0 },
              'end' => { 'line' => line, 'character' => 15 },
            },
          },
        }) => [_, [{ result: }]]

        expect(result).to match [
          a_hash_including(title: 'import Domain.Kind exposing (Kind(..))', kind: 'quickfix'),
        ]
      end

      it 'answers in a file with no module header' do
        text = "def go(kind: Kind) -> Int\n  1\nend\n"

        expect(actions(opened(text), text, 'Kind)')).to eql []
      end

      [
        "module Use exposing (\n  go, # 1) gó\n)",
        "module Use exposing (\n  # the entry (main\n  go,\n)",
        "module Use # hí\n  exposing (go)",
        'module Use exposing (go) # (hí',
      ].each do |header|
        it "puts the first import after the header #{header.inspect}" do
          text = "#{header}\n\ndef go(kind: Kind) -> Int\n  1\nend\n"

          expect(suggested(text, at: 'Kind)').values)
            .to eql [text.sub(header, "#{header}\n\nimport Domain.Kind exposing (Kind)\n")]
        end
      end

      it 'puts an import after the last one and what it exposes' do
        imports = "# shows (things\nimport Encode exposing (\n  Encodable, # )\n) # hí\n"
        text = use(imports, 'def go(kind: Kind) -> Int', '1')

        expect(suggested(text, at: 'Kind)').values)
          .to eql [text.sub("# hí\n", "# hí\nimport Domain.Kind exposing (Kind)\n")]
      end

      it 'leaves out a module that only passes the name on' do
        write('pass', "module Pass exposing (..)\n\nimport Domain.Kind exposing (Kind)\n")
        text = use("import Show\n", 'def go(kind: Kind) -> Int', '1')

        expect(suggested(text, at: 'Kind)').keys)
          .to eql ['import Domain.Kind exposing (Kind)']
      end

      it 'suggests nothing away from the error' do
        text = use("import Show\n", 'def go(kind: Kind) -> Int', '1')

        expect(suggested(text, at: 'exposing')).to be_empty
      end

      it 'suggests nothing for text that has not been checked' do
        text = use("import Show\n", 'def go(kind: Kind) -> Int', '1')
        broken = text.sub("end\n", '')

        edited(opened(text), broken) => [state, _]

        expect(actions(state, broken, 'Kind)')).to be_empty
      end
    end
  end
end
