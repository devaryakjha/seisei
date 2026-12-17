import 'dart:io';

/// Packages that must stay pure Dart: they run on the Dart VM, in CLIs and
/// on servers. Flutter code goes in a `*_flutter` package next to them.
const _pureDartPackages = [
  'seisei',
  'seisei_test',
  'seisei_openai',
  'seisei_anthropic',
  'seisei_chatgpt',
  'seisei_android',
  'seisei_apple',
  'seisei_intents',
  'seisei_generator',
  'seisei_tagflow',
  'seisei_kata',
];

/// Fails if a pure-Dart package lists `flutter` (or another Flutter SDK
/// package) in its `dependencies`.
void main() {
  final offenders = <String>[];
  for (final name in _pureDartPackages) {
    final pubspec = File('packages/$name/pubspec.yaml');
    if (!pubspec.existsSync()) {
      offenders.add('$name: packages/$name/pubspec.yaml is missing');
      continue;
    }
    var inDependencies = false;
    for (final line in pubspec.readAsLinesSync()) {
      if (line.isNotEmpty && !line.startsWith(' ') && !line.startsWith('#')) {
        inDependencies = line.trimRight() == 'dependencies:';
        continue;
      }
      if (!inDependencies) continue;
      final match = RegExp('^  ([a-z0-9_]+):').firstMatch(line);
      if (match == null) continue;
      final dependency = match.group(1)!;
      if (dependency == 'flutter' || dependency.startsWith('flutter_')) {
        offenders.add('$name depends on $dependency');
      }
    }
  }
  if (offenders.isEmpty) {
    stdout.writeln('Pure-Dart packages have no Flutter dependencies.');
    return;
  }
  stderr
    ..writeln('These packages must stay free of Flutter:')
    ..writeAll(offenders.map((offender) => '  $offender\n'));
  exitCode = 1;
}
