# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- **Capability tags on ports.** `uses JadeSql::Runtime with port_execute_many
  as read : ... end` names what a port does, and a bare tag is qualified by the
  module that declared it — `Sql.read`. A port may carry several (`as (read,
  write)`) for the ones that genuinely back both. Tags carry no semantics: they
  do not touch type checking, codegen or dispatch. An untagged port is not an
  untracked one, it reads as its own qualified name, so tagging changes how an
  effect is named and never whether it is seen. `Clock.now_raw` is tagged
  `Clock.time` and `Calendar.today_raw` is `Calendar.date`.
- **`Jade::Capabilities.analyze(registry)`** reports, per function, the ports
  and effectful intrinsics it can reach through the call graph, with the
  shortest path to each. Nothing calls it yet — it is analysis only, and
  compile time is unchanged.
- **The language server suggests imports.** On a name that is not found, a code
  action offers the import for each project, stdlib or extension module that
  exposes it, or adds the name to an import that is already there.
- **An error on a name that is not found says what to import.** `jade check`
  and the editor show it, as `help: import Show`. Checking a single file finds
  only the stdlib and the modules it loaded.
- **`effect:` on stdlib intrinsics**, naming the capability a Ruby-backed
  stdlib function performs. `Debug.log` is the only one: it writes to the
  outside world without being a port, so an analysis that only knew about ports
  would read it as pure.

### Changed

- **The language server reuses modules that did not change.** It parsed every
  import again on each keystroke. On an 87-file project an edit went from about
  1.5s to 0.3s, and opening a file from 39s to 9s.

- **The language server skips an edit when a newer one to the same file is
  waiting.** It checked every keystroke in turn, so on a file that takes 0.2s to
  check, three seconds of fast typing left it three seconds behind.

- **`jade check` with several files, or none, loads each module once.** It
  loaded every file's imports again for each file it checked. Checking an
  87-file project went from 92s to 5s.

- **Ignoring a `Task` or a `Result` is a compile error.** `save(n)` on a line of
  its own, with something after it, compiled and never ran, and an `Err` in a
  `Result` was lost the same way. Return it, or
  bind it with `_ <- save(n)`. `_ = save(n)` is refused too.
- **A `case` over literals, ranges or variants compiles to Ruby's `case/when`.**
  It was always `case/in`, which Ruby runs several times slower. Nested,
  list and record patterns still compile to `case/in`. So does a `case` on
  anything but a variable or a field, unless its last branch catches
  everything and no branch names a value.
- **Building a `Dict` in a `List.fold` no longer copies it for every element.**
  When the fold is given a lambda that returns its `Dict` through
  `Dict.insert` or `Dict.remove`, it fills one `Dict` in place. Any other use
  of the `Dict`, such as reading it inside another function, still copies.
- **A curried constructor, such as `^Person`, builds its value in one call.**
  It compiled to one lambda per field, and a decoder called them one by one
  for every row. The decoders themselves also create fewer objects.

### Fixed

- **`jade fmt` keeps a comment at the end of a line in a function body.**
  `g(1) # why` became `g(1 # why)`. A comment above a named field is kept too.
- **`jade fmt` no longer loses comments or breaks code.** Where it would, it
  leaves the file alone, says why and exits 2. Formatting from the editor does
  nothing there.
- **A struct whose only field is a record is built right.** With
  `struct Box = { size: { width: Int } }`, `Box({ width: 1 })` put `1` in `size`
  instead of the record, and with two fields in the record it raised
  `ArgumentError`.
- **A record read from JSON or passed from Ruby equals the same record written in
  Jade.** `==` was `False` unless the type listed its fields in alphabetical
  order. When several fields of a record are wrong, their errors now come in that
  order too.
- **A module can use both `{ a_b: Int, c: Int }` and `{ a: Int, b_c: Int }`.** The
  second got the first one's class, and reading `a` raised `NoMethodError`.
- **A record can have a field ending in `?`.** The generated Ruby did not parse.
- **A port can take or return a struct that contains itself.** With the struct
  written above the `uses` block, compiling ended in `SystemStackError`, even
  when the struct had an encoder or decoder of its own.
- **`Shape.Point(x: 1)` builds the struct.** Naming the fields of a struct or
  variant was refused when it was written with its module.
- **`Point(x: 1)` with `Point` not imported is an error, not a crash.** A name
  that is not found also no longer gets a second error about keyword arguments.
- **Ruby can pass a struct where Jade takes a `Maybe` of it.** Since 0.10.0,
  `nil` was accepted and a real value was refused with `expected User, got nil`,
  as an argument and as a field of another struct.
- **`Dict.get` finds the key when its variable is called `h`.** It returned
  `Nothing`: the generated Ruby had an `h` of its own.
- **A function with a parameter called `it` can return a `Maybe` to Ruby.** Ruby
  was given `nil` whatever the function returned.
- **Ruby can load a module that takes or returns a `List(List(User))`.** The
  generated Ruby did not parse.
- **A module can implement an interface for two structs with the same name.**
  With `implements Sized(Staff.User)` and `implements Sized(Guests.User)` in one
  module, the second was used for both.
- **Structs with the same name are kept apart at the Ruby boundary.** A module
  that took both `Staff.User` and `Guests.User` from Ruby read the first as the
  second. `UserID` and `UserId` clashed the same way, and so did a struct `User`
  and an exposed function called `decode_user` or `encode_user`.
- **A decode error no longer prints the records around the value that failed.**
  For a struct holding a union, one bad field put the whole argument in the
  message, and so in the logs. There, the message now gives the path and the
  types. A value is printed only when it is a string, a number or a boolean that
  was checked on its own. Two failures in one list element both keep its index.
- **A bad element of a `List(Int)` is named**, as `xs[2]: expected Int`. Before,
  the message printed the whole list.
- **A struct's own `Encodable` or `Decodable` is used at the Ruby boundary.**
  When all its fields were plain (numbers, strings, lists of those), Jade wrote
  and read it field by field and never called the one in the module. An encoder
  that left out `password` still handed it to Ruby.
- **A `case` missing a branch is refused in every module.** When an instance in
  the module gave its interface a requirement it did not declare, the check was
  lost and the module compiled.
- **The language server no longer goes silent on an error with no position.** A
  type error in an imported module, or an empty file, made it crash and publish
  nothing. "Not checked: Leaf failed to compile" now sits on the line that
  imports `Leaf`, in the editor and in `jade check`.

- **The compile cache notices a type that changed behind an import.** A module
  that derives `==` over a type its import does not expose, or one two imports
  away, kept its old compiled code, and `jade check` passed code it should have
  refused.

- **A binding no longer hides a field with the same name in an operator's
  `implements`.** In `(==): (a, b) -> { ... }`, a branch that bound `size`
  made `a.size` read the binding.
- **`implements` can name an imported function or a port.** An imported function
  was registered under the implementing module, so dispatching to it at run time
  called a method that does not exist, and naming a port crashed the compiler.
  A port whose type has a type variable is refused, with the lambda to write.
- **Turning an implementation's function into a port recompiles its callers.**
  With a warm cache they kept calling the method the port had replaced.
- **A generic function that starts comparing recompiles its callers.** With a
  warm cache they kept calling it without the comparison it now needs.
- **Comparing two `Dict`s needs an `Eq` for the key and the value**, as comparing
  two lists does. A `Dict` of functions is now refused.
- **A module can expose more than one port.** Only the last port of a `uses`
  block was declared in time to be exposed, so exposing any other was refused
  with "I cannot find its definition".
