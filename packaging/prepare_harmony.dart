import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

// These UI packages predate the extra TargetPlatform member in CPF Flutter.
const _packages = {
  'cupertino_ui',
  'flex_color_picker',
  'flutter_math_fork',
  'flutter_platform_widgets',
  'material_ui',
};

void main() {
  final configFile = File('.dart_tool/package_config.json').absolute;
  final config =
      jsonDecode(configFile.readAsStringSync()) as Map<String, Object?>;
  final packages = (config['packages'] as List<Object?>)
      .cast<Map<String, Object?>>();
  final cache = Directory('.dart_tool/harmony_packages').absolute;

  for (final package in packages) {
    final name = package['name'] as String;
    if (!_packages.contains(name)) continue;
    final original = Directory.fromUri(
      configFile.uri.resolve(package['rootUri'] as String),
    ).uri;
    final target = cache.uri.resolve('$name/');
    final libraryPath = package['packageUri'] as String;
    var edits = 0;

    for (final path in {libraryPath, 'assets/', 'fonts/'}) {
      final directory = Directory.fromUri(original.resolve(path));
      if (!directory.existsSync()) continue;
      for (final file
          in directory.listSync(recursive: true).whereType<File>()) {
        final relative = file.absolute.uri.path.substring(original.path.length);
        final destination = File.fromUri(target.resolve(relative));
        destination.parent.createSync(recursive: true);
        if (path != libraryPath || !file.path.endsWith('.dart')) {
          file.copySync(destination.path);
          continue;
        }
        final source = file.readAsStringSync();
        final visitor = _PlatformSwitches(source);
        if (source.contains('TargetPlatform.android')) {
          parseString(
            content: source,
            path: file.path,
            throwIfDiagnostics: false,
          ).unit.accept(visitor);
        }
        edits += visitor.edits.length;
        destination.writeAsStringSync(visitor.apply());
      }
    }

    for (final baseFile in ['pubspec.yaml', 'LICENSE']) {
      final file = File.fromUri(original.resolve(baseFile));
      if (file.existsSync()) {
        file.copySync(File.fromUri(target.resolve(baseFile)).path);
      }
    }
    package['rootUri'] = target.toString();
    stdout.writeln('$name: $edits HarmonyOS switch additions');
  }
  File(
    '.dart_tool/package_config.harmony.json',
  ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(config));
}

class _PlatformSwitches extends RecursiveAstVisitor<void> {
  _PlatformSwitches(this.source);

  static const _android = 'TargetPlatform.android';
  static const _harmony = 'TargetPlatform.ohos';
  final String source;
  final edits = <(int, String)>[];

  @override
  void visitSwitchStatement(SwitchStatement node) {
    super.visitSwitchStatement(node);
    if (node.members.any(
      (member) =>
          member is SwitchDefault ||
          (member is SwitchCase && member.expression.toSource() == _harmony) ||
          (member is SwitchPatternCase && _hasFallback(member.guardedPattern)),
    )) {
      return;
    }
    for (final member in node.members) {
      if (member is SwitchCase && member.expression.toSource() == _android) {
        final offset = member.keyword.offset;
        final lineStart = source.lastIndexOf('\n', offset - 1) + 1;
        final indent = source.substring(lineStart, offset);
        edits.add((offset, 'case $_harmony:\n$indent'));
        return;
      }
      if (member is SwitchPatternCase &&
          _addHarmonyPattern(member.guardedPattern)) {
        return;
      }
    }
  }

  @override
  void visitSwitchExpression(SwitchExpression node) {
    super.visitSwitchExpression(node);
    if (node.cases.any((clause) => _hasFallback(clause.guardedPattern))) return;
    for (final clause in node.cases) {
      if (_addHarmonyPattern(clause.guardedPattern)) return;
    }
  }

  bool _hasFallback(GuardedPattern pattern) =>
      pattern.whenClause == null &&
      (pattern.pattern is WildcardPattern ||
          _constant(pattern.pattern, _harmony) != null);

  bool _addHarmonyPattern(GuardedPattern pattern) {
    if (pattern.whenClause != null) return false;
    final android = _constant(pattern.pattern, _android);
    if (android == null) return false;
    edits.add((android.end, ' || $_harmony'));
    return true;
  }

  ConstantPattern? _constant(DartPattern pattern, String value) =>
      switch (pattern) {
        ConstantPattern() when pattern.expression.toSource() == value =>
          pattern,
        LogicalOrPattern() =>
          _constant(pattern.leftOperand, value) ??
              _constant(pattern.rightOperand, value),
        _ => null,
      };

  String apply() {
    edits.sort((first, second) => second.$1.compareTo(first.$1));
    var patched = source;
    for (final (offset, text) in edits) {
      patched = patched.replaceRange(offset, offset, text);
    }
    return patched;
  }
}
