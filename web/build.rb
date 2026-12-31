# Compiles web/examples/*.jd and injects everything index.html shows of them:
# both columns of the diptych, the sources the toys print, and the toys' data,
# which comes from checking and running the examples. Run it after touching an
# example, or after the compiler changes:
#
#   ruby web/build.rb
#
# Exits non-zero if anything fails to compile, so CI can assert the page is not
# stale:
#
#   ruby web/build.rb && git diff --exit-code web/index.html

require 'fileutils'
require 'json'

WEB = __dir__
JADE_LIB = ENV.fetch('JADE_LIB', File.expand_path('../lib', WEB))

$LOAD_PATH.unshift(JADE_LIB)
require 'jade'
require 'jade/tasks'
require 'jade/diagnostics/renderer'

module Blade
  Dry = Class.new(StandardError)

  class << self
    attr_accessor :water, :attempts

    def cut(grams)
      self.attempts += 1
      water or raise Dry, 'no water'
      grams / 2
    end
  end
end

require_relative 'examples/saw'

EXAMPLES = %w[steps polishing stones].freeze
SNIPPETS = %w[carving.jd saw.rb].freeze

STATES = %i[right wrong missing].freeze

FIELDS = {
  'name' => { right: 'River', wrong: 42 },
  'grams' => { right: 120, wrong: '120' },
  'origin' => { right: 'Hotan', wrong: true },
}.freeze

CALLS = {
  'Carving::Internal.halve' => -> { Carving::Internal.halve(it) },
  'Carving.halve' => -> { Carving.halve(it) },
  'Carving.halve!' => -> { Carving.halve!(it) },
}.freeze

PREAMBLE = /\A(?:\$LOAD_PATH.*|require .*|require_relative .*|\s*)*\n(?=module )/

def example(file)
  File.read("#{WEB}/examples/#{file}")
end

def load_module(name, source)
  uri = "#{name}.jd"

  Jade::ModuleLoader
    .load("#{WEB}/examples", uri, overlays: { uri => source }, tolerant: true)
    .modules.values
    .reject { Jade::Stdlib.is_stdlib?(it) }
    .last
end

def errors(mod)
  mod.diagnostics.items.select { it.severity == :error }
end

def compile(name)
  mod = load_module(name, example("#{name}.jd"))

  unless errors(mod).empty?
    warn "#{name}.jd failed to compile:"
    errors(mod).each { warn "  #{it.message}" }
    exit 1
  end

  mod.diagnostics.items.each { warn "#{name}.jd: #{it.severity} #{it.message}" }
  mod.generated.sub(PREAMBLE, '')
end

def render_errors(name, source)
  mod = load_module(name, source)
  abort "#{name}.jd was expected not to compile:\n#{source}" if errors(mod).empty?

  Jade::Diagnostics::Renderer
    .new(colors: false)
    .render_all(mod.diagnostics)
    .strip
end

def escape(text)
  text
    .gsub('&', '&amp;')
    .gsub('<', '&lt;')
    .gsub('>', '&gt;')
end

def inject(html, tag, attr, slot, body)
  pattern = /(<#{tag}[^>]*#{attr}="#{Regexp.escape(slot)}"[^>]*>).*?(<\/#{tag}>)/m

  unless html.match?(pattern)
    warn "no #{tag} slot #{attr}=\"#{slot}\" in index.html"
    exit 1
  end

  html.sub(pattern) { "#{$1}#{body}#{$2}" }
end

def inject_text(html, tag, attr, slot, text)
  inject(html, tag, attr, slot, escape(text.strip))
end

def inject_json(html, slot, value)
  inject(html, 'script', 'data-toy', slot, JSON.pretty_generate(value).gsub('</', '<\/'))
end

def cases_toy
  source = example('blanks.jd')
  branches = source.lines.grep(/^ +in /).to_h { [it[/in (\w+)/, 1], it] }
  abort 'blanks.jd has no branches to take out' if branches.empty?

  results = (1...branches.size)
    .flat_map { branches.keys.combination(it).to_a }
    .to_h do |gone|
      kept = without(source, branches.values_at(*gone))
      [gone.join(','), render_errors('blanks', kept)]
    end

  { source:, branches:, results: { '' => face_method, **results } }
end

def without(source, lines)
  source.lines.reject { lines.include?(it) }.join
end

def face_method
  compile('blanks')[/^    def face.*?^    end$/m].gsub(/^    /, '')
end

def capture
  case yield
  in Jade::Task then { state: 'marked' }
  in ['err', _] => value then { state: 'err', value: value.inspect }
  in value then { state: 'ok', value: value.inspect }
  end
rescue Jade::Interop::DecodeError, Jade::Interop::TaskError => e
  { state: 'raised', error: e.class.name, message: e.message }
end

def edge_toy
  results = STATES
    .repeated_permutation(FIELDS.size)
    .to_h { |states| [states.join(','), carve(FIELDS.keys.zip(states).to_h)] }

  tags = FIELDS.transform_values { |values| values.transform_values(&:inspect) }
  { source: example('stones.jd'), tags:, results: }
end

def carve(states)
  stone = states
    .reject { |_, state| state == :missing }
    .to_h { |name, state| [name, FIELDS[name][state]] }

  { call: "Stones.carve(#{stone.inspect})", **capture { Stones.carve(stone) } }
end

def effects_toy
  { on: true, off: false }.transform_values do |water|
    CALLS.to_h { |name, call| [name, halve(name, call, water)] }
  end
end

def halve(name, call, water)
  Blade.water = water
  Blade.attempts = 0
  result = capture { call.call(120) }

  expected = result[:state] == 'marked' ? 0 : 1
  abort "#{name} used the saw #{Blade.attempts} times" unless Blade.attempts == expected

  result
end

Jade.setup { it.source_root = "#{WEB}/examples" }
%w[stones carving].each { Jade.require(it) }

index = File.read("#{WEB}/index.html")

EXAMPLES.each do |name|
  index = inject_text(index, 'textarea', 'data-src', name, example("#{name}.jd"))
  index = inject_text(index, 'pre', 'data-gen', "#{name}.rb", compile(name))
end

SNIPPETS.each { index = inject_text(index, 'pre', 'data-file', it, example(it)) }

{ 'cases' => cases_toy, 'edge' => edge_toy, 'effects' => effects_toy }
  .each { |name, toy| index = inject_json(index, name, toy) }

File.write("#{WEB}/index.html", index)
puts "built index.html with jade at #{JADE_LIB}"
