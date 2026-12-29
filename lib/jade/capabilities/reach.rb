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

      def path_to(atom)
        atoms[atom]
      end
    end
  end
end
