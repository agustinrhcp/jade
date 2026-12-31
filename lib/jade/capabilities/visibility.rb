require 'jade/module_loader/topological_sort'

module Jade
  module Capabilities
    module Visibility
      extend self

      def by_module(registry)
        stdlib = registry
          .modules
          .each_value
          .select { Stdlib.is_stdlib?(it) }
          .to_set(&:name)

        ModuleLoader::TopologicalSort
          .sort(registry.dependency_graph)
          .reduce({}) do |acc, name|
            registry
              .dependency_graph
              .nodes[name]
              .reduce(stdlib | [name]) { |seen, dependency| seen | acc.fetch(dependency, []) }
              .then { acc.merge(name => it) }
          end
          .then do |graphed|
            registry.modules.to_h { |name, _| [name, graphed.fetch(name, stdlib | [name])] }
          end
      end
    end
  end
end
