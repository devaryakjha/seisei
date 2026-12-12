import 'dart:convert';
import 'dart:io';

import 'package:seisei/seisei.dart';
import 'package:seisei_openai/src/partial_json.dart';

void main() {
  final rows = [
    for (var i = 0; i < 240; i++)
      {
        'id': i,
        'title': 'Read chapter $i',
        'tags': ['dart', 'ui'],
      },
  ];
  for (final entry in {
    'cards': jsonEncode({'cards': rows}),
    'prose': jsonEncode({'text': 'A line of text. ' * 900}),
    'long key': jsonEncode({'ready': true, 'field' * 24: 42}),
  }.entries) {
    final source = entry.value;
    final chunks = [
      for (var i = 0; i < source.length; i += 8)
        source.substring(i, (i + 8).clamp(0, source.length)),
    ];
    final times = <int>[];
    for (var run = 0; run < 7; run++) {
      final watch = Stopwatch()..start();
      final parser = PartialJsonParser();
      Object previous = const <String, Object?>{};
      var gaps = 0;
      var patches = 0;
      for (final chunk in chunks) {
        final next = parser.add(chunk);
        if (next == null) {
          gaps++;
          continue;
        }
        patches += diffStructuredValues(previous, next).length;
        previous = next;
      }
      watch.stop();
      if (jsonEncode(previous) != source) throw StateError(entry.key);
      if (run >= 2) times.add(watch.elapsedMicroseconds);
      if (run == 6) {
        times.sort();
        stdout.writeln(
          '${entry.key}: ${chunks.length} chunks, $patches patches, '
          '$gaps gaps, median ${times[2] / 1000} ms',
        );
      }
    }
  }
}
