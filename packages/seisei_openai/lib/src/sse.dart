import 'dart:convert';

import 'package:seisei/seisei.dart';

/// Splits a `text/event-stream` body into the `data` of each event.
///
/// Transport errors are passed to [onError] and the result is thrown.
Stream<String> serverSentData(
  Stream<List<int>> bytes, {
  required SeiseiException Function(Object error) onError,
}) async* {
  final data = <String>[];
  final lines = bytes
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .handleError(
        (Object error) => throw onError(error),
        test: (error) => error is! SeiseiException,
      );
  await for (final line in lines) {
    if (line.isEmpty) {
      if (data.isNotEmpty) {
        yield data.join('\n');
        data.clear();
      }
      continue;
    }
    if (line.startsWith('data:')) {
      final value = line.substring(5);
      data.add(value.startsWith(' ') ? value.substring(1) : value);
    }
  }
  if (data.isNotEmpty) {
    yield data.join('\n');
  }
}