- **Importing a module that does not exist is a compile error.** It points at
  the import. It used to raise Ruby's `Errno::ENOENT`, which ended `jade
  check` with a backtrace.
- **A `Set` or a `Dict` works as a `Dict` key and as a member of a `Set`.**
  Both raised `TypeError: no implicit conversion of Hash into Integer`: the
  Ruby value's field was called `hash`, which is the method Ruby calls to
  look a key up. The field is `entries` now, so Ruby that reads `.hash` off
  one of these values gets a number instead; read `.entries`.
  Recompile any Ruby you emitted with an older version.
- **A date the calendar does not have is refused.** `2026-13-99` parsed as
  2026-01-99, `2026-00-10` as 2026-01-10, and `2026-02-30` stayed as written:
  a month outside 1..12 fell back to January and nothing looked at the day.
  `Calendar.from_iso_string` answers `Err` for these now, and a `Date`
  arriving from Ruby or JSON is a decode error. `Clock.from_iso` and
  `Instant` read their date part the same way, so they refuse them too. This
  turns away input that was accepted before.
  `Calendar.from_calendar_date` still builds whatever it is given, so a
  `2026-02-30` made that way encodes but does not decode.

## [0.12.2] - 2026-09-24

### Fixed

- **A hoisted dictionary is built on first use, not while the module loads.**
  One can hold the result of calling a module function, and that function's
  own body can name another dictionary — emitted as constants in the order
  they were written, the second was still undefined while the first was being
  built, and requiring the module raised `uninitialized constant DICT_6`.
  Whether it happened depended on the order the dictionaries were discovered
  in, so adding an unrelated function could break a module that compiled
  yesterday. They are memoised singleton methods now, cleared on each load so
  a reloaded module does not keep dictionaries closing over classes the
  reload replaced.

## [0.12.1] - 2026-09-21

Both of these make code compile that should have compiled, so they ride a
patch rather than waiting for a minor.

### Fixed

- **A pattern in a lambda is checked against the type the caller gives it.**
  Coverage was decided where the pattern was written, which for a lambda is
  before the call that types its parameter — so the subject was still a
  variable and anything but a binding or a wildcard was reported as
  non-exhaustive. `(a, b) = p` inside a `List.map` is the common shape;
  `Tuple.first` / `Tuple.second` or a one-armed `case` were the workarounds.
  Coverage and redundancy now run once inference has finished.

### Added

- **`Show` renders a `Dict` and a `Set`.** Both already had `Eq`, so they
  compared but could not be printed, and anything that shows a value on
  failure — a test assertion, a debug line — stopped compiling at
  `Show cannot be derived for Dict(String, Int)`. Keys, values and elements
  render through their own instances, so a `String` key keeps its quotes and a
  nested list prints as a list.

## [0.12.0] - 2026-09-17

### Breaking

Each of these refuses a program that compiled before. All four were
accepting something unsound, so the refusal is the fix — but a build that
passed on 0.11.3 may not pass on this one.

- **A signature wider than its body was accepted.** `def anything -> a`
  returning `Nothing`, or `def wrap -> Maybe(a)` returning `Just(1)`, type
  checked: the body quietly fixed the declared variable, and every caller then
  saw the narrower type. A declared type variable now has to stay a variable
  through the body. Fixing it to a concrete type, or making two declared
  variables the same, is an error that says which.

- **A statement at the top level of a module is an error.** `x = 2` between
  two `def`s type-checked, and a function reading `x` compiled clean, then
  raised `NameError` at runtime: the binding became a local of the Ruby
  `module` body, out of every method's reach. A module's top level holds
  declarations only; a value belongs in a zero-argument `def`.

- **A name imported from two modules picked one without a word.**
  `import Alpha exposing (name)` beside `import Beta exposing (name)`
  compiled, and `name` meant whichever import came last. Using it unqualified
  is now an error naming both modules; qualified uses, and a module that never
  uses it, still compile. The same goes for constructors and for a type named
  in a signature. An explicit import still beats one of the stdlib's default
  imports, now by rule rather than by the order imports were processed in.

- **An implementation could fix a variable the method leaves to the call
  site.** 0.11.0 let an interface method quantify a variable the interface
  itself does not name, settled where the method is called. Nothing then
  checked that the implementation was actually that general:

      interface Runnable(c) with
        to_select : Q(c) -> Sel(a) with Selectable(a)
      end

      implements Runnable(Sel(a)) with
        to_select: (q) -> { q.result }     -- Q(Sel(a)) -> Sel(a), not -> Sel(any)
      end

  Unification bound the method's `a` to the implementation's, and the binding
  reached no call site, so `Q(Sel(Row)) -> Sel(Other)` compiled and returned a
  row of the wrong type. It is refused now, by name, where it is written.

### Fixed

- **A file that ends mid-declaration crashed `jade check`.** The parse error
  for input that runs out carries no span, since there is no token to point
  at, and the renderer called `.begin` on it. The diagnostic now points at the
  last character written, where the missing part belongs, and a label with no
  span renders as its message alone.

- **A body its signature rejects crashed the compiler.** A list, a bare
  constructor, or a binding in last position, checked against a type it could
  not be, reached `nil.call` in `State#unify` — the crash 0.10.1 fixed for
  record updates, at the call sites that still had no error block.
  `def limit -> Int` returning `[1]` now reads
  `Expected Int but got List(Int)`.

- **A dictionary marker kept the var it was attached with.** A constraint
  records its marker while inference is still running, so it holds whatever
  type variable it had at that moment. Unification may bind that variable to
  another one afterwards, and the enclosing function's dict parameter is keyed
  on the second — so the lookup missed and codegen raised `no dict in scope`,
  naming itself as the bug.

  It took two constraints on one function to see it: with one, the marker's
  var and the parameter's var were usually the same. jade-sql wanted a
  `pluck` — one column of the caller's type out of every row — which needs
  `Decodable(a)` threaded alongside the error widening, and neither constraint
  alone reproduced it.

  Codegen now carries the entry's substitution while it emits a body, and
  resolves a marker's var through it before giving up.

- **`import M exposing (..)` crashed the compiler.** It asked the imported
  module for `exposed`, which does not exist, so the only way to bring a
  module's whole surface in unqualified was a `NoMethodError`. It now
  imports everything the module exposes, constructors included.

- **A string literal's range started one byte in.** `Literal` took its range
  from the content token, so a diagnostic on `"ab"` underlined `ab"`, and
  anything editing source by node range landed inside the quotes.

## [0.11.3] - 2026-09-16

### Added

- **A derived body can call a Jade function.** A deriver's body is an
  s-expression over a fixed vocabulary, and none of it reached an ordinary
  function: `:stdlib_fn` finds intrinsics, `:struct_constructor` finds
  constructors, and `:call` needs a callee one of those produced. A deriver
  that wanted to reuse a function had to rebuild it, and the copy drifts from
  the original in silence.

      [:call, [:fn, "Sql.Query.selected", [0]], [[:var, "q"]]]

  The name resolves through the registry, which is what knows whether the
  target is constrained — those are compiled twice, as `name` wrapping the Ruby
  boundary and `__name__impl__` taking the dictionaries, and the boundary
  wrapper is the wrong one to call from generated code.

  Dictionaries come from the deriver's own `impl_arg`, one index per
  constraint, in the order the callee declares them. A count that does not
  match what the callee takes is refused where it is written, rather than
  becoming Ruby that loads and misbehaves later. `[:impl_dict, i]` yields a
  whole dictionary, where `[:impl_arg, i, fn]` yields one function out of one.

## [0.11.2] - 2026-09-15

### Fixed

- **A constraint raised inside a field access reached nothing.**
  `RecordAccess` built its result from the expected type alone, so whatever
  the target raised was dropped at the dot. A function whose body is
  `to_sel(q).cols` therefore recorded no constraint of its own: it took no
  dictionary parameter, and the interface call inside it fell through to
  `Runtime.impl_for`, which keys on the argument's own class. That dispatches
  on `Q` when the interface is over the `c` inside it, and fails at the first
  call — at run time, though both the types and the call sites were settled
  when it compiled.

  Deleting the `.cols` from the same program made it work, which is the
  asymmetry that gave it away. It matters wherever an interface is over a type
  a struct holds rather than the struct itself.

## [0.11.1] - 2026-09-15

### Added

- **A `:call` check sees what the call returns.** `Extensions::CallContext`
  carried the argument types and not the result, so a check on a function
  whose interesting type is the shape the caller asked for had nothing to
  read. jade-sql needs it to compare a read's result against the table's
  columns, the way it already compares a write's.

## [0.11.0] - 2026-09-15

