module Jade
  module ModuleLoader
    module DependencyResolver
      extend self

      def resolve(entry, registry)
        case entry.ast
        in AST::Module(body:)
          resolve_body(body, entry, registry)

        in AST::Body
          resolve_body(entry.ast, entry, registry)
        end
      end

      private

      def resolve_body(body, entry, registry)
         body => AST::Body(expressions:)

        expressions
          .reduce([registry, []]) do |(acc_registry, acc_imports), ast_node|
            case ast_node
            in AST::ImportDeclaration(module_name:) if stdlib?(module_name, acc_registry)
              [acc_registry, acc_imports]

            in AST::ImportDeclaration(module_name:) => import
              # TODO: [ModuleLoaderRefactor] This is more of DependencyLoader
              [
                load_import(import, entry, acc_registry),
                acc_imports + [module_name],
              ]

            else
              [acc_registry, acc_imports]
            end
          end
          .then { |registry, imports| registry.add_dependencies(entry, imports) }
      end

      def load_import(import, entry, registry)
        ModuleLoader.load_import(import.module_name, registry)
      rescue Errno::ENOENT
        Frontend::ForwardDeclaration::Error::ModuleNotFound
          .new(entry, import.range, name: import.module_name)
          .then { Diagnostics::List.empty.add(it.to_diagnostic) }
          .then { raise CompilationError.new(it) }
      end

      def stdlib?(module_name, registry)
        registry
          .get(module_name)
          .then { it && Stdlib.is_stdlib?(it) }
      end
    end
  end
end
