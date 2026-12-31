module Jade
  module ModuleLoader
    Memory = Data.define(:parsed, :compiled, :calls, :uses) do
      def self.empty
        new(parsed: {}, compiled: {}, calls: {}, uses: {})
      end

      def find_parsed(source)
        parsed[source.to_module_name]
          &.then { it if it.source == source }
      end

      def find_compiled(name, key)
        case compiled[name]
        in [^key, entry, digest] then [entry, digest]
        else nil
        end
      end

      def find_calls(entry)
        case calls[entry.name]
        in [known, nodes] if known.equal?(entry) then nodes
        else nil
        end
      end

      def find_uses(name, visible)
        case uses[name]
        in [known, errors] if same?(known, visible) then errors
        else nil
        end
      end

      def remember_parsed(entry)
        with(parsed: parsed.merge(entry.name => entry))
      end

      def remember_compiled(entry, key:, digest:)
        with(compiled: compiled.merge(entry.name => [key, entry, digest]))
      end

      def remember_calls(entry, nodes)
        with(calls: calls.merge(entry.name => [entry, nodes]))
      end

      def remember_uses(name, visible, errors)
        with(uses: uses.merge(name => [visible, errors]))
      end

      private

      def same?(known, visible)
        known.size == visible.size &&
          known.zip(visible).all? { |before, now| before.equal?(now) }
      end
    end
  end
end