### Added

- **An interface method may require an interface of another type.** A method
  can mention a type variable the interface itself does not name, and say what
  that variable has to satisfy:

      interface Fetchable(x) with
        projection : x -> Sel(a) with Selectable(a)
      end

  `a` is settled where `projection` is called, not where the implementation is
  picked, so each call site resolves the requirement against its own types and
  passes that dictionary alongside the one for `x`. Left undeclared, the
  requirement is inferred from the implementations instead. Declared and
  inferred are reconciled rather than one overriding the other: an
  implementation may require what the method declares, and anything beyond it
  is refused by name.

  Two cases stay refused. A requirement *inferred* on an interface from
  another module, because a declaration is what travels with the interface and
  there is no foreign entry to amend — declare it and it works across modules.
  And a requirement on a variable the method's signature never names, which
  nothing could satisfy.

### Fixed

- **A bare reference to a zero-arg interface method resolves through its
  dictionary.** Dictionaries were only ever attached where a method was called
  or passed as an argument, so a function body that was just `selector` — or
  `Module.selector` — compiled to that name as a Ruby method and died on the
  first call. It now reads the enclosing function's dictionary, or is a compile
  error where none is in scope. Code that was silently broken this way may stop
  compiling.

## [0.10.1] - 2026-09-11

### Added

- **`Decode.decoder`, the derived decoder as a value.** `Decode.from_json` has
  always picked a decoder off the return type, but there was no way to name
  that decoder and hand it to a combinator — every project ended up with a
  `uuid_decoder` and a `date_decoder` per module, reimplementing an instance
  that already existed. `Decode.field("on", Decode.decoder)` now resolves the
  `Decodable` instance from the position the decoder stands in, including
  derived ones, and a type without an instance is a compile error naming the
  type.

- **`jade init`.** Writes `jade.json`, which is how every tool that runs
  outside the app finds your sources, creates the source directory, and adds
  `.jade/` to a `.gitignore` that has one. It refuses to overwrite an existing
  manifest rather than discarding a source root and extension list that cannot
  be recovered from the directory. Until now the first thing a new project met
  was the error telling it to write that file by hand.

### Fixed

- **A function type printed as `(a) -> b`, which means something else.**
  `Type::Function#to_s` parenthesised its parameters unconditionally, so
  `jade q api` printed `List.fold : (List(a), b, (b, a) -> b) -> b`, a
  signature whose outer parentheses read as a tuple argument. It prints the
  bare form now, `List(a), b, (b, a -> b) -> b`, which is what the formatter
  writes and what you can paste back into a file.

  Parentheses around a comma list are a tuple everywhere, and a parameter
  list is bare. A nested function type keeps parentheses of its own, told
  apart from a tuple by the arrow inside them. `(Int) -> Int` also parses
  now, which it did not: one element is not a tuple.

- **A record update that does not fit crashed the compiler.** The unification
  that closes an update was the one call with no error block, and
  `State#unify` calls the block unconditionally when unification fails, so a
  mismatch reached `nil.call` and took the compiler out with a `NoMethodError`
  naming a line in `state.rb`. Changing a field's type is the usual way in;
  anything the surrounding code cannot accept arrives the same way. It now
  reads `This update produces Box(Int), but String was expected`.

## [0.10.0] - 2026-09-02

### Breaking

- **Division cannot divide by zero.** `a / b` used to raise Ruby's
  `ZeroDivisionError` straight through Jade, so `Int -> Int -> Int` was not as
  total as it read. `/` now takes a `NonZero`, which only `non_zero(n)`
  produces, and it hands back a `Maybe` so the caller decides what an absent
  answer means. A literal divisor is already known: `cents / 100` is unchanged,
  and `n / 0` is a compile error rather than an expression that type checks.
  `NonZero` has no constructor and is erased at runtime, so division costs what
  it costs in Ruby.

  ```jade
  def each(total: Int, people: Int) -> Maybe(Int)
    Maybe.map(non_zero(people), (d) -> { total / d })
  end
  ```

  Implementing `Numeric` for your own type means `(/): a -> NonZero(a) -> a`,
  with `Number.unwrap` to unwrap the divisor. `Decimal.div` takes a `NonZero`
  for the same reason.

### Added

- **An anonymous record crosses to Ruby.** `def origin -> { x: Int, y: Int }`
  returned `NotExposed`: `Encodable` derived for a `struct` but not for the
  same shape written inline, so a function returning one was unreachable from
  Ruby though every field was encodable. It now derives structurally, the way
  `Decodable` already did, and a record with a field that has no instance
  still refuses.

- **`type alias Name = T`.** A structural name for a type that already exists:
  `type alias UserId = Int`, `type alias Point = (Float, Float)`,
  `type alias User = { name: String, age: Int }`. The alias and its body are
  the same type, so a record literal satisfies a record alias directly and no
  constructor is introduced. Aliases take parameters
  (`type alias Pair(a) = (a, a)`). An alias without parameters is expanded
  during forward declaration and a parameterised one when its arguments are
  known, which is what makes `UserId` and `Int` interchangeable everywhere.

  An alias has no identity of its own, so it carries no implementations:
  `implements Show(UserId)` is rejected rather than silently attaching to
  `Int`, where it would collide with every other alias over `Int`. What an
  alias *inherits* needs no declaring — `Encode.encode` on a `UserId` is
  `Encode.encode` on an `Int`. A recursive alias is rejected too. Reach for
  `struct` when you want a distinct type, or a single-variant `type` for a
  newtype around an inner shape.

  `jade fmt` breaks a record alias past one field the way it breaks the
  `struct` beside it, and `alias` is a contextual keyword — read as one only
  directly after `type` — so a record field or argument may still be called
  `alias`.

  Expansion reaches the edges too: an alias over a `Task` is a port return
  type and cannot hide a nested one, a function type behind an alias is still
  refused for interop, an alias cannot stand between a type and itself and
  hide that there is no way to build one, `implements` on an *imported* alias
  is reported rather than reaching codegen, and `exposing (UserId(..))` says
  an alias has no constructors instead of accepting it silently.

  The name survives expansion for the sake of reading: a mismatch against a
  `UserId` says `should be UserId (= Int)` rather than `should be Int`, and
  keeps the short name in a nested position (`List(UserId)`). `jade api`
  reports an alias as an alias rather than as a function, and hovering one in
  an editor gives its declaration — on the declaration itself and on every use
  in a signature.

- **`jade eject`.** Writes the project as Ruby that runs without the gem: every
  compiled module, the runtime they call, and requires pointing at each other
  rather than at a load path. What it vendors is whatever a booted runtime
  loads, asked at eject time rather than kept as a list, so it cannot drift.
  The exit was a promise before this; now it is a command with a spec that
  runs the ejected tree in a process that has no jade on its load path.

- **A guard on what the runtime loads.** Compiled code requires
  `jade/runtime` and nothing else, so whatever that pulls in ships in every
  production image and has to be vendored by an eject. A spec now pins the
  set to seven files and fails if the parser, the AST, the frontend, the
  formatter, the LSP or the CLI appear. Booting the intrinsics still does
  pull the compiler in, and that example is pending rather than passing.

- **The LSP indents while you type.** It advertised `documentFormattingProvider`
  and nothing else, so an editor without the tree-sitter grammar left the cursor
  at column 0 after every Enter. `documentOnTypeFormatting` now indents the line
  Enter opened, and puts `end` back where its opener sits, from the text above
  the cursor rather than a parse, which a half-written file will not give.

- **`_` works in a tuple or record literal.** `5 |> (_, "five")` and
  `{ w: _, h: 2 }` make a function of the hole, the way `f(_, y)` already did.
  A variant carrying a record gets it too, since that is what a keyed call
  lowers to: `Rect(w: _, h: 4)` was the one shape with no way to express it
  short of writing the lambda out.

- **`(x, y) = p` destructures a tuple.** A tuple's arity is fixed by its type,
  so the binding is irrefutable exactly as `T(x, y) = t` already was; the
  workaround was a three-line `case` for a destructure that cannot fail. The
  pattern was accepted all along, but a `(` opening a line was read as a call
  on whatever the line above ended with, so the binding never got the chance.

