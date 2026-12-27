require 'json'
require 'jade/stdlib/intrinsics'
require 'jade/stdlib/text'

module Jade
  module Stdlib
    module Encode
      extend Intrinsics

      import Maybe
      import List
      import Tuple
      import Dict
      import Set

      interface(
        'Encodable',
        'a',
        { 'encoder' => 'a -> Value' },
      )

      # Primitives

      function('string', { s: 'String' }, 'Value') { it.dup }
      function('int', { i: 'Int' }, 'Value') { it }
      function('float', { f: 'Float' }, 'Value') { it.to_f }
      function('bool', { b: 'Bool' }, 'Value') { it }
      function('null', {}, 'Value') { nil }

      # A `Value` is already encoded, so its encoder is identity. Ports and
      # boundaries take it as the opt-out; the instance is what carries that
      # through `List(Value)` and friends.
      function('value', { v: 'Value' }, 'Value') { it }

      # Structural

      function(
        'nullable',
        { encoder: 'a -> Value', maybe: 'Maybe(a)' },
        'Value',
      ) { |encoder, maybe|
        case maybe
        in Jade::Maybe::Just[v] then encoder.call(v)
        in Jade::Maybe::Nothing then nil
        end
      }

      function(
        'list',
        { encoder: 'a -> Value', items: 'List(a)' },
        'Value',
      ) { |encoder, items|
        items.map { encoder.call(it) }
      }

      # Dict encodes as a list of `[k_encoded, v_encoded]` pairs — JSON
      # objects only support String keys, so list-of-pairs is the only
      # shape that survives non-String key types round-trip.
      function(
        'dict',
        { k_enc: 'k -> Value', v_enc: 'v -> Value', dict: 'Dict(k, v)' },
        'Value',
      ) { |k_enc, v_enc, dict|
        dict.entries.map { |k, v| [k_enc.call(k), v_enc.call(v)] }
      }

      # A set is its elements, in insertion order, with no duplicates —
      # the same shape a list encodes to.
      function(
        'set',
        { encoder: 'a -> Value', set: 'Set(a)' },
        'Value',
      ) { |encoder, set|
        set.entries.keys.map { encoder.call(it) }
      }

      function(
        'object',
        { pairs: 'List(Tuple2(String, Value))' },
        'Value',
      ) { |pairs|
        pairs
          .each_with_object({}) { |pair, acc| acc[pair._1] = pair._2 }
      }

      function(
        'field',
        { key: 'String', encoder: 'a -> Value', value: 'a' },
        'Tuple2(String, Value)',
      ) { |key, encoder, value|
        Jade::Tuple::Tuple2[key.dup, encoder.call(value)]
      }

      function(
        'encode_to_string',
        { value: 'Value' },
        'String',
      ) { |value|
        JSON.generate(value)
      }

      # Produces `[name, *args]` — the `[name, ...args]`-shape that
      # boundary Task outcomes use, here generalised so users can encode
      # their own union variants through the same shape. Pair with
      # Decode.type_ + Decode.variant on the decode side.
      function(
        'variant',
        { name: 'String', args: 'List(Value)' },
        'Value',
      ) { |name, args| [name, *args] }

      function(
        'tuple',
        { a_enc: 'a -> Value', b_enc: 'b -> Value', t: 'Tuple2(a, b)' },
        'Value',
      ) { |a_enc, b_enc, t| [a_enc.call(t._1), b_enc.call(t._2)] }

      function(
        'tuple3',
        { a_enc: 'a -> Value', b_enc: 'b -> Value', c_enc: 'c -> Value', t: 'Tuple3(a, b, c)' },
        'Value',
      ) { |a_enc, b_enc, c_enc, t| [a_enc.call(t._1), b_enc.call(t._2), c_enc.call(t._3)] }

      function(
        'tuple4',
        {
          a_enc: 'a -> Value', b_enc: 'b -> Value',
          c_enc: 'c -> Value', d_enc: 'd -> Value',
          t: 'Tuple4(a, b, c, d)',
        },
        'Value',
      ) { |a_enc, b_enc, c_enc, d_enc, t|
        [a_enc.call(t._1), b_enc.call(t._2), c_enc.call(t._3), d_enc.call(t._4)]
      }

      # Constrained — picks the encoder via Encodable.

      function(
        'encode',
        { x: 'a' },
        'Value',
        constraints: [['Encode.Encodable', 'a']],
        body: Symbol::DerivedFunction.new(
          params: ['x'],
          body: [:call,
            [:impl_arg, 0, 'encoder'],
            [[:var, 'x']],
          ],
        ),
      )

      # Primitive Encodable impls.

      implementation('Encodable', 'Basics.Int',    'encoder' => 'int')
      implementation('Encodable', 'Basics.Float',  'encoder' => 'float')
      implementation('Encodable', 'Basics.Bool',   'encoder' => 'bool')
      implementation('Encodable', 'String.String', 'encoder' => 'string')
      implementation('Encodable', 'Decode.Value',  'encoder' => 'value')

      # Registered here because Clock imports Encode, so the instance
      # cannot live the other way round. `Stdlib::Text` writes the string.
      function('instant', { i: 'a' }, 'Value', private: true) { |i|
        Stdlib::Text.from_instant(i)
      }

      implementation('Encodable', 'Clock.Instant', 'encoder' => 'instant')
    end
  end
end
