require 'fileutils'

require 'jade/parsing'
require 'jade/lexer'
require 'jade/ast'
require 'jade/registry'
require 'jade/frontend'
require 'jade/codegen'
require 'jade/module_loader/build'
require 'jade/module_loader/cache'
require 'jade/module_loader/dependency_resolver'
require 'jade/module_loader/dependency_graph'
require 'jade/module_loader/module_name'
require 'jade/module_loader/normalize'
require 'jade/module_loader/topological_sort'
require 'jade/diagnostics'

require 'jade/stdlib'

module Jade
  module ModuleLoader
    extend self

    def load(source_root, path, cache_dir: nil, tolerant: false, overlays: {})
      Source.load(source_root, path, overlays:)
        .then { load_(it, new_registry(source_root, overlays:), entry: true) }
        .then { Stdlib.apply(it) }
        .then { compile(it, cache_dir:, tolerant:) }
    end

    def load_import(module_name, registry)
      return registry if registry.get(module_name)&.ast

      Source
        .load_from_module_name(registry.source_root, module_name, overlays: registry.overlays)
        .then { load_(it, registry) }
    end

    def emit(registry, path: '.jade/build')
      registry
        .modules
        .each_value
        .reject { Stdlib.is_intrinsic?(it) }
        .each { write_entry(it, path) }

      registry
    end

    private

    def compile(registry, cache_dir: nil, tolerant: false)
      registry
        .modules_in_topo_order
        .reject { Stdlib.is_stdlib?(it) }
        .reduce([registry, {}]) do |(acc, digests), entry|
          case broken_dependency(entry, acc)
          in String => dependency
            [acc.update_module(blocked(entry, dependency)), digests]

          else
            compile_with_cache(entry, acc, digests, cache_dir, tolerant)
              .then { |(compiled, digest)| [acc.update_module(compiled), digests.merge(entry.name => digest)] }
          end
        end
        .first
    end

    def broken_dependency(entry, registry)
      direct_deps(entry.name, registry)
        .filter_map { registry.modules[it] }
        .find { it.diagnostics.any_errors? }
        &.name
    end

    def blocked(entry, dependency)
      Diagnostics::List
        .empty
        .error(
          "Not checked: #{dependency} failed to compile",
          source: entry.source,
          span: find_import(entry.ast, dependency).range,
        )
        .then { entry.with(diagnostics: it) }
    end

    def find_import(ast, module_name)
      case ast
      in AST::Module(body:)
        find_import(body, module_name)

      in AST::Body(expressions:)
        expressions
          .find { it in AST::ImportDeclaration(module_name: ^module_name) }
      end
    end

    def compile_with_cache(entry, registry, digests, cache_dir, tolerant)
      return [compile_one(entry, registry, tolerant:), nil] unless cache_dir

      dep_digests = direct_deps(entry.name, registry)
        .filter_map { |dep| digests[dep]&.then { [dep, it] } }
      key = Cache.compute_key(entry, dep_digests)

      Cache.read(cache_dir, entry.name, key) ||
        compile_and_write(entry, registry, cache_dir, key, dep_digests, tolerant)
    end

    def compile_and_write(entry, registry, cache_dir, key, dep_digests, tolerant)
      compile_one(entry, registry, tolerant:)
        .then { [it, it.interface_digest(dep_digests)] }
        .tap { |(compiled, digest)| Cache.write(cache_dir, entry.name, compiled, key, digest) }
    end

    def write_entry(entry, path)
      full = File.join(path, entry.path)
      FileUtils.mkdir_p(File.dirname(full))
      File.write(full, entry.generated)
    end

    def compile_one(entry, registry, tolerant: false)
      Frontend
        .run_entry(entry, registry)
        .map { Codegen.generate_entry(it, registry.update_module(it)) }
        .on_err do |(latest, errors)|
          diagnostics = errors.reduce(Diagnostics::List.empty) { |list, err| list.add(err.to_diagnostic(registry)) }

          tolerant ? Ok[latest.with(diagnostics:)] : raise(CompilationError.new(diagnostics))
        end => Ok(compiled)

      compiled
    end

    def direct_deps(module_name, registry)
      registry.dependency_graph.nodes[module_name] || []
    end

    def load_(source, registry, entry: false)
      Lexer.tokenize(source)
        .then { Parsing.parse(it, source:) }
        .on_err do |err|
          Diagnostics::List
            .empty
            .add(err.to_diagnostic(source: source))
            .then { raise CompilationError.new(it) }
        end => Ok([raw_ast, comments])

      ModuleName
        .check(raw_ast, source)
        .on_err { raise CompilationError.new(it) }

      Frontend::CommentAttacher
        .attach(raw_ast, comments, source)
        .then { Registry.entry(source.to_module_name).with(ast: it, source:, entry:) }
        .then { registry.add_module(it) }
    end

    # Stdlib content is identical across calls; loading it dominates
    # short LSP recompiles (~15ms on a tiny user file). Cache the
    # post-Stdlib.load Registry once per process and stamp the per-call
    # source_root + overlays on a copy. Invalidated only on restart —
    # acceptable since compiler code changes need a restart anyway.
    def new_registry(source_root, overlays: {})
      @stdlib_base ||= Stdlib.load(Registry.new)
      @stdlib_base.with(source_root:, overlays:)
    end
  end
end
