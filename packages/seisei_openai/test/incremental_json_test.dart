import 'dart:convert';

import 'package:seisei_openai/src/partial_json.dart';
import 'package:test/test.dart';

void main() {
  test('keeps earlier fields across arbitrarily long keys and spaces', () {
    final parser = PartialJsonParser();
    final key = 'x' * 256;
    expect(parser.add('{"a":1,"$key'), {'a': 1});
    expect(parser.add('":${' ' * 128}nu'), {'a': 1});
    expect(parser.add('ll}'), {'a': 1, key: null});
  });

  test(
    'retains the last usable scalar through incomplete escapes and exponents',
    () {
      final parser = PartialJsonParser();
      expect(parser.add(r'["a\u0'), ['a']);
      expect(parser.add(r'041\\u","'), [r'aA\u', '']);
      expect(parser.add('",-2.'), [r'aA\u', '', -2]);
      expect(parser.add('5e-'), [r'aA\u', '', -2.5]);
      expect(parser.add('2]'), [r'aA\u', '', -0.025]);
    },
  );

  test('shares closed subtrees without changing earlier previews', () {
    final parser = PartialJsonParser();
    final first = parser.add('[{"a":[]},{"b":"x')! as List<Object?>;
    final second = parser.add('y"}]')! as List<Object?>;
    expect(second.first, same(first.first));
    expect(first.last, {'b': 'x'});
    expect(second.last, {'b': 'xy'});
    expect(first.clear, throwsUnsupportedError);
    expect(
      (first.first! as Map<Object?, Object?>).clear,
      throwsUnsupportedError,
    );
  });

  test(
    'agrees with Dart JSON at every split and preserves prefix previews',
    () {
      for (final source in [
        r'{"a":[true,false,null,-0.3E+12,{},[]],"b":"\ud83d\ude80"}',
        r'["","a\tb\n\/\b\f\r\"\\","\\u1234",{"\u0041":0,"A":2}]',
        ' { "nested" : [ [ 1, 2 ], { "🍎": "नमस्ते" } ] } ',
        '[0,-1,1.2e-10,3E4,0.00,123456789012345678901]',
      ]) {
        final expected = jsonDecode(source);
        final parser = PartialJsonParser();
        for (var i = 0; i < source.length; i++) {
          final prefix = source.substring(0, i + 1);
          final preview = parser.add(source[i]);
          if (prefix.trim().isNotEmpty) {
            expect(preview, isNotNull, reason: prefix);
          }
          final split = PartialJsonParser();
          expect(split.add(prefix), preview, reason: prefix);
          expect(split.add(source.substring(i + 1)), expected, reason: prefix);
        }
      }
    },
  );

  test('stops previewing after an invalid delimiter', () {
    final parser = PartialJsonParser();
    expect(parser.add('[1'), [1]);
    expect(parser.add('}'), isNull);
    expect(parser.add(']'), isNull);
  });
}
