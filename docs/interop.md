# Interop with Ruby

Jade has no implicit side effects. All interaction with the outside world goes
through `uses` blocks, and every port returns a `Task`.

## Declaring a port

The `uses` block declares the boundary types; the names come into scope
unqualified. **Declarations are separated by commas** — a newline alone ends
the block, so a second entry without a comma before it reads as a parse error
(`Unexpected token "entries", expected end`).

A port takes as many arguments as its type says: `A, B -> Task(…)` is a
two-argument port, called `entries(key, limit)`. Parenthesising the arguments
means something else — `(A, B) -> Task(…)` is a *one*-argument port taking a
tuple, called `entries((key, limit))`.

```jade
module Store exposing (page)

uses KeyValue with
  members : String -> Task(List(String), String),
  entries : String, Int -> Task(List(String), String)
end


def page(key: String) -> Task(List(String), String)
  entries(key, 20)
end
```

On the Ruby side, register the port with `Jade::Port`. The block receives a
helper `t` for `t.ok(value)` / `t.err(error)`, then one parameter per declared
argument:

```ruby
module KeyValue
  extend Jade::Port

  task :members do |t, key|
    t.ok(REDIS.smembers(key))
  end

  task :entries do |t, key, limit|
    t.ok(REDIS.lrange(key, 0, limit - 1))
  end
end
```

The block must return `t.ok(value)` or `t.err(error)` — never another `Task`.
Composition (`map`, `and_then`, `sequence`) lives in Jade. (Pick a port module
name that doesn't shadow a Ruby constant you rely on — `task :members` defines
`KeyValue.members`.)

## Naming what a port does

Because every effect goes through a port, the set of ports a function can
reach is what it can cause to happen in the outside world. `as` gives that a
name worth reading:

```jade
uses JadeSql::Runtime with
  port_execute_many as read          : (String, List(Value)) -> Task(List(a), SqlError),
  port_execute_one  as (read, write) : (String, List(Value)) -> Task(a, SqlError),
  port_notify       as Infra.Mail.send : String -> Task(Bool, NotifyError)
end
```

A bare tag is qualified by the module that declares the port, so `read` inside
module `Sql` is the capability `Sql.read`. That is what keeps two gems from
colliding on `read` without anyone maintaining a list of capability names.
Write it qualified to name someone else's.

A port may carry several tags — `port_execute_one` backs both `fetch_one` and
`insert … returning`, so a single tag would lie. **More than one must be
parenthesised**, because commas already separate the declarations in a `uses`
block: `foo as read, bar : T` is ambiguous, since `bar` is both a legal bare
tag and a legal next port name.

Tags carry no semantics. They do not affect type checking, codegen or
dispatch, and an untagged port is not an untracked one — it reads as its own
qualified name (`KeyValue.members`). Tagging only changes how the effect is
*named*, never whether it is *seen*.

A tag is a claim by whoever declared the port. Nothing verifies that the Ruby
behind `now_raw as time` doesn't also write files; trusting a tag is trusting
the gem that shipped it, the same trust you extended by bundling it.

## Saying what a function uses

A signature may list the effects its function reaches:

```jade
def load_refs(book_id: Uuid) -> Task(Refs, AppError)
  uses Sql.read, Sql.write

  ...
end
```

The line is optional, and the compiler works the effects out either way. When
the line is there it has to match: an effect it leaves out is a compile error,
and so is one it lists that the function never reaches. The error shows how the
function gets there:

```
`load_refs` reaches `Sql.write`, but its `uses` does not list it
  = note: it gets there through Envelope.insert -> JadeSql::Runtime.port_execute
```

`uses ()` says there are none. It can also go on the module line, where it
covers every function and implementation in the file. The module line only takes
`uses ()`, never a list:

```jade
module Domain.Ledger.Decide exposing (decide) uses ()
```

No line means nobody wrote it down, not that there are no effects.

- Names are the tags above, always qualified. An untagged port goes by its Ruby
  name, `KeyValue.members`.
- Naming a function counts as reaching what it reaches, so passing a callback
  charges the function that passes it.
- `Task.run` hides nothing: the port behind it is still reached.
- A call through an interface is charged for the implementation it uses, and so
  is `a < b` or `List.sort(xs)`, which run your `compare`.
- A generic function leaves that choice to its caller, and the caller is charged.
  `uses ()` on one says it adds no effects of its own.
- When the choice is hidden, the call is charged for more than it runs. A
  function that takes an implementation counts all of its functions, and
  comparing a list of a type variable counts every `==` in sight.

## What crosses the boundary

A port is the same boundary as a Jade function called from Ruby, pointed the
other way, and it converts in both directions: **arguments are encoded on the
way out, and the return value is decoded on the way back**. Ruby sees wire
values — strings, numbers, hashes, arrays — never Jade's internal
representation.

