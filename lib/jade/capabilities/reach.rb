module Jade
  module Capabilities
    # `atoms` maps each reachable atom to the shortest path of intermediate
    # functions leading to it, which is what makes a reported effect
    # actionable rather than a puzzle. `complete` is false when a reference
    # along the way could not be resolved: the set is then a lower bound,
    # and no caller may read it as the whole story.
    Reach = Data.define(:atoms, :complete) do
      def self.pure
        new(atoms: {}, complete: true)
      end

      def pure?
        atoms.empty? && complete
      end

      def names
        atoms.keys.map(&:to_s).sort
      end

      def capabilities
        atoms.keys.flat_map(&:capabilities).uniq.sort
      end

      def nearest(capability)
        atoms
          .select { |atom, _| atom.capabilities.include?(capability) }
          .min_by { |_, path| path.size }
      end

      def extend_with(found)
        with(
          atoms: found
            .select { |kind, _, _| kind == :atom }
            .reverse
            .to_h { |_, atom, path| [atom, path] }
            .merge(atoms),
          complete: complete && found.none? { |kind, _, _| kind == :unknown },
        )
      end
    end
  end
end
