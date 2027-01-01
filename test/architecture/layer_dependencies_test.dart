import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'source_rules.dart';

List<String> _checkSourceSnippet(
  String source,
  String content, {
  Set<String> existingTargets = const {},
}) {
  final violations = <String>[];
  final partTargets = partDirectives(content).toSet();
  for (final directive in localDirectives(content)) {
    if (directive.contains(':') && !directive.startsWith('package:towork/')) {
      final problem = externalDependencyViolation(source, directive);
      if (problem != null) violations.add('$source -> $directive: $problem');
      continue;
    }
    final target = directive.startsWith('package:towork/')
        ? directive.substring('package:towork/'.length)
        : Uri.parse('file:///lib/$source')
              .resolve(directive)
              .path
              .substring('/lib/'.length);
    if (!existingTargets.contains(target)) {
      violations.add('$source -> $directive: use an existing path inside lib');
      continue;
    }
    final layerProblem = dependencyViolation(source, target);
    if (layerProblem != null) {
      violations.add('$source -> $target: $layerProblem');
    }
    if (partTargets.contains(directive)) {
      final partProblem = handwrittenPartViolation(source, target);
      if (partProblem != null) {
        violations.add('$source -> $target: $partProblem');
      }
    }
  }
  if (hasPartOfDirective(content)) {
    final partOfProblem = handwrittenPartOfViolation(source, content: content);
    if (partOfProblem != null) violations.add('$source: $partOfProblem');
  }
  return violations;
}

