import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

const interactions = {
  'tap',
  'longPress',
  'enterText',
  'drag',
  'ensureVisible',
  'scrollUntilVisible',
  'fling',
  'showKeyboard',
  'startGesture',
};
const browserLocators = {
  'get_by_text',
  'get_by_role',
  'get_by_label',
  'get_by_placeholder',
  'get_by_title',
  'findElement',
  'findElements',
};
final fragile = RegExp(
  r'\bfind\.(?:text(?:Containing)?|byType|byTooltip|byIcon|'
  r'widgetWithText|byWidgetPredicate|bySemanticsLabel)\s*\('
  r'|\bresourceLabel\s*\(|\.(?:first|last)\b|\.at\s*\(',
);
final scrollable = RegExp(r'matching:\s*find\.byType\(Scrollable\)');
final exception = RegExp(r'// test-id-exception: \S.+');

List<String> checkSelectors(
  String path,
  String source, {
  bool browser = false,
}) {
  final parsed = parseString(
    content: source,
    path: path,
    throwIfDiagnostics: false,
  );
  if (parsed.errors.isNotEmpty) {
    return [for (final error in parsed.errors) '$path: ${error.message}'];
  }
  final checker = _SelectorChecker(path, source, browser);
  parsed.unit.accept(checker);
  return checker.errors;
}

class _SelectorChecker extends RecursiveAstVisitor<void> {
  _SelectorChecker(this.path, this.source, this.browser);
  final String path, source;
  final bool browser;
  final errors = <String>[];
  final scopes = <Map<String, String>>[{}];

  void report(AstNode node, String message) {
    final line = '\n'.allMatches(source.substring(0, node.offset)).length;
    final lines = source.split('\n');
    for (var i = line > 0 ? line - 1 : 0; i <= line; i++) {
      if (exception.hasMatch(lines[i])) return;
    }
    errors.add('$path:${line + 1}: $message');
  }

  @override
  void visitBlock(Block node) {
    scopes.add({});
    super.visitBlock(node);
    scopes.removeLast();
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    scopes.last[node.name.lexeme] = node.initializer?.toSource() ?? '';
    super.visitVariableDeclaration(node);
  }

  String alias(String name) {
    for (final scope in scopes.reversed) {
      if (scope.containsKey(name)) return scope[name]!;
    }
    return '';
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    if (browser) {
      if (browserLocators.contains(name)) {
        report(node, 'Use browser_harness.dart stable ID helpers');
      }
    } else if ({'tester', 't'}.contains(node.realTarget?.toSource()) &&
        interactions.contains(name)) {
      final args = node.argumentList.arguments;
      final body = args
          .map((a) => a.toSource())
          .join(', ')
          .replaceAll(scrollable, '');
      final target = args.firstOrNull;
      final reference = target is SimpleIdentifier ? alias(target.name) : '';
      final badAlias =
          reference.contains('find.') || reference.contains('resourceLabel(');
      if (fragile.hasMatch(body) || (badAlias && fragile.hasMatch(reference))) {
        report(node, 'Use a stable test ID for interactions');
      }
    }
    super.visitMethodInvocation(node);
  }
}

void main() {
  final errors = <String>[];
  final paths =
      Directory('test')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in paths) {
    errors.addAll(checkSelectors(file.path, file.readAsStringSync()));
  }
  for (final path in [
    'tool/browser_smoke.dart',
    'tool/capture_readme_screenshots.dart',
  ]) {
    errors.addAll(
      checkSelectors(path, File(path).readAsStringSync(), browser: true),
    );
  }
  if (errors.isNotEmpty) {
    stderr.writeln(errors.join('\n'));
    exitCode = 1;
  } else {
    stdout.writeln('Stable interaction locator check passed.');
  }
}
