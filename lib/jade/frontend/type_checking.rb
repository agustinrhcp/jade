require 'jade/frontend/type_checking/cascade'
require 'jade/frontend/type_checking/canonicalize'
require 'jade/frontend/type_checking/constraints'
require 'jade/frontend/type_checking/definition'
require 'jade/frontend/type_checking/env'
require 'jade/frontend/type_checking/error'
require 'jade/frontend/type_checking/expected'
require 'jade/frontend/type_checking/ignored_value_checks'
require 'jade/frontend/type_checking/inference'
require 'jade/frontend/type_checking/loader'
require 'jade/frontend/type_checking/narrowing'
require 'jade/frontend/type_checking/pattern_checks'
require 'jade/frontend/type_checking/port_resolution'
require 'jade/frontend/type_checking/requirements'
require 'jade/frontend/type_checking/result'
require 'jade/frontend/type_checking/state'
require 'jade/frontend/type_checking/substitution'
require 'jade/frontend/type_checking/unification'

require 'jade/frontend/type_checking/generalizer'

module Jade
  module Frontend
    module TypeChecking
      extend Inference::Helpers
      extend self

      def check(entry, registry)
        Loader
          .load(entry, registry)
          .then { collect_constraints(entry, registry, it) }
          .then { check_node(entry.ast, registry, State.init(it), Expected.infer(it.fresh)) }
          .then { |state, _| Requirements.reconcile(entry, registry, state) }
          .then { |amended, state| complete(amended, deferred_checks(state), registry) }
          .and_then { PortResolution.resolve(it, registry) }
      end

      def deferred_checks(state)
        state
          .then { PatternChecks.run(it) }
          .then { IgnoredValueChecks.run(it) }
      end

      def complete(entry, state, registry)
        finalize(state, registry)
          .map { Canonicalize.run(entry.ast, it, registry) }
          .map { it.canonicalize_node_types }
          .map { entry.with(env: it) }
      end

      # A collecting pass walks declarations in source order, so a call to a
      # function declared later sees it before its constraints are known and
      # collects nothing. Each repeat carries them one caller further back, so
      # a chain of forward references needs as many rounds as it is long.
      def collect_constraints(entry, registry, env, rounds = declaration_count(entry))
        return env if rounds.zero?

        collect_round(entry, registry, env)
          .then do |collected|
            next env if same_constraints?(collected, env)

            collect_constraints(entry, registry, collected, rounds - 1)
          end
      end

      def collect_round(entry, registry, env)
        State
          .init(env, skip_constraints: true)
          .then { check_node(entry.ast, registry, it, Expected.infer(env.fresh)) }
          .then { Generalizer.generalize(it.first.env) }
      end

      def same_constraints?(one, other)
        constraint_fingerprint(one) == constraint_fingerprint(other)
      end

      def constraint_fingerprint(env)
        env
          .bindings
          .map { |name, binding| [name, binding.constraints.map { [it.interface, it.type.to_s] }.sort] }
          .sort
      end

      def declaration_count(entry)
        case entry.ast
        in AST::Module(body: AST::Body(expressions:)) then expressions
        in AST::Body(expressions:) then expressions
        else []
        end
          .count { it.is_a?(AST::FunctionDeclaration) }
          .then { it + 1 }
      end

      def finalize(state, registry)
        state.env => { bindings:, entry_name: }

        errors = bindings
          .select do |k,v|
            # filter locals
            b_entry_name = k.split('.')[0..-2].join(',')
            b_entry_name == entry_name
          end
          .reject { |k, _| interface_function?(k, registry) }
          .reject { |k, _| interop_function?(k, registry) }
          .values
          .flat_map(&:constraints)
          .flat_map { Constraints.solve_at_finalize(it, registry, entry_name) }

        # TODO: impl declarations need their own finalization pass here.
        # Unresolved constraints from impl function bodies (e.g. Eq(a) from
        # `one.id == other.id` inside `impl Eq for Pepe(a)`) should be promoted
        # to impl-level requirements — making the impl an ImplementationTemplate
        # with those constraints — rather than being dropped silently.

        state
          .with(errors: Cascade.prune(state.errors + errors))
          .to_result
      end

      def interface_function?(qname, registry)
        *module_parts, name = qname.split('.')
        Symbol
          .value_ref(module_parts.join('.'), name)
          .then { registry.lookup(it) }
          .is_a?(Symbol::InterfaceFunction)
      end

      # Polymorphic-port constraints represent caller requirements
      # (resolved at each call site), not body obligations to verify here.
      def interop_function?(qname, registry)
        *module_parts, name = qname.split('.')
        Symbol
          .value_ref(module_parts.join('.'), name)
          .then { registry.lookup(it) }
          .is_a?(Symbol::InteropFunction)
      end

      def check_node(node, registry, state, expected_type)
        case node
        in AST::Body then Inference::Body
        in AST::CaseOf then Inference::CaseOf
        in AST::ConstructorReference then Inference::ConstructorReference
        in AST::FunctionCall then Inference::FunctionCall
        in AST::FunctionDeclaration then Inference::FunctionDeclaration
        in AST::Grouping then Inference::Grouping
        in AST::IfThenElse then Inference::IfThenElse
        in AST::Implementation then Inference::Implementation
        in AST::ImportDeclaration then Inference::ImportDeclaration
        in AST::InteropImportDeclaration then Inference::InteropImportDeclaration
        in AST::Lambda then Inference::Lambda
        in AST::List then Inference::List
        in AST::Literal | AST::CharLiteral then Inference::Literal
        in AST::Module then Inference::Module
        in AST::QualifiedAccess then Inference::QualifiedAccess
        in AST::RecordAccess then Inference::RecordAccess
        in AST::StructDeclaration then Inference::StructDeclaration
        in AST::TypeAliasDeclaration then Inference::TypeAliasDeclaration
        in AST::InterfaceDeclaration then Inference::InterfaceDeclaration
        in AST::RecordField then Inference::RecordField
        in AST::RecordLiteral then Inference::RecordLiteral
        in AST::RecordUpdate then Inference::RecordUpdate
        in AST::TypeDeclaration then Inference::TypeDeclaration
        in AST::Assign then Inference::Assign
        in AST::VariableReference then Inference::VariableReference
        end
          .infer(node, registry, state, expected_type)
          .then { |s, r| [pin_node_type(s, node, r), r] }
      end

      private

      # Records the inferred type at this node so post-finalize the LSP
      # (and anyone else) can look up `node.id -> type`. Types contain
      # Type::Var here; `canonicalize_node_types` resolves them once the
      # substitution is final.
      def pin_node_type(state, node, result)
        return state unless node.respond_to?(:id) && result.respond_to?(:type)

        state.with(env: state.env.pin_type(node.id, result.type))
      end
    end
  end
end