- **`List.sum` and `List.product`.** Both fold over `Numeric`, which gained
  `from_int : Int -> a` so the seed can come from the interface rather than the
  list: `sum([])` is `0`, not "nothing", so a `Maybe` return would have modelled
  a non-problem as a failure. `Int` implements it with `identity`, `Float` with
  `to_float`, `Decimal` by scaling. A type of your own that implements `Numeric`
  needs the new member.

- **A call short of its arguments says so.** `Rec(id: 1, status: Issued)`,
  where `Issued` carries an `Int`, reported `expected (Int, Status) -> Rec but
  found (Int, (Int) -> Status) -> Rec` and left the reader to notice which slot
  had become a function. It now adds ``help: `Issued` needs 1 argument``, and a
  call with the wrong number of arguments outright reads ``help: `add` takes 2
  arguments, 1 given``.

- **A call with a hole and one argument too many says so.** `xs |> f(_, y)`
  reads as though the `_` marks where the piped value goes, but `|>` has
  already put it in front. The message now names the shape and the fix
  instead of leaving a unification failure to be decoded.

- **The `module` snippet fills in the name.** A module's name is fixed by its
  path, so the placeholder was offering a decision with one right answer;
  completion now derives it from the document URI, turning `sql/mutation.jd`
  into `module Sql.Mutation exposing (...)`.

### Changed

- **A crossing does less on the way in.** An argument with a specialized
  decoder now carries its own name, in a string constant it was passing
  anyway, so the wrapper no longer opens a block per argument just to label a
  failure. And a hash is no longer scanned for symbol keys before its fields
  are read: symbol keys make every field missing at once, which the rescue
  around the fields already notices, so the message is unchanged and the check
  is gone from the success path. A struct argument goes from 772ns to 724ns, a
  scalar argument from 158ns to 127ns, and decoding a list of 1500 structs
  from 940us to 820us.

- **A dictionary built from concrete implementations is built once.** Calling
  a function with an interface constraint at a known type emitted the whole
  dictionary as a literal at the point of use, so `List.sum(xs)` on a
  `List(Int)` allocated a 5-entry Hash, an Array and two lambdas on every
  call, 522ns before any adding happened. Inside a fold the literal landed in
  the block and was rebuilt per element. Dictionaries that name no dict
  parameter now become frozen module constants, shared by every call site
  that wants the same one, and referencing an interface method as a value no
  longer builds a Hash to index it once. A fold over 5000 values goes from
  7.3x the equivalent Ruby to 3.3x, a per-row `List.sum` from 2.8x to 2.0x.

- **A variant with no fields is one object, not a new one per construction.**
  `compare` allocated a fresh `GT` on every call, which cost more than the
  comparison: 214ns against Ruby's 23ns for `<=>`. Nullary variants carry no
  state, so nothing can tell two instances apart, and every construction now
  hands back the same object. `compare` drops to 87ns, and a function
  returning a three-arm enum over 5000 values goes from 5.7x the equivalent
  Ruby to 2.7x. Applies to `Maybe.Nothing`, `Result` arms, `Order` and every
  user enum.

- **A rejected value says where in the value the problem is.** A field that
  did not decode reads `Shop.total(items)[0].cents: expected Int, got String
  ("lots")` rather than blaming the argument as a whole, and a field the hash
  never had reads `missing field \`cents\`` rather than `expected Int, got
  nil`. Paths cost nothing on the way in: the segments are constants in the
  generated code, and the index of a bad element is found only when one is.

- **A build left by another version of the compiler is rebuilt.** Generated
  Ruby calls the runtime by name, so a build made by a different version can
  call a helper this one no longer has. `.jade/build` now carries the
  fingerprint that `.jade/cache` already used, and is dropped when it does not
  match. No source changes in that case, so mtimes could not see it.

- **A value Ruby cannot pass says which call and which argument rejected it.**
  `Ruby passed a value that failed to decode at value: expected Int, got null
  (nil)` is now `Shop.price(item): expected Int, got nil`. The caller may not
  know Jade, so the message names the function, the argument it came in as, and
  types in Ruby's vocabulary rather than the wire's.

- **`jade fmt` hugs a trailing block argument.** A call whose last argument is
  a lambda, list or record literal keeps its head on one line and lets that
  argument grow a body, the way a Ruby block reads:

  ```jade
  describe("Math", [
    it("adds", -> { Expect.equal(1 + 1, 2) }),
  ])
  ```

  It previously broke every argument onto its own line, burying the call the
  body belonged to. The head still breaks when it cannot fit, or when an
  earlier argument is the one that grew.

  Two shapes that left output hanging go with it: a lambda whose inline body
  broke anyway (`-> { Decode.map(` … `}) }`) now uses the block form, and a
  `|>` or `++` operand that breaks across lines keeps its continuation under
  the operator that introduced it rather than at column zero. **Formatted
  output differs from 0.4.0** — a format check in CI reports diffs on the
  first run after upgrading. Over 65 real modules, 25 reformat; formatting is
  idempotent on all of them.

- **A `(` that opens a line starts a statement rather than continuing the one
  above.** `foo` on one line and `(1, 2)` on the next is now two statements, not
  a call. The same rule applies to a type's arguments, so a return type no
  longer reaches across a newline to swallow the body's first line.

### Removed

- The error saying a record literal has no placeholder, which is no longer
  true. `Name(field: _)` on a *positional* variant still reports: there are no
  field names there to refer to.

### Fixed

- **Generated Ruby no longer makes Ruby complain.** An interop import emitted
  its `rescue LoadError` indented as though it were part of the `begin` body,
  which Ruby warns about under `-w`, and the runtime had a circular require
  between `jade/task` and `jade/tasks` that neither file needed at load time.
  The ejected examples are now loaded in a fresh process under `-w` and the
  suite fails if Ruby says anything at all, which is the check that would have
  caught a module and a type sharing a constant on its own.

- **A type that contains itself no longer exhausts the stack at compile
  time.** `type Tree = Leaf | Node(Tree, Tree)` compared with `==` raised
  `SystemStackError` from the compiler, naming a Ruby frame rather than
  anything you wrote: deriving an instance asks for its components'
  instances, and `Tree`'s component is `Tree`. So did a struct that reaches
  itself, `struct Pepe = { pepe: Maybe(Pepe) }`, on `==` or at the Ruby
  boundary.

  Equality now works on both: a derived `Eq` is structural, and Ruby's `==`
  computes exactly that, dispatching to whatever each component defines — so a
  component with a hand-written `implements Eq` is still asked. `Encodable`
  and `Decodable` say `cannot be derived for Pepe because it contains itself`
  and point at writing the implementation by hand, which was always the answer
  and used to arrive as a crash.

- **A recursive type with nothing to stop it is reported where it is written.**
  `struct Pepe = { pepe: Pepe }` declared fine and read fine; you found out at
  the use site, in a message about the argument you passed rather than about
  the declaration that can never be satisfied. It now says so at the
  declaration, along with the way out:

  ```
  error: `Pepe` can never be built: every `Pepe` needs a `Pepe` inside it first
    --> src/pepe.jd:3:1
    |
  3 | struct Pepe = { pepe: Pepe }
    | ^^^^^^^^^^^^^^^^^^^^^^^^^^^^ nothing here stops the recursion
    |
    = note: a type may refer to itself; `Pepe` just has no case that stops,
            so there is no smallest `Pepe` to start from
    = help: wrap the field in something that has an empty case:
            `Maybe(Pepe)` can be `Nothing`, `List(Pepe)` can be empty
  ```

  A type referring to itself is the point of a union, so what is checked is
  whether there is a way out: `Maybe` has `Nothing`, `List` has `[]`, `Result`
  has its `Err` arm, a union has any variant that does not lead back. All of
  those still compile, `struct Pepe = { pepe: Maybe(Pepe) }` included, and so
  does a field holding a function that returns the type, since the function
  itself can be written. `type T = A(T)`, two declarations that need each
  other, and a struct reaching itself through a tuple do not.

