module Jade
  module Capabilities
    # `capabilities` are the names an atom is permitted and diffed under.
    # An untagged port falls back to its own qualified name rather than to
    # nothing, which keeps the port -> capability map total: tagging is
    # then purely a matter of reading well, and can never change what the
    # analysis catches.
    Atom = Data.define(:kind, :module_name, :name, :host, :capabilities) do
      def self.from_symbol(symbol)
        case symbol
        in Symbol::InteropFunction(module_name:, name:, interop_module_name:, capabilities:)
          new(:port, module_name, name, interop_module_name, [])
            .then { it.with(capabilities: capabilities.empty? ? [it.to_s] : capabilities) }

        in Symbol::StdlibFunction(module_name:, name:, effect: String => effect)
          new(:intrinsic, module_name, name, nil, [effect])

        else
          nil
        end
      end

      def to_s
        case kind
        in :port then "#{host}.#{name}"
        in :intrinsic then "#{module_name}.#{name}"
        end
      end
    end
  end
end
