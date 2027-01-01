import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/model_account_store.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/settings/model_account_service.dart';
import 'package:towork/domain/settings/model_accounts.dart';
import 'package:towork/domain/settings/model_settings_service.dart';

/// Opt in on an isolated Android emulator. Only public configuration is
/// compiled. The host hands over a short-lived, limited key after installation.
class AndroidRelayProbe {
  static bool get enabled =>
      Platform.isAndroid &&
      const bool.fromEnvironment('TOWORK_ANDROID_RELAY_TEST');
  static const model = String.fromEnvironment('TOWORK_RELAY_MODEL');
  static const base = String.fromEnvironment('TOWORK_RELAY_BASE_URL');
  final boundary = GlobalKey();
  late final Directory _folder;

  Future<String> receive() async {
    if (!enabled ||
        model.isEmpty ||
        !ModelProfile.isValidCustomBaseUrl(base) ||
        Uri.parse(base).scheme != 'https' ||
        Uri.parse(base).hasQuery) {
      fail('An explicit HTTPS model endpoint and model ID are required.');
    }
    final cache = await getTemporaryDirectory();
    _folder = await Directory('${cache.path}/towork-qa').create();
    final ready = File('${_folder.path}/ready');
    final secret = File('${_folder.path}/credential');
    if (await secret.exists()) fail('Use a fresh, isolated emulator.');
    await ready.create();
    try {
      await _wait(secret, const Duration(seconds: 50));
      final value = (await secret.readAsString()).trim();
      if (value.isEmpty || value.contains(RegExp(r'\s'))) {
        fail('Invalid QA credential.');
      }
      return value;
    } finally {
      if (await secret.exists()) await secret.delete();
      if (await ready.exists()) await ready.delete();
    }
  }

  Future<void> configure(
    AppDatabase db,
    ModelSettingsService settings,
    String key,
  ) async {
    final accounts = ModelAccountService(settings, SqliteModelAccountStore(db));
    await accounts.save(
      profile: ModelProfile(
        product: ProviderKind.custom,
        baseUrl: base,
        model: model,
        disableThinking: true,
      ),
      display: ModelDisplay(name: '测试网关'),
      newKey: key,
    );
  }

  Widget wrap(Widget child) => RepaintBoundary(key: boundary, child: child);

  Future<void> screenshot(WidgetTester tester, String stage) async {
    // Let the software keyboard dismiss and asynchronously decoded icons paint.
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    final box =
        boundary.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (box == null) return;
    final frame = await box.toImage(pixelRatio: tester.view.devicePixelRatio);
    try {
      final bytes = await frame.toByteData(format: ui.ImageByteFormat.png);
      await File('${_folder.path}/$stage.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
      // ignore: avoid_print
      print('Relay UI captured: $stage');
    } finally {
      frame.dispose();
    }
  }

  Future<void> export(List<String> log) async {
    try {
      await File('${_folder.path}/stages.jsonl').writeAsString(log.join('\n'));
      await File('${_folder.path}/complete').create();
      await _wait(File('${_folder.path}/copied'), const Duration(seconds: 25));
    } finally {
      await _folder.delete(recursive: true);
    }
  }

  Future<void> _wait(File file, Duration limit) async {
    final watch = Stopwatch()..start();
    while (!await file.exists()) {
      if (watch.elapsed > limit) fail('Android QA host did not respond.');
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
  }
}
