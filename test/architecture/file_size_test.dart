import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'source_rules.dart';

List<String> _pythonBaselineViolations(
  Map<String, int> previous,
  Map<String, int> current, {
  Map<String, String> renames = const {},
}) {
  final result = Process.runSync('python3', [
    '-c',
    '''
import json, sys
sys.path.insert(0, 'tool')
import check_size_baseline as guard
prev = json.loads(sys.argv[1])
curr = json.loads(sys.argv[2])
ren = json.loads(sys.argv[3])
print(json.dumps(guard.violations(prev, curr, ren)))
''',
    jsonEncode(previous),
    jsonEncode(current),
    jsonEncode(renames),
  ]);
  expect(result.exitCode, 0, reason: '${result.stderr}');
  return (jsonDecode('${result.stdout}') as List<dynamic>).cast<String>();
}

void main() {
  test(
    'handwritten Dart files stay within 500 lines or their shrinking baseline',
    () {
      final baseline = (jsonDecode(
        File('test/architecture/file_size_baseline.json').readAsStringSync(),
      ) as Map<String, dynamic>).cast<String, int>();
      final handwritten = <String, int>{};
      for (final file in Directory(
        'lib',
      ).listSync(recursive: true).whereType<File>()) {
        final path = file.path.replaceAll('\\', '/');
        if (!path.endsWith('.dart')) continue;
        final content = file.readAsStringSync();
        if (isGeneratedDartFile(path, content: content)) continue;
        handwritten[path] = const LineSplitter().convert(content).length;
      }
      final violations = evaluateFileSizeBaseline(handwritten, baseline);
      expect(violations, isEmpty, reason: violations.join('\n'));
    },
  );

  test('rejects new >500-line handwritten files and new exemptions while permitting <=500 independent libraries and generated code', () {
    expect(isGeneratedDartFile('lib/data/local/new_table.g.dart'), isTrue);
    expect(
      isGeneratedDartFile(
        'lib/l10n/generated/app_localizations_zh.dart',
        content: 'class AppLocalizationsZh extends AppLocalizations {}',
      ),
      isTrue,
    );
    expect(isGeneratedDartFile('lib/app/store_providers.dart'), isFalse);

    expect(
      evaluateFileSizeBaseline({'lib/app/store_providers.dart': 500}, const {}),
      isEmpty,
    );
    expect(
      evaluateFileSizeBaseline({
        'lib/app/oversized_helper.dart': 501,
      }, const {}),
      ['lib/app/oversized_helper.dart: 501 > 500'],
    );
    expect(
      _pythonBaselineViolations(
        const {'lib/existing.dart': 620},
        const {'lib/existing.dart': 620, 'lib/app/oversized_helper.dart': 501},
      ),
      ['lib/app/oversized_helper.dart: baseline increased from None to 501'],
    );
  });

  test('rejects raising an existing file-size baseline or exceeding it', () {
    expect(
      evaluateFileSizeBaseline(
        {'lib/existing.dart': 621},
        const {'lib/existing.dart': 620},
      ),
      [
        'lib/existing.dart: 621 > 620',
        'lib/existing.dart: reduce/remove its baseline to match 621 lines',
      ],
    );
    expect(
      _pythonBaselineViolations(
        const {'lib/existing.dart': 620},
        const {'lib/existing.dart': 625},
      ),
      ['lib/existing.dart: baseline increased from 620 to 625'],
    );
    expect(
      _pythonBaselineViolations(
        const {'lib/old_name.dart': 620},
        const {'lib/new_name.dart': 621},
        renames: const {'lib/new_name.dart': 'lib/old_name.dart'},
      ),
      ['lib/new_name.dart: baseline increased from 620 to 621'],
    );
  });

  test('requires tightening shrunken baselines and removing entries once at or below 500 lines', () {
    expect(
      evaluateFileSizeBaseline(
        {'lib/shrunk_to_480.dart': 480, 'lib/at_500.dart': 500},
        const {'lib/shrunk_to_480.dart': 519, 'lib/at_500.dart': 500},
      ),
      [
        'lib/shrunk_to_480.dart: reduce/remove its baseline to match 480 lines',
        'lib/at_500.dart: reduce/remove its baseline to match 500 lines',
      ],
    );
    expect(
      evaluateFileSizeBaseline(
        {
          'lib/shrunk_to_480.dart': 480,
          'lib/at_500.dart': 500,
          'lib/still_large.dart': 560,
        },
        const {'lib/still_large.dart': 560},
      ),
      isEmpty,
    );
    expect(
      _pythonBaselineViolations(
        const {
          'lib/shrunk_to_480.dart': 519,
          'lib/at_500.dart': 510,
          'lib/still_large.dart': 600,
        },
        const {'lib/still_large.dart': 560},
      ),
      isEmpty,
    );
  });
}