- **A module may be named after a type in its parent.** `module Sql.Expr`
  beside `type Expr` in `Sql` compiled without complaint and then emitted two
  definitions of one Ruby constant, so whichever file loaded second silently
  took the name and calls into the other failed with a `NoMethodError` and a
  Ruby warning. The module now reopens the type's class rather than defining a
  module beside it, which is what Ruby wants and what Elixir does with the
  same pair. Constructing, pattern matching and the module's own functions all
  work together.

- **A list from Ruby is copied, not borrowed.** A `List(Int)` argument came
  through as the caller's own Array, so pushing to it after the call changed a
  value Jade had already taken. Lists of structs were copied already, by the
  decoder that builds them; only the scalar fast path handed the object
  straight through. The copy costs 0.3us for 1500 elements against the 46us
  the element check already spends, so under 1% of a crossing that was already
  paying to look at every element.

- **A Jade name that is a Ruby keyword compiles.** `begin`, `next`, `class`,
  `self`, `return` and 20-odd others are ordinary Jade identifiers, and
  emitting them verbatim produced Ruby that would not parse — a local or
  parameter called `next` was a syntax error in the generated file, not a
  message from the compiler. Bindings now carry a trailing underscore
  (`next_`), and a name that already ends in one gains another so `next` and
  `next_` stay distinct.

  Only bindings are rewritten. Ruby accepts its keywords as method names and
  as `Data` members, so a function called `next` is still `Mod.next` from Ruby
  and a field called `class` is still `class` on the wire.

- **`examples/records.jd` compiles.** `update_email` built an anonymous record
  where a `Person` was wanted, and nothing compiled the file: the examples
  suite skipped it. It now uses a record update, and the suite covers it.

- **A running app no longer loads the compiler.** `Runtime.boot!` read the
  stdlib files for their implementations and got their declarations too, so
  every production image carried the parser, the AST and the type checker:
  301 files, 22k LOC, 171 ms. Those files are now read in a mode that
  registers the intrinsics and skips the declarations, which is 53 files and
  23 ms, and the compiler reads them again in full when it arrives. It also
  fixes a latent break: `require 'jade/runtime'` followed by `boot!`, with no
  `require 'jade'` first, used to raise.

- **A mismatch spanning a mismatch already reported is dropped.** Cascade
  suppression caught the case where both errors mention the same inference
  variable; where the outer one had resolved to concrete types it named no
  variable, and the same fault was still reported twice, at the call and at the
  body around it.

- **A module whose only declaration is half-written no longer crashes the
  tolerant parser.** Recovery drops a declaration it cannot parse, and the
  module node took its span from the last one, so a file with nothing left
  raised `undefined method 'range' for nil` inside the parser. In the editor
  that surfaced as a crash notice on a file you were part-way through typing,
  which is the state it exists to cope with.

- **The LSP reports errors in files you do not have open.** It compiled from
  each open buffer, so a module nobody had opened was only ever reached as
  someone else's import, and a broken one that nothing imports was reported
  nowhere. Opening or closing a file now compiles every module under the source
  root, starting from the modules nothing imports so the pass covers the project
  once, and diagnostics published for a file are cleared when it is fixed even
  if it was never open. Typing still recompiles only what is open, and the LSP
  now reads and writes the project's compile cache the way the CLI does.

- **`List.range` returns `List(Int)`.** Its signature said `List(a)`, with the
  `a` free and bound by nothing, so `List.range(1, 3)` type-checked as a list
  of anything the caller happened to want.

- **Parse errors no longer name `lbrace` where a `{` could never go.** An
  alternation reported whichever branch it tried last, and a record literal is
  last in several chains, so `module Pepe exposing`, `def f -> Int end`, and
  `(x, y) = p` all came back as "expected lbrace". A failure on the token the
  alternation started from now says what the position wanted (an expression, a
  type, a declaration), while a failure further in, which got somewhere, is
  still the one reported. `exposing` also commits on its keyword, so a header
  stopped after it asks for `(` rather than blaming the body.

- **An empty body says so.** `def f -> Int end` reported `expected lbrace` and
  underlined the `end`, the one token there that was certainly right. It now
  reads `expected an expression (a body has to produce a value)` and underlines
  the construct the body belongs to. Every function passes through that state
  while it is being typed.

- **`Name(field: _)` on a variant explains which variant you have.** The
  message stated the rule; it now says whether the arguments have no names at
  all (offering the `|>` form, which needs no placeholder) or carry a record
  (offering the lambda). A positional variant no longer also reports every key as an
  unknown field.

- **The LSP reads `jade.json`.** `on_initialize` took the editor's root as the
  source root, so in a project with `"source_roots": ["lib"]` every module was
  named from the project root: the editor demanded `Lib.Test` while the
  compiler compiled `Test`. Reading the manifest also loads the extension gems
  whose modules a project imports.

- **A crashed compile publishes a diagnostic instead of silence.** Zero
  diagnostics is indistinguishable from a clean file, so an LSP bug looked
  exactly like working code.

- **One mistake, one message.** `t |> Plan(_, 150)` reported four errors: the
  call that failed to unify, the expression around it, and the body that
  returned it, each wearing the type the one below left behind. Mismatches on a
  single span are now read as one failure: the most specific of them survives,
  since a subclass exists for no other reason. A later error naming an
  inference variable an earlier one already named is downstream of it, so it
  goes too. Errors that share nothing still both appear.

- **Inference ids no longer leak into messages.** `t8894` is a counter: it
  means nothing to a reader, it changes between compiles, and two occurrences
  of one variable look unrelated unless you notice the digits match. Within a
  message they render as `a`, `b`, `c`, the letters the signature syntax
  already uses. The ids stay internal.

- **A module named after its principal type loads.** `module Plan` holding
  `type Plan` emitted `Plan::Building` and `Plan::Internal`, which Ruby resolves
  lexically: inside `module Plan` the constant `Plan` is the *type*, so those
  became `Plan::Plan::Building` and died at load with `uninitialized constant`,
  after compiling clean. Every reference to generated code is now rooted;
  constructor calls already were, patterns and `Internal` calls were not.
  Naming a module after its type (`Plan`, `Member`, `Money`) is ordinary, so
  this would have kept happening.

- **The same type declared twice is an error.** Two `type AgeTiers` blocks in
  one module compiled, emitted both, and left the *Ruby interpreter* to mention
  it with `warning: already initialized constant`, naming the generated file
  rather than the `.jd`. The clash check only fired between kinds (a `struct` against a
  `type`); it now fires within a kind too, and moved to the pass that can still
  see both declarations, so the error lands on the second and points at the
  first.

- **A long chain of `Task.and_then` no longer exhausts the Ruby stack.** Each
  `and_then` ran the next task from inside the previous one's `run`, so depth
  cost a stack frame and anything built by recursion, a batch loop or a retry,
  died with `SystemStackError` somewhere past ten thousand links. `run` now
  drives an explicit stack of continuations from one loop, so a chain is
  bounded by memory: 500,000 links run where 100,000 used to fail.

- **Two implementations for the same head type is now an error.** An
  implementation is registered under `[interface, head type]`, so a second
  `implements Assignable(Box(Cols2, Val2))` overwrote
  `implements Assignable(Box(Cols, Val))` and every call — including ones whose
  types matched the first — dispatched to the second. It compiled clean and
  died at run time in the implementation body, or worse, didn't. The second
  declaration is now reported, with the first as a secondary label and a note
  that type arguments do not select between implementations. Duplicates can
  only arise within one module: the orphan rule and cycle detection between
  them rule out the cross-module case.

## [0.9.0] - 2026-08-21

### Added

- **`Jade::Extensions`, where a gem hooks into compilation.** Two kinds, both
  read-only: a *deriver* builds an implementation for an interface it owns,
  and a *check* reads a call site and returns errors. Checks register against
  a named phase — `:call` today — and receive the call's AST node alongside
  its resolved argument types, because types alone cannot see a raw SQL
  string's placeholders or a constant predicate. Only gems named in
  `Extensions::ALLOWED` may register, so the compiler knows who extends it and
  nothing about what they do.

