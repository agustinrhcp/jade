require 'spec_helper'
require 'stringio'
require 'json'
require 'tmpdir'
require 'fileutils'
require 'timeout'

require 'jade/lsp'

module Jade
  module LSP
    describe Server do
      def frame(message)
        body = JSON.generate(message)
        "Content-Length: #{body.bytesize}\r\n\r\n#{body}"
      end

      def piped(*messages)
        piped_text(messages.map { frame(it) }.join)
      end

      def piped_text(text)
        IO.pipe.then do |(input, writer)|
          writer.write(text)
          writer.close
          input
        end
      end

      def parse_frames(text)
        frames = []
        rest = text
        until rest.empty?
          rest =~ /\AContent-Length: (\d+)\r\n\r\n/m or break
          length = $1.to_i
          rest = $'
          frames << JSON.parse(rest[0, length])
          rest = rest[length..] || ''
        end
        frames
      end

      def read_frame(io)
        io
          .gets("\r\n\r\n")[/\d+/]
          .then { JSON.parse(io.read(it.to_i)) }
      end

      def silence_stderr
        original = $stderr
        $stderr = StringIO.new
        yield
      ensure
        $stderr = original
      end

      it 'reads framed JSON-RPC, dispatches, and writes a framed response' do
        input = piped(
          { jsonrpc: '2.0', id: 1, method: 'initialize', params: {} },
          { jsonrpc: '2.0', method: 'exit' },
        )
        output = StringIO.new
        Server.new(input:, output:).run

        responses = parse_frames(output.string)
        expect(responses.first['id']).to eq 1
        expect(responses.first['jsonrpc']).to eq '2.0'
        expect(responses.first['result']['capabilities']).to include('textDocumentSync')
      end

      it 'returns nil from read on EOF' do
        server = Server.new(input: piped, output: StringIO.new)
        expect { server.run }.not_to raise_error
      end

      it 'survives a handler crash and keeps processing messages' do
        # didChange with empty contentChanges crashes on `last['text']`.
        input = piped(
          { jsonrpc: '2.0', id: 1, method: 'initialize', params: {} },
          { jsonrpc: '2.0', method: 'textDocument/didChange',
            params: { 'textDocument' => { 'uri' => 'file:///nope' }, 'contentChanges' => [] } },
          { jsonrpc: '2.0', id: 2, method: 'shutdown' },
          { jsonrpc: '2.0', method: 'exit' },
        )
        output = StringIO.new

        silence_stderr { Server.new(input:, output:).run }

        ids = parse_frames(output.string).map { it['id'] }.compact
        expect(ids).to include(1, 2)
      end

      it 'skips a message that is not JSON' do
        bad = "Content-Length: 1\r\n\r\n{"
        output = StringIO.new
        input = piped_text(bad + frame({ jsonrpc: '2.0', id: 2, method: 'shutdown' }))

        silence_stderr { Server.new(input:, output:).run }

        expect(parse_frames(output.string).map { it['id'] }).to eql [2]
      end

      it 'stops at exit while the editor keeps the pipe open' do
        input, editor = IO.pipe
        editor.write(frame({ jsonrpc: '2.0', method: 'exit' }))

        expect(Thread.new { Server.new(input:, output: StringIO.new).run }.join(5)).to be_truthy
      ensure
        editor.close
      end

      describe 'edits that arrive while the server is busy' do
        let(:root) { Dir.mktmpdir('jade-lsp-server-spec') }

        after { FileUtils.rm_rf(root) }

        def edit(name, body)
          {
            jsonrpc: '2.0',
            method: 'textDocument/didChange',
            params: {
              textDocument: { uri: "file://#{root}/#{name.downcase}.jd" },
              contentChanges: [
                { text: "module #{name} exposing (n)\n\ndef n -> Int\n  #{body}\nend\n" },
              ],
            },
          }
        end

        def initialize_request
          { jsonrpc: '2.0', id: 1, method: 'initialize', params: { rootUri: "file://#{root}" } }
        end

        def symbols_request(name)
          {
            jsonrpc: '2.0',
            id: 2,
            method: 'textDocument/documentSymbol',
            params: { textDocument: { uri: "file://#{root}/#{name.downcase}.jd" } },
          }
        end

        def published(*messages)
          output = StringIO.new

          Server
            .new(
              input: piped(
                initialize_request,
                *messages,
              ),
              output:,
            )
            .run

          parse_frames(output.string)
            .filter_map { it['params'] }
            .map { [File.basename(it['uri']), it['diagnostics'].size] }
        end

        it 'checks only the newest edit to a file' do
          expect(published(edit('Leaf', '"a"'), edit('Leaf', '"b"'), edit('Leaf', '1')))
            .to eql [['leaf.jd', 0]]
        end

        it 'checks an edit while the editor stays quiet' do
          input, editor = IO.pipe
          replies, output = IO.pipe
          server = Thread.new { Server.new(input:, output:).run }

          editor.write(
            frame(initialize_request),
            frame(edit('Leaf', '"a"')),
          )

          Timeout.timeout(5) { Array.new(2) { read_frame(replies) } } => [_, checked]
          expect(checked['params']['diagnostics']).to have(1).item
        ensure
          editor.close
          server.join
        end

        it 'checks an edit followed by one to another file' do
          expect(published(edit('Leaf', '"a"'), edit('Other', '1')))
            .to eql [['leaf.jd', 1], ['leaf.jd', 1], ['other.jd', 0]]
        end

        it 'checks an edit before answering a request that follows it' do
          expect(published(edit('Leaf', '"a"'), symbols_request('Leaf'), edit('Leaf', '1')))
            .to eql [['leaf.jd', 1], ['leaf.jd', 0]]
        end
      end
    end
  end
end