void main() {
  test('dependency direction, zero domain exemptions and handwritten part baseline stay enforced', () {
    final root = Directory.current.uri.resolve('lib/');
    final violations = <String>[];
    for (final file in Directory.fromUri(
      root,
    ).listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final source = file.uri.path.substring(root.path.length);
      final content = file.readAsStringSync();
      final declaredParts = partDirectives(content).toSet();
      for (final import in localDirectives(content)) {
        if (import.contains(':') && !import.startsWith('package:towork/')) {
          final problem = externalDependencyViolation(source, import);
          if (problem != null) violations.add('$source -> $import: $problem');
          continue;
        }
        final targetUri = import.startsWith('package:towork/')
            ? root.resolve(import.substring('package:towork/'.length))
            : file.uri.resolve(import);
        final targetFile = File.fromUri(targetUri);
        if (!targetUri.path.startsWith(root.path) || !targetFile.existsSync()) {
          violations.add('$source -> $import: use an existing path inside lib');
          continue;
        }
        final target = targetUri.path.substring(root.path.length);
        final problem = dependencyViolation(source, target);
        if (problem != null) violations.add('$source -> $target: $problem');
        if (declaredParts.contains(import)) {
          final partProblem = handwrittenPartViolation(
            source,
            target,
            targetContent: targetFile.readAsStringSync(),
          );
          if (partProblem != null) {
            violations.add('$source -> $target: $partProblem');
          }
        }
      }
      if (hasPartOfDirective(content)) {
        final partOfProblem = handwrittenPartOfViolation(
          source,
          content: content,
        );
        if (partOfProblem != null) {
          violations.add('$source: $partOfProblem');
        }
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('guard rejects reverse, cross-feature and indirect re-export edges', () {
    for (final (source, target) in [
      ('app/a.dart', 'features/chat/page.dart'),
      ('app/a.dart', 'shell/router.dart'),
      ('features/chat/a.dart', 'features/todo/a.dart'),
      ('features/chat/barrel.dart', 'data/local/db.dart'),
      ('core/shared.dart', 'features/todo/page.dart'),
      ('domain/model.dart', 'shell/app.dart'),
      ('data/store.dart', 'shell/app.dart'),
      ('data/ai/gateway.dart', 'data/platform/consent.dart'),
      ('agent/decision.dart', 'data/local/store.dart'),
      ('domain/task.dart', 'agent/tools.dart'),
      ('domain/speech/speech.dart', 'l10n/strings.dart'),
      ('agent/decision.dart', 'l10n/generated/app_localizations.dart'),
    ]) {
      expect(dependencyViolation(source, target), isNotNull);
    }
    expect(
      dependencyViolation('shell/router.dart', 'features/chat/page.dart'),
      isNull,
    );
    expect(
      dependencyViolation('features/chat/a.dart', 'features/chat/b.dart'),
      isNull,
    );
    expect(
      dependencyViolation('features/todo/a.dart', 'core/todo/item.dart'),
      isNull,
    );
    expect(
      dependencyViolation('features/chat/a.dart', 'l10n/strings.dart'),
      isNull,
    );
  });

  test('domain and Agent reject host, UI and state frameworks with zero legacy exemptions', () {
    for (final uri in [
      'dart:ui',
      'dart:io',
      'package:flutter/foundation.dart',
      'package:flutter/material.dart',
      'package:flutter/widgets.dart',
      'package:flutter_riverpod/flutter_riverpod.dart',
      'package:drift/drift.dart',
      'package:path_provider/path_provider.dart',
    ]) {
      expect(
        externalDependencyViolation('domain/workspace/new_rule.dart', uri),
        isNotNull,
      );
      expect(
        externalDependencyViolation('agent/new_planner.dart', uri),
        isNotNull,
      );
    }
    for (final (migratedFile, formerExemption) in [
      ('domain/models/category.dart', 'dart:ui'),
      ('domain/models/report.dart', 'dart:ui'),
      (
        'domain/repositories/category_store.dart',
        'package:flutter/material.dart',
      ),
      (
        'domain/repositories/data_table_store.dart',
        'package:flutter_riverpod/flutter_riverpod.dart',
      ),
      (
        'domain/repositories/list_store.dart',
        'package:flutter/foundation.dart',
      ),
      (
        'domain/repositories/list_store.dart',
        'package:flutter_riverpod/flutter_riverpod.dart',
      ),
      (
        'domain/repositories/quota_store.dart',
        'package:flutter_riverpod/flutter_riverpod.dart',
      ),
    ]) {
      expect(
        externalDependencyViolation(migratedFile, formerExemption),
        isNotNull,
        reason: '$migratedFile must not re-acquire $formerExemption',
      );
    }
    expect(
      externalDependencyViolation(
        'domain/repositories/list_store.dart',
        'dart:collection',
      ),
      isNull,
    );
    expect(
      externalDependencyViolation(
        'domain/reports/report_documents.dart',
        'package:crypto/crypto.dart',
      ),
      isNull,
    );
  });

  test('indirect exports and conditional framework imports in migrated domain files report exact paths', () {
    final exportViolations = _checkSourceSnippet(
      'domain/models/category.dart',
      "export 'package:flutter/widgets.dart';",
    );
    expect(exportViolations, [
      contains('domain/models/category.dart -> package:flutter/widgets.dart:'),
    ]);

    final conditionalViolations = _checkSourceSnippet(
      'domain/repositories/list_store.dart',
      '''
import 'pure_store.dart'
    if (dart.library.ui) 'package:flutter_riverpod/flutter_riverpod.dart';
''',
      existingTargets: const {'domain/repositories/pure_store.dart'},
    );
    expect(conditionalViolations, [
      contains(
        'domain/repositories/list_store.dart -> package:flutter_riverpod/flutter_riverpod.dart:',
      ),
    ]);

    final pureContractViolations = _checkSourceSnippet(
      'domain/repositories/list_store.dart',
      '''
import 'dart:collection';
import 'package:crypto/crypto.dart';
import 'pure_store.dart';
''',
      existingTargets: const {'domain/repositories/pure_store.dart'},
    );
    expect(pureContractViolations, isEmpty);
  });

  test('new handwritten part splits fail with path while generated parts and independent libraries pass', () {
    final newPartViolations = _checkSourceSnippet(
      'domain/workspace/rule_owner.dart',
      "part 'rule_part.dart';",
      existingTargets: const {'domain/workspace/rule_part.dart'},
    );
    expect(newPartViolations, [
      contains(
        'domain/workspace/rule_owner.dart -> domain/workspace/rule_part.dart:',
      ),
    ]);

    final newPartOfViolations = _checkSourceSnippet(
      'domain/workspace/rule_part.dart',
      "part of 'rule_owner.dart';",
    );
    expect(newPartOfViolations, [contains('domain/workspace/rule_part.dart:')]);

    final generatedOwnerViolations = _checkSourceSnippet(
      'data/local/new_table.dart',
      "part 'new_table.g.dart';",
      existingTargets: const {'data/local/new_table.g.dart'},
    );
    expect(generatedOwnerViolations, isEmpty);

    final generatedPartViolations = _checkSourceSnippet(
      'data/local/new_table.g.dart',
      "part of 'new_table.dart';",
    );
    expect(generatedPartViolations, isEmpty);

    final independentLibraryViolations = _checkSourceSnippet(
      'app/store_providers.dart',
      '''
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../domain/repositories/list_store.dart';
''',
      existingTargets: const {'domain/repositories/list_store.dart'},
    );
    expect(independentLibraryViolations, isEmpty);

    expect(
      handwrittenPartViolation(
        'app/chat/chat_view_model.dart',
        'app/chat/chat_generation_state.dart',
      ),
      isNull,
    );
  });

  test('guard reads both quote styles, exports and conditional branches', () {
    expect(
      localDirectives('''
// import 'ignored.dart';
/* export 'ignored_too.dart'; */
import 'a.dart' if (dart.library.io) "b.dart";
export "c.dart";
part 'd.dart';
part of app;
'''),
      ['a.dart', 'b.dart', 'c.dart', 'd.dart'],
    );
  });
}