### Changed

- **The `Sql.Assignable` deriver moves to jade-sql.** The deriver list named
  jade-sql's interface outright, with a comment apologising for it; it now
  holds only the built-ins and whatever an allowed gem registers.

## [0.8.0]

### Added

- **A struct written to a table is checked against its columns.** jade-sql maps
  a struct's fields onto columns by name, and the mapping derives, so nothing
  compared the two — a field the table has no column for reached Postgres as
  invalid SQL, and a field whose type disagreed with its column failed at
  decode. Calls to `Sql.Mutation.insert`, `insert_all` and `update` now report
  both at compile time, naming the field. Both types are concrete at the call
  site, so this is a check rather than anything the type system has to carry.
  A call through a generic helper of your own has neither type in hand and
  stays unchecked. Inert without jade-sql, since nothing else declares those
  functions.

### Added

- `Assignable` also derives for structs, naming one column per field in
  declaration order. A field renamed to dodge a keyword (`type_`) maps back to
  the column it came from. Generic structs derive at the type they are applied
  to. Inert unless jade-sql is loaded.

### Changed

- The derived jade-sql interface is now `Sql.Assignable`, was `Sql.SqlMapper`.
  It is matched by name, so jade-sql must move to the new name in the same
  release.

## [0.7.0]

### Added

- **`^Ctor` — the constructor, curried.** `Decode.succeed(Spec(_, _, _, _))`
  opens an applicative decode pipeline, and those underscores are coupled to
  the struct's arity: add a field and every pipeline needs another one,
  reported as a type mismatch at the pipeline rather than at the struct.
  `^Spec` desugars to exactly the same curried lambda, with the arity read off
  the resolved constructor. Works on variants as well as structs.

### Fixed

- **A constraint on a compound type holding a free var gets its dictionary.**
  A polymorphic function whose body needed something like
  `Decodable(List(a))`, `Decodable(Maybe(a))`, or `Decodable({ value: a })`
  crashed codegen with `undefined method 'map' for nil` — no span, no message.
  The derived instance depends on `Decodable(a)`, but only *bare* var
  constraints earn a dict param, so the enclosing function took none and the
  dep had nothing to bind to. Those deps are now surfaced as constraints of
  their own, so the function takes the dict and callers pass their witness
  down. Should a dep still find no dict in scope, codegen now fails naming the
  constraint instead of handing `nil` on to the pretty-printer.
- **The `Encodable` deriver keeps its free-var deps.** The mirror of the above,
  and quieter: `Encodable(List(a))` with `a` free dropped the derivation
  outright, and `Encode.encode(items)` compiled to Ruby referencing an
  `impl_arg` that was never bound — a `NameError` at run time, no compile-time
  complaint. The deriver now falls back to the constraint marker for a free
  var, the way `Decodable` already did.
- **A witness reaches a callee declared later in the file.** A polymorphic
  function calling a polymorphic function declared below it lost the interface
  witness — the call type-checked, then died at run time missing a dictionary
  argument. Moving the callee above the caller fixed it, which is what made
  this look like it was about lambdas. The collecting pass walks declarations
  in source order, so the callee's constraints weren't known yet; it now
  repeats until the constraint sets stop growing.
- **Anonymous records of the same shape compare equal across modules.** Each
  module hoisted its own class per record shape, so `{ x: 1 }` built in one
  module compared false against the same record built in another — both have
  type `{ x: Int }`, and it type-checks fine, so nothing warned you. A record
  decoded at a port boundary compared false against either. Shapes now resolve
  through the interned `Jade::Runtime.record` registry, named under
  `Jade::Records` so they don't inspect as belonging to whichever module
  happened to assign one first.
- **`struct Probe` in `module Probe` loads.** It type-checked clean and died at
  Ruby load with `uninitialized constant Probe::Probe::Probe` — the emitter
  wrote an unrooted `Probe::Probe[n]` from inside `module Probe`, while the
  boundary decoder three lines below already wrote `::Probe::Probe`. Unions
  escaped it because their generated constants are the variants. All three
  unrooted sites are now rooted.
- **`Eq` on a variant-less union is native equality.** A union with no variants
  represents an opaque native (`Decode.Value`, `List`), and the derived `Eq`
  was one case branch per variant plus a `_ then false` fallthrough — with no
  variants, the fallthrough was the whole function and `x == x` answered false,
  no warning, no type error.

### Changed

- Generated output moves for any code that names a constructor or builds an
  anonymous record. A project that CI-checks committed artifacts will see a
  diff.

## [0.6.0]

### Fixed

- **A `Maybe` return encodes its element.** A function returning `Maybe(T)`
  handed Ruby the internal `Data` object whenever `T` was a union, or a struct
  holding one — no error, just an un-encoded value across the boundary. The
  specialized encoder fell back to emitting the raw element when it couldn't
  specialize it, instead of declining so the generic encoder could take over;
  `decode`, five lines above it, already declined correctly. `Maybe(Int)` and
  `Maybe(SomeStruct)` were unaffected, which is why it stayed hidden — identity
  happens to be right for primitives. Both derived and hand-written
  `Encodable` instances are now applied, and a `Maybe` field of a struct
  unwraps the same way a `Maybe` return does.
- **Boundary decode errors name the right side.** `DecodeError` reported
  "Port returned a value that failed to decode" for every failure, including
  values Ruby passed *into* an exposed function, where no port is involved —
  sending you to look for a `uses` block that may not exist. Argument failures
  now read "Ruby passed a value that failed to decode"; port returns are
  unchanged.
- **A symbol-keyed Hash says so.** Structs cross the boundary as a Hash with
  string keys, so `Person.birthday(name: "Ada", age: 40)` used to fail with
  `expected String, got null` — each field independently reading `nil`, naming
  neither the cause nor the fix. It is now caught where the whole hash is in
  scope, listing the offending keys and the correction. Hashes mixing string
  and symbol keys are left alone; that is a real shape mismatch, and the
  per-field errors describe it better than a guess would.
- **A module declared under the wrong file name is now a compile error.** A
  module is keyed by the name its file implies — imports resolve `Shop.Cart`
  to `shop/cart.jd` and back — but nothing checked that against what the file
  declared. `module Cart` in `orders.jd` compiled clean and emitted a `Cart`
  module whose own type references pointed at `Orders`, so the first call
  raised `NameError: uninitialized constant Cart::Internal::Orders` far from
  the cause. It now fails at compile time, pointing at the declared name and
  offering both the rename and the move.

## [0.5.0]

### Added

- **`jade check [FILE...]`** type-checks and prints diagnostics without
  generating anything — the same front end the language server runs, exiting 1
  if there were errors. With no arguments it checks every `.jd` under the
  source root. Closes the loop for editors, CI, and anything that just edited a
  file and wants to know whether it invented a function.
- **`jade q api [MODULE|NAME]`** and **`jade q find TERM`** report the public
  surface of everything a module can call — signatures, interface constraints,
  a struct's fields, a type's variants and what it implements, an interface and
  what implements it — read out of the registry rather than the source. Source
  is the wrong thing to read: stdlib modules are written two ways (Jade in a
  heredoc, a Ruby DSL), so grepping `lib/jade/stdlib/` finds neither `List.map`
  nor half the modules' functions at all, and an extension gem's modules aren't
  in your tree to grep. Inside a project the listing spans the stdlib, the
  project's own modules and any extension gem's, each tagged with its `origin`;
  without a `jade.json` it falls back to the stdlib, so the query still answers
  from any directory. A module that won't compile is reported under `skipped`
  rather than silently missing.
- **`jade q syntax [FORM]`** reports how a form is written — `lambda` is
  `(args) -> { body }`, plus `def`, `type`, `struct`, `case`, `if`, `module`,
  `import`, `interface`, `implements`, `uses`. Signatures answer "does this
  function exist and what does it take", never "how is a lambda spelled", and
  that second question has its own wrong answers. It serves the forms the
  editor already offers as completions, so the two can't drift; needs no
  project and reads no files.