```jade
uses Scheduling with
  shift_months : Instant, Int -> Task(Instant, Never)
end
```

```ruby
module Scheduling
  extend Jade::Port

  task :shift_months do |t, iso, months|
    # iso is "2026-08-01T12:00:00Z", not a Jade::Clock::Instant
    t.ok(Time.iso8601(iso).then { |at| (at << -months).iso8601 })
  end
end
```

Every argument type therefore needs an `Encodable` instance, the same way every
`Task` arm needs a `Decodable` one. A type with neither is a compile error
naming the argument:

```
Port `shift_months` cannot encode argument 1 (`Shape`): no Encodable instance
```

Declare the argument as `Decode.Value` to opt out and hand Ruby the value
untouched — the arg-side counterpart of a `Decode.Value` return arm. `Value` has
instances on both sides, so the opt-out holds when it's nested too: a
`List(Value)` argument, or a struct with a `Value` field, crosses element by
element with each one left alone.

## Calling Jade from Ruby

An exposed function gets two callable forms:

```ruby
# Boundary form — args decoded, return encoded, Task runs eagerly
Store.page("recent")     # => ["ok", ["a", "b"]]
Store.page!("recent")    # => ["a", "b"]   (bang form unwraps, raises on err)

# Internal form — keeps the Task as a value you can compose
task = Store::Internal.page("recent")
task.run                 # => Jade::Result::Ok[["a", "b"]]
```

At the boundary, Ruby values are **decoded into Jade values** on the way in and
**encoded back to Ruby** on the way out. For `Task` functions the ok-arm decoder
runs against whatever the port returned, so a signature like `Task(User, String)`
keeps its declared error type — you don't thread a separate `DecodeError`
through every call.

## When a function is callable from Ruby

The unit here is the **function**, not the type. A function is exposed to Ruby
only when **all of its parameters are `Decodable` and its return type is
`Encodable`**. If any parameter can't be decoded, or the return can't be
encoded, that whole function isn't exposed — it compiles fine and its `Internal`
form still works, but calling the public `Module.fn` from plain Ruby raises
`Jade::Interop::NotExposed`. The error names the part that disqualified it
(e.g. `argument 1 of type Shape has no Decodable instance`).

What takes a function out of Ruby's reach is a parameter or return type with no
`Decodable` / `Encodable` instance — a function value, an unbound type variable,
or a custom union you haven't given an instance.

If a port returns something that doesn't decode to the declared type, the
boundary raises `Jade::Interop::DecodeError`. This is on purpose: a port
returning the wrong shape is a programming bug, not a runtime condition to
recover from, so the boundary raises rather than pass on a malformed value.

```jade
module Users exposing (fetch)

struct User = {
  id: Int,
  name: String
}


uses Backend with
  raw_fetch : Int -> Task(User, String)
end


def fetch(id: Int) -> Task(User, String)
  raw_fetch(id)
end
```

```ruby
module Backend
  extend Jade::Port

  task :raw_fetch do |t, id|
    t.ok({ name: "Paul" })   # oops — missing :id
  end
end

Users.fetch(1)
# => raises Jade::Interop::DecodeError:
#    Port returned a value that failed to decode at value: missing field `id` ({name: "Paul"})
```

The Jade caller never sees a malformed `User` — the bug is caught at the entry
point, and the error arm (here `String`) stays meaningful for real failures.

## Reading a rejection

A value that does not cross is reported at the path where it went wrong,
starting from the call the Ruby caller made:

```
Shop.price(item).cents: expected Int, got String ("lots")
Shop.total(items)[0].cents: missing field `cents`
```

`missing field` means the key was absent, as opposed to present and holding
something of the wrong type. Only the failing call pays for any of this: the
path segments are constants in the generated code, and the index of a bad
element is searched for only once an element has failed.

## What the compiled boundary looks like

For a function with a primitive argument:

```jade
module Sample exposing (absolute)

def absolute(n: Int) -> Int
  n < 0 ? 0 - n : n
end
```

the compiler emits:

```ruby
module Sample
  extend self

  module Internal
    extend self

    def absolute(n)
      if ((n < 0))
        (0 - n)
      else
        n
      end
    end
  end

  def self.absolute(n)
    Internal.absolute(
      Jade::Interop::Boundary.arg("Sample.absolute(n)") { Jade::Interop::Boundary.integer("Int", n) },
    )
  end
end
```

Two surface methods — `Internal.absolute` (pure) and `self.absolute` (the
boundary). `Int` has a specialized fast-path coercion; richer types decode
through cached `Decode` constants instead. Either way the boundary work is
visible in the file, not hidden inside a runtime hook.
