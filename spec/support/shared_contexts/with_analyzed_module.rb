require 'jade/symbol'
require 'jade/frontend'
require 'jade/parsing'
require 'jade/lexer'
require 'jade/ast'
require 'jade/capabilities'

module Jade
  RSpec.shared_context 'with an analyzed module' do
    let(:source) { Source.new(uri: 'test', text:) }

    let(:run) do
      Lexer
        .tokenize(source)
        .then { Parsing.parse(it, source:) }
        .and_then do |(ast, _)|
          registry, current_entry = Frontend.entry_with_basics(ast)
          Frontend
            .run_entry(current_entry.with(source:), registry)
            .map { registry.update_module(it) }
        end
    end

    let(:registry) { run => Ok(registry); registry }
    subject(:reach) { Capabilities.analyze(registry) }

    def names_of(name)
      reach.fetch(['M', name]).names
    end

    def path_of(name)
      reach
        .fetch(['M', name])
        .atoms
        .values
        .first
        .map { it.join('.') }
    end
  end
end