- **`AGENTS.md`** — idiom and gotchas for writing Jade: reach for `Maybe.map` /
  `with_default` over a `case` that only unwraps and rewraps, which stdlib
  modules are auto-imported and which need an `import`, that zero-argument
  entries are values and `Dict.empty()` is a compile error, what derives (`Eq`,
  `Show`, `Encodable`, `Decodable`) and what doesn't (`Comparable`), and how
  interfaces and encode/decode fit together. Deliberately not a function list —
  that's `jade q api`, and a copy would rot. Every claim in it was checked
  against the compiler.
- The gem now ships `docs/` and `AGENTS.md`, so a project that installs
  jade-lang gets them instead of README links pointing at nothing.

### Changed

- **Decoding a row returned from a port is roughly eight times cheaper.**
  A derived decoder was a composition of combinators rebuilt and walked
  for every row; a profile put 88% of the time inside the interpreter and
  70 allocations on a four-field row. Deriving now emits one node
  carrying every key, its decoder and the constructor, applied once
  rather than curried through a closure per field; the interpreter
  returns values unwrapped, with failures on a sentinel, so nothing
  allocates a `Result` per node; and each descriptor decodes itself
  instead of being matched out of a twenty-branch `case`. A four-field
  row went 9.58 to 1.19 µs and 70 allocations to 5.
- **`Decimal`, `Clock.Instant` and `Calendar.Date` read their text form
  in Ruby** rather than parsing it through Jade-level combinators, which
  cost a fresh decoder, two `Maybe`s and a tuple for every value. The
  text forms are unchanged, so JSON output and existing ports are
  unaffected. One input changes meaning: a trailing exponent marker
  (`"825e-4e"`) used to read as `825e-4`, because splitting on every
  `"e"` dropped the empty trailing piece, and is rejected now.
- **Encoding a value back out to Ruby is cheaper by the same route.** A
  derived record encoder built a pair per field and folded the list back
  into a hash, with an intrinsic lookup for both per field per value; it
  builds the hash directly. `Encodable(Instant)` writes its string in
  Ruby next to the reader that parses it. Handing a four-field struct
  back to a Ruby caller cost 2.26 µs/row over the internal form and now
  costs 0.17 — what a caller waits for and what `Internal` measures have
  converged.
- **`Calendar.from_rata_die` is closed form.** It walked a year at a time
  to find the year, then December backwards to find the month, allocating
  a `Month` and a tuple per step through two twelve-branch `case`
  statements. It is reached from `Clock.to_iso`, `Clock.on_date` and
  `Calendar.add`, so this is not only an interop win — any Jade code
  doing date arithmetic pays it.
- The `case` completion snippet offers one `in` branch per variant instead of
  an `else` fallback. `else` is for matching literals, where exhaustiveness
  isn't available — not the default shape of a `case`.
- **A missing qualified name now suggests the one you meant.** `List.fold_left`
  answers ``help: did you mean `List.fold`?`` instead of a bare "not found" —
  the candidates are the module's exposed values, so the suggestion is drawn
  from what actually exists. Suggestions go through the alias the module was
  imported under (`L.post`, not `Ledger.post`), since that's what the call site
  can say. Local variables, types and constructors already did this;
  module-qualified access was the gap.

### Fixed

- **Operator precedence was lost inside an infix chain's operands.**
  `(1 + 2 * 3) + 0` was 9, `(10 - 4 / 2) + 0` was 3, and
  `id(1 + 2 * 3) + 0` was 9. Shunting-yard ran on a chain's own operators
  but treated every operand as an atom and returned it unfixed, so a
  grouping, a call argument, a lambda body, a ternary branch or a record
  value sitting in a chain kept the shape the parser built — left to
  right, no precedence. Standing alone the same expression was fine,
  which is why `1 + 2 * 3` and `(1 + 2 * 3)` both gave 7 and nothing
  caught it. **This changes generated output for code that hit it**: a
  project that commits generated artifacts and CI-checks them for drift
  will see a diff, and the new bytes are the correct arithmetic.
- **`Clock.on_date` reported the previous day for pre-1970 instants.**
  `Clock.floor_div` subtracted one from the quotient for a negative
  dividend with a remainder — the right correction when `/` truncates
  toward zero, which Jade's doesn't; it already floors, so it floored
  twice. `at_time` was unaffected, so `to_iso(-1)` read
  `"1969-12-30T23:59:59Z"`: the time right, the date a day out. Exact
  midnight was always correct, because the double correction only applies
  when there is a remainder.
- **Anonymous records decoded from the same shape now compare equal.**
  The derived decoder built its constructor from a bare `Data.define`,
  which mints a fresh class each time the decoder is built, so
  `{ x: 1, y: "a" }` decoded twice compared false. It resolves through
  the same interned registry record literals already used. Note this does
  not unify decoded records with *literals* in the general case —
  literals hoist to a per-module constant, so two modules with the same
  shape still get different classes.
- **The tuple decoders no longer build their constructor with
  `Method#curry`.** A curried `Method` built once and called on every
  decode corrupts the heap under GC compaction — a near-null "try to mark
  T_NONE object" crash after enough rows. It is the pattern the
  constructor-curry regression spec exists to prevent; that spec reads
  generated code, so the stdlib's own copy was invisible to it.
- **`Result.on_error` can change the error type**, as its signature has always
  claimed. The `Ok` arm handed back the input rather than rebuilding it, which
  unified the outgoing error type with the incoming one, so
  `Result(Int, String) -> Result(Int, Int)` did not compile. Recovering into a
  different error type is the reason the function takes `e -> Result(a, f)`.
- **A signature no longer renders two distinct type variables as one.** Hover
  reported `Maybe.map : (Maybe(a), (a) -> a) -> Maybe(a)` — a function unable
  to change the element type, which is a different function from the one that
  exists. Variables are identified by an id but print as a name, and nothing
  upstream keeps names distinct; rendering now re-letters a clash instead of
  emitting the same name twice. Declared names are kept where they don't
  collide, so annotated signatures read as written.

- **`docs/stdlib.md` named nine functions that don't exist.** `Char.is_digit`,
  `is_alpha`, `is_alpha_num`, `is_upper`, `is_lower` were renamed to `digit?`,
  `alpha?`, `alpha_numeric?`, `upper?`, `lower?` when predicates took the `?`
  suffix and the doc never followed; `String.contains` is `contains?`,
  `Dict.member` is `member?`, `Tuple.map_first` / `map_second` were never
  implemented, and `Decode.at` doesn't exist (`Decode.index` does). Every
  qualified name in `docs/stdlib.md` and `AGENTS.md` now checks out against the
  registry.

## [0.4.0]

### Changed

- **Port arguments are encoded on the way out**, the mirror of the return value
  being decoded on the way back. A port declared `Instant, Int -> Task(Instant,
  Never)` used to hand Ruby a live `Jade::Clock::Instant` while demanding an ISO
  string back; both sides are now the wire form. **Every argument type needs an
  `Encodable` instance** — a port taking one without it is a compile error
  (``Port `shift` cannot encode argument 1 (`Shape`): no Encodable instance``)
  rather than a value leaking Jade's internals into Ruby. Declare the argument
  as `Decode.Value` to opt out and pass it untouched. A port whose arguments are
  primitives is unaffected; one taking a struct, a `Clock`/`Calendar`/`Decimal`
  type, or a type variable now receives encoded data, so its Ruby side needs
  updating.

### Added

- `Show`, an interface rendering a value the way Jade writes it: `show(B(2))`
  is `"B(2)"`, `show(Point(3, 4))` is `"Point { x: 3, y: 4 }"`, a list shows
  through its elements. Instances ship for the primitives and derive for
  unions, structs and records — including a variant that mixes a type
  parameter with a concrete type. A function shows as `<function>` rather than
  refusing. `Never` has an instance too, so an annotated `Result(a, Never)` —
  what a port-free task returns — is showable; it raises rather than printing
  a plausible string, since it has no values to render.
- `Debug.log(label, value)` prints `label: value` to stderr and returns the
  value untouched, so it drops into a pipeline without changing it.
