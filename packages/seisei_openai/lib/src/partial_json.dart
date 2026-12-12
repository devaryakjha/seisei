import 'dart:convert';

/// Parses a standalone prefix of a streaming JSON object or array.
Object? parsePartialJson(String text) => PartialJsonParser().add(text);

/// Builds immutable previews from successive JSON text deltas.
///
/// Only the open containers are copied for a preview. Closed subtrees can
/// safely be shared with earlier chunks and skipped by the patch diff.
/// The final response must still be decoded from the original text.
final class PartialJsonParser {
  final _stack = <_Frame>[];
  final _token = StringBuffer();
  bool _quoted = false;
  String _escape = '';
  bool _failed = false;
  Object? _root;

  /// Consumes one delta and returns the current preview, if available.
  Object? add(String delta) {
    if (_failed) return null;
    try {
      for (var i = 0; i < delta.length; i++) {
        _consume(delta[i]);
      }
      if (_stack.isEmpty) return _root;
      var child = _previewToken();
      for (final frame in _stack.reversed) {
        child = frame.snapshot(child);
      }
      return child;
    } on FormatException {
      _failed = true;
      return null;
    }
  }

  void _consume(String c) {
    if (_quoted) {
      if (_escape.isNotEmpty) {
        _escape += c;
        if (_escape[1] != 'u' || _escape.length == 6) {
          _token.write(jsonDecode('"$_escape"') as String);
          _escape = '';
        }
      } else if (c == r'\') {
        _escape = c;
      } else if (c == '"') {
        _quoted = false;
        final value = _takeToken();
        final frame = _stack.last;
        if (frame.needsKey) {
          frame
            ..key = value
            ..state = _State.colon;
        } else {
          frame.commit(value);
        }
      } else if (c.codeUnitAt(0) < 32) {
        throw const FormatException();
      } else {
        _token.write(c);
      }
      return;
    }

    final space = c == ' ' || c == '\n' || c == '\r' || c == '\t';
    if (_token.isNotEmpty) {
      if (!space && c != ',' && c != ']' && c != '}') {
        _token.write(c);
        return;
      }
      _stack.last.commit(jsonDecode(_takeToken()));
    }
    if (space) return;
    if (_stack.isEmpty) {
      if (_root != null || (c != '{' && c != '[')) {
        throw const FormatException();
      }
      _stack.add(_Frame(c));
      return;
    }

    final frame = _stack.last;
    if (c == frame.closer &&
        (frame.state == _State.first || frame.state == _State.separator)) {
      final value = _stack.removeLast().snapshot(_absent);
      if (_stack.isEmpty) {
        _root = value;
      } else {
        _stack.last.commit(value);
      }
    } else if (frame.state == _State.separator && c == ',') {
      frame.state = _State.next;
    } else if (frame.state == _State.colon && c == ':') {
      frame.state = _State.value;
    } else if (c == '"' && (frame.needsKey || frame.needsValue)) {
      _quoted = true;
    } else if (frame.needsValue && (c == '{' || c == '[')) {
      _stack.add(_Frame(c));
    } else if (frame.needsValue && '-0123456789tfn'.contains(c)) {
      _token.write(c);
    } else {
      throw const FormatException();
    }
  }

  String _takeToken() {
    final text = _token.toString();
    _token.clear();
    return text;
  }

  Object? _previewToken() {
    if (_stack.last.needsKey) return _absent;
    if (_quoted) return _token.toString();
    if (_token.isEmpty) return _absent;
    final text = _token.toString();
    if (text == '-') return _absent;
    for (final literal in const ['true', 'false', 'null']) {
      if (literal.startsWith(text)) {
        return literal == text ? jsonDecode(text) : _absent;
      }
    }
    // Keep the last complete number while waiting for fractional or
    // exponent digits.
    return jsonDecode(text.replaceFirst(_unfinishedNumber, ''));
  }
}

final _unfinishedNumber = RegExp(r'(?:\.|[eE][+-]?)$');
const _absent = Object();

enum _State { first, next, colon, value, separator }

final class _Frame {
  _Frame(String opener) : closer = opener == '{' ? '}' : ']';

  final String closer;
  final _fields = <String, Object?>{};
  final _items = <Object?>[];
  _State state = _State.first;
  late String key;

  bool get _atEntry => state == _State.first || state == _State.next;
  bool get needsKey => closer == '}' && _atEntry;
  bool get needsValue => state == _State.value || closer == ']' && _atEntry;

  void commit(Object? value) {
    if (closer == '}') {
      _fields[key] = value;
    } else {
      _items.add(value);
    }
    state = _State.separator;
  }

  // JSON null is a real value, distinct from an unfinished token.
  Object snapshot(Object? child) {
    final include = !identical(child, _absent);
    if (closer == ']') {
      return List<Object?>.unmodifiable(include ? [..._items, child] : _items);
    }
    return Map<String, Object?>.unmodifiable(
      include ? {..._fields, key: child} : _fields,
    );
  }
}
