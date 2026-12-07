/** expr-dump is MIT licensed, see /LICENSE. */
namespace HTL\ExprDump\Tests;

use namespace HH\Lib\{Math, Str, Vec};
use namespace HTL\{ExprDump, HH4Shim, TestChain};
use namespace HTL\ExprDump\_Private;
use type TypeAssertionException, UnexpectedValueException, stdClass;
use function HTL\Expect\{expect, expect_invoked};
use function bin2hex, hex2bin, pack, unpack, var_export_pure;
use const INF;

<<TestChain\Discover>>
function dump_test(TestChain\Chain $chain)[]: TestChain\Chain {
  $options = shape(
    'custom_dumpers' => dict[
      'bool' => ($v)[] ==> 'intercepted('.($v as bool ? 'true' : 'false').')',
      (string)MyOpaqueInt::class => ($v)[] ==> 'opaque_int('.$v as int.')',
    ],
    'enum_definitions' => vec[ExprDump\EnumDefinition::create(MyEnum::class)],
    'shape_key_namer' => ($parent, $key)[] ==> {
      $const = '\\'.(string)MyClass::class.'::';

      if ($parent === 'HTL\\ExprDump\\Tests\\MyShape') {
        return dict<arraykey, string>[
          MyClass::SOME_CONSTANT => $const.'SOME_CONSTANT',
          MyClass::SOME_OTHER_CONSTANT => $const.'SOME_OTHER_CONSTANT',
        ][$key];
      }

      return null;
    },
  );

  return $chain->group(__FUNCTION__)
    ->testWith2Params(
      'test_integer_boundaries',
      () ==> vec[
        tuple(Math\INT64_MIN, '(-1 << 63)'),
        tuple(Math\INT64_MIN + 1, '-9223372036854775807'),
        tuple(Math\INT64_MAX, '9223372036854775807'),
        tuple(0, '0'),
      ],
      ($value, $expression) ==> {
        expect(ExprDump\dump<int>($value))->toEqual($expression);
        expect(ExprDump\dump<num>($value))->toEqual($expression);
        expect(ExprDump\dump<arraykey>($value))->toEqual($expression);
        expect(ExprDump\dump<mixed>($value))->toEqual($expression);
        expect(ExprDump\dump<dict<int, vec<int>>>(dict[$value => vec[$value]]))
          ->toEqual('dict['.$expression.' => vec['.$expression.']]');
        expect(ExprDump\dump<mixed>(dict[$value => vec[$value]]))
          ->toEqual('dict['.$expression.' => vec['.$expression.']]');
        expect(ExprDump\dump<keyset<int>>(keyset[$value]))
          ->toEqual('keyset['.$expression.']');
      },
    )
    ->testWith3Params(
      'test_float_expressions_preserve_bits',
      () ==> vec[
        tuple('0000000000000000', '0.0', 0.0),
        tuple('8000000000000000', '(-1.0 * 0.0)', (-1.0 * 0.0)),
        tuple('3ff0000000000000', '1.0', 1.0),
        tuple('bff0000000000000', '-1.0', -1.0),
        tuple('400199999999999a', '2.2', 2.2),
        tuple('3fb999999999999a', '0.1', 0.1),
        tuple('3ff3c0ca428c59fb', '1.2345678901234567', 1.2345678901234567),
        tuple('3ff0000000000001', '1.0000000000000002', 1.0000000000000002),
        tuple('3fefffffffffffff', '9.9999999999999989E-1', 9.9999999999999989E-1),
        tuple('0000000000000001', '4.9406564584125E-324', 4.9406564584125E-324),
        tuple('8000000000000001', '-4.9406564584125E-324', -4.9406564584125E-324),
        tuple(
          '000fffffffffffff',
          '2.2250738585072009E-308',
          2.2250738585072009E-308,
        ),
        tuple(
          '0010000000000000',
          '2.2250738585072014E-308',
          2.2250738585072014E-308,
        ),
        tuple(
          '7fefffffffffffff',
          '1.7976931348623157E+308',
          1.7976931348623157E+308,
        ),
        tuple(
          'ffefffffffffffff',
          '-1.7976931348623157E+308',
          -1.7976931348623157E+308,
        ),
        tuple('4340000000000000', '9.0071992547409920E+15', 9.0071992547409920E+15),
        tuple('7ff0000000000000', '\INF', INF),
        tuple('fff0000000000000', '-\INF', -INF),
      ],
      ($bits, $expression, $literal) ==> {
        $bytes = reorder_double_bytes(hex2bin($bits) as string);
        $value = unpack('d', $bytes)
          |> HH4Shim\to_mixed($$) as dict<_, _>
          |> $$[1] as float;
        expect(ExprDump\dump<float>($value))->toEqual($expression);
        expect(ExprDump\dump<num>($value))->toEqual($expression);
        expect(ExprDump\dump<mixed>($value))->toEqual($expression);
        $bytes = reorder_double_bytes(pack('d', $literal) as string);
        expect(bin2hex($bytes))->toEqual($bits);
      },
    )
    ->testWith2Params(
      'test_nan_values_are_emitted_as_nan',
      () ==> vec[
        tuple('7ff8000000000000', '\NAN'),
        tuple('7ff8000000000001', '\NAN'),
        tuple('fff8000000000000', '\NAN'),
        tuple('7ff0000000000001', '\NAN'),
      ],
      ($bits, $expected) ==> {
        $bytes = reorder_double_bytes(hex2bin($bits) as string);
        $value = unpack('d', $bytes)
          |> HH4Shim\to_mixed($$) as dict<_, _>
          |> $$[1] as float;
        expect(Math\is_nan($value))->toEqual(true);
        expect(ExprDump\dump<float>($value))->toEqual($expected);
      },
    )
    ->testWith3Params(
      'test_the_cases',
      () ==>
        vec[
          // Simple, but with bool intercepted via the custom_dumpers.
          create_test_case<vec<mixed>>(
            $options,
            vec[1, 2.2, '3', false, null],
            "vec[1, 2.2, '3', intercepted(false), null]",
          ),

          // Everybody loves the special float values...
          create_test_case<vec<float>>(
            $options,
            vec[INF, -INF, Math\NAN],
            'vec[\INF, -\INF, \NAN]',
          ),

          // In case of duplicate enum values, the last enumerator is chosen.
          create_test_case<keyset<MyEnum>>(
            $options,
            keyset[MyEnum::ONE_INT, MyEnum::ONE_STR],
            'keyset['.
            '\HTL\ExprDump\Tests\MyEnum::ANOTHER_ONE_INT, '.
            '\HTL\ExprDump\Tests\MyEnum::ONE_STR'.
            ']',
          ),

          // You are able to intercept your type aliases.
          create_test_case<dict<int, MyOpaqueInt>>(
            $options,
            dict[1 => opaque_int(1)],
            'dict[1 => opaque_int(1)]',
          ),

          // If type information is not provided, for example
          // in the `...` of a shape, the dumper for untyped values is used.
          create_test_case<MyShape>(
            $options,
            shape(
              MyClass::SOME_CONSTANT => MyEnum::ANOTHER_ONE_INT,
              MyClass::SOME_OTHER_CONSTANT => MyEnum::ONE_INT,
            ),
            'shape('.
            '\HTL\ExprDump\Tests\MyClass::SOME_CONSTANT => \HTL\ExprDump\Tests\MyEnum::ANOTHER_ONE_INT, '.
            '\HTL\ExprDump\Tests\MyClass::SOME_OTHER_CONSTANT => 1'.
            ')',
          ),

          // All the flavors of shape optionality.
          create_test_case<shape(
            'required' => int,
            ?'optional' => int,
            'nullable' => ?int,
            ?'illusive' => ?int,
            /*_*/
          )>(
            $options,
            shape('required' => 1, 'nullable' => null, 'illusive' => 3),
            "shape('required' => 1, 'nullable' => null, 'illusive' => 3)",
          ),

          // The dumper for untyped values only knows about the runtime value,
          // so it can't distinguish between shape <-> dict / tuple <-> vec.
          create_test_case<shape(...)>(
            $options,
            shape('pos' => shape('x' => 1, 'y' => 2)),
            "shape('pos' => dict['x' => 1, 'y' => 2])",
          ),

          create_test_case<(int, int)>($options, tuple(1, 1), 'tuple(1, 1)'),

          // Tuples are not just vecs...
          create_test_case<(?int, ?string, arraykey, num, null)>(
            $options,
            tuple(1, null, 'example', 4.2, null),
            "tuple(1, null, 'example', 4.2, null)",
          ),

          // vec_or_dict picks either vec or dict, depending on the runtime value.
          create_test_case<vec<vec_or_dict<int, string>>>(
            $options,
            vec[dict[1 => '3'], vec['6']],
            "vec[dict[1 => '3'], vec['6']]",
          ),

          // Putting it all together, mostly checking for recursively correct stuff.
          create_test_case<shape(
            'dict' => dict<MyEnum, MyOpaqueInt>,
            'keyset' => keyset<MyEnum>,
            'vec' => vec<MyOpaqueInt>,
            'tuple' => (mixed, MyOpaqueInt),
            'nesting_galore' =>
              (shape('deeper' => vec<dict<string, (keyset<MyEnum>)>>/*_*/)),
            /*_*/
          )>(
            $options,
            shape(
              'dict' => dict[MyEnum::ONE_STR => opaque_int(5)],
              'keyset' => keyset[MyEnum::ONE_STR],
              'vec' => vec[opaque_int(5)],
              'tuple' => tuple(2.2, opaque_int(3)),
              'nesting_galore' => tuple(
                shape(
                  'deeper' => vec[dict['and' => tuple(keyset[MyEnum::ONE_STR])]],
                ),
              ),
            ),
            'shape('.
            "'dict' => dict[\HTL\ExprDump\Tests\MyEnum::ONE_STR => opaque_int(5)], ".
            "'keyset' => keyset[\HTL\ExprDump\Tests\MyEnum::ONE_STR], ".
            "'vec' => vec[opaque_int(5)], ".
            "'tuple' => tuple(2.2, opaque_int(3)), ".
            "'nesting_galore' => tuple(shape('deeper' => vec[dict['and' => tuple(keyset[\HTL\ExprDump\Tests\MyEnum::ONE_STR])]]))".
            ')',
          ),
        ],
      ($value, $dumper, $expected) ==> {
        $dumper as _Private\TypedDumperShell<_>;
        expect(
          $dumper->dumpUntypedForUnitTest__DO_NOT_USE($value)
            |> Str\replace($$, "\n", ''),
        )->toEqual($expected);
      },
    )
    ->testWith2Params(
      'test_vec_or_dict_shorthand',
      () ==> vec[
        tuple(vec[], 'vec[]'),
        tuple(vec[1, 2], 'vec[1, 2]'),
        tuple(dict[], 'dict[]'),
        tuple(dict[3 => 4, 'key' => 5], "dict[3 => 4, 'key' => 5]"),
      ],
      ($value, $expected) ==> {
        $short = ExprDump\create_dumper<vec_or_dict<int>>(shape());
        $explicit = ExprDump\create_dumper<vec_or_dict<arraykey, int>>(shape());
        expect(Str\replace($short->dump($value), "\n", ''))
          ->toEqual($expected);
        expect(Str\replace($explicit->dump($value), "\n", ''))
          ->toEqual($expected);
        expect(
          ExprDump\dump<vec<vec_or_dict<int>>>(vec[$value])
            |> Str\replace($$, "\n", ''),
        )
          ->toEqual('vec['.$expected.']');
      },
    )
    ->testWith2Params(
      'test_shape_keys_ignore_value_dumpers',
      () ==> vec[
        tuple('string', 'key'),
        tuple('mixed', 'key'),
        tuple('string', "quote'and\\slash"),
        tuple('mixed', "quote'and\\slash"),
      ],
      ($type, $key) ==> {
        $options = shape(
          'custom_dumpers' => dict[
            $type => ($_)[] ==> "str('value')",
          ],
        );
        $value = shape('key' => 'value');
        if ($key === 'key' && $type === 'string') {
          $expression = ExprDump\dump<shape('key' => string /*_*/)>(
            $value,
            $options,
          );
        } else {
          $expression = ExprDump\dump<shape(...)>(
            dict[$key => 'value'] as shape(...),
            $options,
          );
        }
        $prefix = 'shape('.(var_export_pure($key) as string).' => ';
        expect($expression)->toEqual($prefix."str('value'))");
      },
    )
    ->test('test_vec_or_dict_custom_dumpers', () ==> {
      $options = shape(
        'custom_dumpers' => dict[
          'arraykey' => ($_)[] ==> "'custom_key'",
          'int' => ($_)[] ==> '42',
        ],
      );
      expect(ExprDump\dump<vec_or_dict<int>>(dict['key' => 1], $options))
        ->toEqual("dict['custom_key' => 42]");
      expect(ExprDump\dump<vec_or_dict<arraykey, int>>(
        dict['key' => 1],
        $options,
      ))->toEqual("dict['custom_key' => 42]");
      expect(ExprDump\dump<vec_or_dict<int>>(vec[1], $options))
        ->toEqual('vec[42]');
      expect(ExprDump\dump<vec_or_dict<arraykey, int>>(vec[1], $options))
        ->toEqual('vec[42]');
      expect(ExprDump\dump<vec_or_dict<int>>(
        dict['key' => 1],
        shape('custom_dumpers' => dict['vec_or_dict' => ($_)[] ==> 'custom']),
      ))->toEqual('custom');
    })
    ->testWith2Params(
      'test_vec_or_dict_rejects_unsupported_arities',
      () ==> vec[tuple(vec[], 0), tuple(vec[1, 2, 3], 3)],
      ($arguments, $count) ==> {
        // Invalid arities cannot be spelled as public Hack types.
        $visitor = new _Private\DumperVisitor(
          dict[],
          null,
          dict[],
          ($_, $_)[] ==> null,
        );
        $inner = Vec\map($arguments, $_ ==> _Private\IntDumper::instance());
        expect_invoked(
          () ==> $visitor->vecOrDict(_Private\DumperVisitor::EMPTY_ALIAS, $inner),
        )->toHaveThrown<UnexpectedValueException>(Str\format(
          'Expected one or two vec_or_dict type arguments, got %d.',
          $count,
        ));
      },
    )
    ->testWith2Params(
      'test_tuple_length_errors',
      () ==> vec[
        tuple(vec[], 0),
        tuple(vec[1], 1),
        tuple(vec[1, 2, 3], 3),
      ],
      ($value, $actual_length) ==> {
        $dumper = ExprDump\create_dumper<(int, int)>(shape());
        $dumper as _Private\TypedDumperShell<_>;
        expect_invoked(
          () ==> $dumper->dumpUntypedForUnitTest__DO_NOT_USE($value),
        )->toHaveThrown<TypeAssertionException>(
          Str\format(
            'Expected tuple of length 2, got a vec<_> of length %d.',
            $actual_length,
          ),
        );
      },
    )
    ->test('test_enum_not_provided', () ==> {
      expect_invoked(() ==> ExprDump\create_dumper<MyEnum>(shape()))
        ->toHaveThrown<UnexpectedValueException>(
          'Missing enum definition for: HTL\\ExprDump\\Tests\\MyEnum',
        );
    })
    ->test('test_newtype_not_provided', () ==> {
      expect_invoked(() ==> ExprDump\create_dumper<MyOpaqueInt>(shape()))
        ->toHaveThrown<UnexpectedValueException>(
          'Missing custom dumper for: HTL\\ExprDump\\Tests\\MyOpaqueInt',
        );
    })
    ->test('test_class_constant_with_int_value_must_be_named', () ==> {
      expect_invoked(
        () ==> ExprDump\dump<shape(...)>(shape(MyClass::SOME_CONSTANT => 3)),
      )
        ->toHaveThrown<UnexpectedValueException>(
          'The key 1 in shape() [<unnamed-shape>] has type int '.
          'and the shape namer did not resolve to a class constant.',
        );

      expect_invoked(
        () ==> ExprDump\dump<OpenShape>(shape(MyClass::SOME_CONSTANT => 3)),
      )
        ->toHaveThrown<UnexpectedValueException>(
          'The key 1 in shape() [HTL\\ExprDump\\Tests\\OpenShape] has type int '.
          'and the shape namer did not resolve to a class constant.',
        );
    })
    ->test('test_class_constant_with_string_value_decays_silently', () ==> {
      expect(ExprDump\dump<shape(...)>(shape(MyClass::SOME_STRING_CONSTANT => 3)))
        ->toEqual("shape('str' => 3)");
    })
    ->test('test_undumpable_values_throw_an_exception', () ==> {
      expect_invoked(() ==> ExprDump\dump<vec<mixed>>(vec[new stdClass()]))
        ->toHaveThrown<UnexpectedValueException>(
          'Unable to dump type without specific instructions: stdClass',
        );
    })
    ->testWith3Params(
      'test_circular_references_are_made_harmless_with_a_weakref',
      () ==> vec[
        create_test_case<dict<int, dynamic>>(
          $options,
          dict[1 => 2 as dynamic],
          'dict[1 => 2]',
        ),
        create_test_case<vec<mixed>>($options, vec[1], 'vec[1]'),
        create_test_case<shape(...)>(
          $options,
          shape('a' => 1),
          "shape('a' => 1)",
        ),
        create_test_case<(?nonnull)>($options, tuple(6), 'tuple(6)'),
      ],
      ($value, $dumper, $expected)[write_props] ==> {
        $dumper as _Private\TypedDumperShell<_>;
        expect($dumper->dumpUntypedForUnitTest__DO_NOT_USE($value))->toEqual($expected);

        // This method is not available on the TypedDumper interface.
        // When you release the TypedDumper, the whole thing is cleaned up.
        // In order to demonstrate this, I'll drop the reference to the keep-alive.
        // The WeakUntypedDumper can now be cleaned up, since it looks like the
        // TypedDumper has gone out of scope.
        // If I now call `->dump()` again, the WeakUntypedDumper throws, noting that
        // it expected the WeakRef to still be alive for as long as it is reachable.
        // This should never happen, except for when you mess in the internals.
        $dumper->dropTheReferenceToTheDumperForUntypedValues__DO_NOT_USE();
        expect_invoked(
          () ==> $dumper->dumpUntypedForUnitTest__DO_NOT_USE($value),
        )->toHaveThrown<InvariantException>(
          'This HTL\\ExprDump\\_Private\\WeakUntypedDumper should have still been alive.',
        );
      },
    );
}

// Convert between big-endian fixture bytes and native double byte order.
function reorder_double_bytes(string $bytes)[]: string {
  return bin2hex(pack('d', 1.0) as string) === '3ff0000000000000'
    ? $bytes
    : Str\reverse($bytes);
}

function create_test_case<reify T>(
  ExprDump\DumpOptions $options,
  T $expression,
  string $expected,
)[]: (T, ExprDump\Dumper<T>, string) {
  return tuple($expression, ExprDump\create_dumper<T>($options), $expected);
}
