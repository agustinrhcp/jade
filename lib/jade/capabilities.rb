require 'set'

require 'jade/symbol'
require 'jade/capabilities/atom'
require 'jade/capabilities/dictionary'
require 'jade/capabilities/graph'
require 'jade/capabilities/reach'
require 'jade/frontend/usage_analysis/reference_index'

module Jade
  # Which effect atoms — ports and effectful intrinsics — each function can
  # reach through the call graph.
  #
  # Runs over the whole registry rather than per module, because effects
  # propagate upward: editing a leaf changes its callers' reach without
  # touching their source, so a per-module answer would go stale.
  #
  # Naming a function is enough to be charged for it, which is why
  # `:as_value` propagates as well as `:called`. `List.map(xs, insert)`
  # charges the caller and not `List.map` — that is what lets higher-order
  # code work without effect polymorphism in the type system, and it
  # attributes the effect to the module whose source summons it.
  module Capabilities
    extend self

    def analyze(registry)
      Graph
        .from_registry(registry)
        .then { |graph| graph.nodes.to_h { |key, _| [key, graph.reach(key)] } }
    end

    # An atom is its own reach: it never appears as a graph node, since it
    # has no Jade body to walk.
    def for(registry, symbol)
      case Atom.from_symbol(symbol)
      in Atom => atom then Reach[{ atom => [] }, true]
      in nil then Graph.from_registry(registry).reach(key_for(symbol))
      end
    end

    def atoms(registry)
      registry
        .modules
        .each_value
        .flat_map { it.defined_values.each_value.filter_map { |sym| Atom.from_symbol(sym) } }
        .sort_by(&:to_s)
    end

    def contributions(key, registry)
      return [] unless key.first.is_a?(String)

      case resolve(key, registry)
      in Symbol::InteropFunction => port
        [[:atom, Atom.from_symbol(port)], *Dictionary.codecs(port, registry)]

      in Symbol::StdlibFunction => sym
        Atom.from_symbol(sym).then { it ? [[:atom, it]] : [] }

      in Symbol::Function
        [[:edge, key]]

      in nil
        [[:unknown, key]]

      else
        []
      end
    end

    def key_for(symbol)
      Frontend::UsageAnalysis::ReferenceIndex.key_for(symbol)
    end

    private

    def resolve(key, registry)
      registry
        .get(key.first)
        &.defined_values
        &.[](key.last)
    end
  end
end