- `Encodable` and `Decodable` derive for tuples, `Dict` and `Set`, from their
  elements' instances — the same way `List` and `Maybe` already did. The
  combinators (`Encode.tuple`, `Decode.dict`, …) existed all along; nothing
  resolved them, so a `(String, Int)` port argument or a `Task(Dict(k, v), e)`
  arm was rejected for want of an instance. A tuple crosses as a positional
  array, a dict as `[key, value]` pairs, a set as an array that drops
  duplicates on the way back. Adds the two functions the set instances needed,
  `Encode.set` and `Decode.set`.
- `Encodable` and `Decodable` instances for `Decode.Value`, both the identity,
  plus the `Decode.value` and `Encode.value` functions behind them. `Value` is
  the un-decoded value, and it opted out of conversion only as a whole arm or
  argument: `List(Value)`, `Maybe(Value)`, and a struct with a `Value` field
  had no instance to derive from and were rejected at the boundary.
- A parse error inside a `uses`, `interface`, or `implements` block where the
  entries are separated by newlines instead of commas says so, instead of only
  reporting the next entry as an unexpected token.

### Fixed

- `Eq` derives for a union whose variants carry concrete types. `B(1) == B(1)`
  over `type Box = B(Int) | Empty` took the compiler down with a
  `NoMatchingPatternError`; `Just(1) == Just(1)` only worked because `Maybe`'s
  payload is a type parameter. Variants mixing a parameter with a concrete
  type derive too.
- Diagnostic source excerpts are sliced by byte offset. Spans and line starts
  are the lexer's byte offsets, but the excerpt was cut and measured in
  characters, so one multi-byte glyph anywhere earlier in the file shifted every
  later excerpt and its caret — `def notify_channel(…)` printed as
  `f notify_channel(…)`.
- Exhaustiveness checking no longer collapses when the scrutinee is a tuple.
  `case (a, b)` over two `Maybe`s reported `Missing cases: (_, _)` with all four
  arms present, and the `else` that silenced it hid genuinely missing cases from
  then on. Two bugs: a tuple's element types were replaced with fresh type
  variables, and specializing on a constructor dropped the types of every column
  after it. A constructor the first column never mentions is now answered from
  the rows that would have covered it, which is also what keeps a recursive type
  from expanding forever — the recursion guard that used to do that job is gone,
  and with it the false "exhaustive" verdicts it caused on any second column.
- The missing-constructor diagnostic tells you which `exposing` list is missing
  the `(..)`. When the defining module already exposes `Route(..)` and it's the
  importer's `import Routes exposing (Route)` that brought in the type alone, it
  no longer sends you to the wrong file. It also fires for a variant whose name
  differs from its type's (`Home` of `Route`), which previously got no hint.

## [0.3.1]

### Fixed

- A module whose dependency failed to compile is no longer type checked. It
  reached for bindings the broken module never produced and raised through the
  compiler, naming the importer rather than the module at fault, and the
  original error was never reported. Dependents now say which dependency
  failed, and modules broken independently of each other are all still
  reported.
- The load-path line at the top of every compiled entry module appends the
  application's `lib` instead of prepending it. At position 0 it shadowed, for
  the whole process, any gem sharing a name with a directory under `lib` —
  `sidekiq/`, `sentry/`, `warden/`. The line exists so `uses App::Thing` can
  resolve `lib/app/thing.rb`; it never needed to outrank gems.

## [0.3.0]

### Changed

- `jade fmt` keeps blank lines between leading comment blocks. A section
  banner separated from the declaration below it stays separated, where it
  used to be pulled into that declaration's doc comment. **Formatted output
  differs from 0.2.0**, so a format check in CI reports diffs on the first
  run after upgrading.
- `jade q` requires a `jade.json` and reports what to write when there isn't
  one. It previously assumed the source root was the working directory, which
  could not work for a project whose imports come from extension gems — it
  failed later, inside the loader, instead.
- `Compiler::Config#source_root=` takes one root and refuses a list of more
  than one. A list was accepted before but only its first entry was ever
  read.

### Added

- `jade.json` manifest, read by `Jade::Project`, giving tools that run
  outside the application — the CLI, an editor's language server, a codegen
  task — the source roots and extension gems that previously existed only as
  Ruby run at boot. `Compiler::Config` seeds from it, and a `Jade.setup`
  block still wins.
- `Encodable` and `Decodable` derive for unions whose variants take no
  arguments, using the variant name in snake_case as the wire form. A union
  mixing nullary and argument-carrying variants does not derive: adding an
  argument to one variant would otherwise change the encoding of all of them.
- `SqlMapper` derives for unions whose variants each carry exactly one value,
  naming the column after the variant. Inert unless jade-sql is loaded.
- Placeholders in keyed calls: `Point(x: _, y: n)` partially applies the way
  `Point(_, n)` already did. Blanks bind in the order the fields are written.
- `Source` records the root it was loaded from, so an application module and
  one shipped by an extension gem can be told apart without a name list.
- `UsageAnalysis::Reference` records the declaration each reference was made
  from, including references with no source range and those inside an
  `implements` block.

### Fixed

- An interface method can be referenced as a value where the expected type
  determines the instance. `Decode.field("k", Decode.decoder)` type-checked
  and then failed in codegen, because the method's constraint named a
  variable that appeared in nothing and so could never be bound.
- A constraint that resolves to a concrete type is discharged rather than
  dropped when a binding is generalized. An interface method referenced
  outside an argument position previously compiled to a bare name and failed
  at runtime.
- Deriving reports which type it could not derive instead of raising through
  the compiler. A struct with one un-derivable field took the whole run down
  with a Ruby backtrace, which `tolerant: true` did not contain.
- `jade fmt` no longer drops comments. A comment above the first declaration
  in a module attached to a node nothing renders, so a module's first
  declaration could never carry a doc comment.
- A type sharing its name with its module no longer generates code that
  resolves the wrong constant.

## [0.2.0]

### Added

- `Decimal` stdlib module: exact base-10 decimals (`coefficient * 10 ^
  exponent`) for money and rates without `Float` rounding. Opaque type built
  with `of(coeff, exp)`, `scaled(unscaled, scale)`, or `parse("0.0825")`;
  arithmetic via `Numeric` (`+` `-` `*` `/`) plus `div` (scaled, half-up),
  `round`, `to_i`, `to_float`, `coefficient`, `exponent`. Decodes/encodes to a
  `<mantissa>e<exponent>` JSON string. (Supersedes jade-sql's `Sql.Decimal`.)

## [0.1.1]

### Fixed

- Generated constructors no longer use Ruby's `Method#curry`, which corrupts
  the heap under GC compaction (an intermittent near-null SIGSEGV,
  "try to mark T_NONE object") when an auto-derived record decoder builds a
  constructor once and calls it on every decode. Construction now goes through
  a GC-safe `Jade::Runtime.curry` (plain procs + an array). Surfaced as a
  segfault decoding records with non-specializable fields (e.g. `Calendar.Date`)
  at volume.

## [0.1.0]

Initial release.

- Functional, type-safe language that compiles to readable Ruby.
- Hindley–Milner type inference with union types, records, and pattern
  matching.
- Standard library (`Maybe`, `Result`, `List`, `String`, `Dict`, and more).
- Interfaces with instance resolution (`Eq`, `Comparable`).
- Ruby interop with typed boundaries (`uses ... with`).
- `jade` CLI dispatcher: `fmt`, `lsp`, `q`.
- Language server and headless query interface for editor/agent tooling.

[Unreleased]: https://github.com/agustinrhcp/jade/compare/v0.6.0...HEAD
[0.6.0]: https://github.com/agustinrhcp/jade/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/agustinrhcp/jade/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/agustinrhcp/jade/compare/v0.3.1...v0.4.0
[0.3.1]: https://github.com/agustinrhcp/jade/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/agustinrhcp/jade/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/agustinrhcp/jade/compare/v0.1.1...v0.2.0
[0.1.1]: https://github.com/agustinrhcp/jade/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/agustinrhcp/jade/releases/tag/v0.1.0
