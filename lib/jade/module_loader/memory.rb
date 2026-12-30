module Jade
  module ModuleLoader
    Memory = Data.define(:parsed, :compiled) do
      def self.empty
        new(parsed: {}, compiled: {})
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

      def compiled_entries
        compiled
          .values
          .map { |(_, entry, _)| entry }
      end

      def remember_parsed(entry)
        with(parsed: parsed.merge(entry.name => entry))
      end

      def remember_compiled(entry, key:, digest:)
        with(compiled: compiled.merge(entry.name => [key, entry, digest]))
      end
    end
  end
end
