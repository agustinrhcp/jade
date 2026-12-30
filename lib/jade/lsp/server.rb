require 'json'

module Jade
  module LSP
    class Server
      def initialize(input: $stdin, output: $stdout)
        @input = input
        @output = output
        @input.binmode
        @output.binmode
        @output.sync = true
      end

      def run
        state = State.empty
        message = read_message

        while message
          waiting = edit?(message) && @input.wait_readable(0) && read_message

          unless waiting && replaced_by?(message, waiting)
            state, outbound = safe_dispatch(state, message)
            outbound.each { write_message(it) }
          end

          break if message['method'] == 'exit'

          message = waiting || read_message
        end
      end

      private

      def replaced_by?(edit, waiting)
        edit?(waiting) && uri(edit) == uri(waiting)
      end

      def edit?(message)
        message['method'] == 'textDocument/didChange'
      end

      def uri(message)
        message.dig('params', 'textDocument', 'uri')
      end

      def safe_dispatch(state, message)
        Handlers.dispatch(state, message)
      rescue StandardError => e
        $stderr.puts "[jade-lsp] handler crash: #{e.class}: #{e.message}"
        $stderr.puts e.backtrace.first(20).join("\n")
        [state, []]
      end

      def read_message
        headers = read_headers or return nil
        length = headers['Content-Length'].to_i
        JSON.parse(@input.read(length))
      rescue JSON::ParserError => e
        $stderr.puts "[jade-lsp] bad json: #{e.message}"
        read_message
      end

      def read_headers
        headers = {}
        while (line = @input.gets("\r\n"))
          stripped = line.chomp("\r\n")
          return headers if stripped.empty?

          k, _, v = stripped.partition(': ')
          headers[k] = v
        end
        nil
      end

      def write_message(message)
        body = JSON.generate(message)
        @output.write("Content-Length: #{body.bytesize}\r\n\r\n#{body}")
      end
    end
  end
end
