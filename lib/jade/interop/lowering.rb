require 'jade/interop/lowering/error'

module Jade
  module Interop
    module Lowering
      extend self

      # Walks a port's return type and returns the kinds of types that
      # can never have a Decodable instance: function types. Bare type
      # variables are permitted at top-level arms (PortResolution turns
      # them into late-bound Dict markers) and rejected at nested
      # positions (PortResolution's compound-var check fires).
      def validate(symbol, registry, entry, visiting = [])
        case symbol
        in Symbol::Variable
          []

        in Symbol::Function(name:)
          [FunctionError.new(name)]

        in Symbol::FunctionType
          [FunctionError.new('inline function type')]

        in Symbol::TypeApplication(constructor:, args:)
          validate(constructor, registry, entry, visiting) +
            args.flat_map { validate(it, registry, entry, visiting) }

        in Symbol::RecordType(fields:)
          fields.values.flat_map { validate(it, registry, entry, visiting) }

        in Symbol::Struct(record_type:)
          validate(record_type, registry, entry, visiting)

        in Symbol::TypeRef if visiting.include?(symbol)
          []

        in Symbol::TypeRef
          lookup_type(symbol, registry, entry)
            &.then { validate(it, registry, entry, [*visiting, symbol]) } || []

        # An alias is its body here as everywhere else, so a function type
        # behind one is still a function type that cannot be lowered.
        in Symbol::Alias(body:)
          body ? validate(body, registry, entry, visiting) : []

        else
          []
        end
      end

      private

      def lookup_type(ref, registry, entry)
        if ref.module_name == entry.name
          entry.lookup_type(ref.name)
        else
          registry.lookup(ref)
        end
      end
    end
  end
end
