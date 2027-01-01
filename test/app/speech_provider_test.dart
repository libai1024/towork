import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqlite3/sqlite3.dart' show SqlError, SqliteException;
import 'package:towork/domain/speech/speech_input.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/speech_provider.dart';
import 'package:towork/data/platform/offline_asr_model_store.dart';

class _Installed extends OfflineAsrModelStore {
  _Installed({super.spec}) : super(Dio(), root: Directory.systemTemp);

  bool ready = true;
  @override
  bool get isReady => ready;
}

void main() {
  for (final error in <Object>[
    PlatformException(code: 'no_space'),
    const FileSystemException(
      'write failed',
      'fixture',
      OSError('no space', 28),
    ),
    SqliteException(extendedResultCode: SqlError.SQLITE_FULL, message: 'full'),
  ]) {
    test(
      'storage error from ${error.runtimeType} stays actionable and read-only diagnostics do not retry',
      () async {
        var attempts = 0;
        final scope = ProviderContainer(
          overrides: [
            offlineAsrStoreProvider.overrideWith((ref) async {
              attempts++;
              if (attempts == 1) throw error;
              return _Installed();
            }),
            offlineVadStoreProvider.overrideWith(
              (ref) async => _Installed(spec: AsrModelSpec.sileroVad),
            ),
          ],
        );
        addTearDown(scope.dispose);
        final ready = scope.read(offlineSpeechReadyProvider);
        final load = scope.read(asrEngineLoaderProvider);
        await expectLater(
          load(),
          throwsA(
            isA<SpeechFailure>().having(
              (e) => e.code,
              'code',
              SpeechFailureCode.storage,
            ),
          ),
        );
        expect(await ready(), isFalse);
        expect(await ready(), isFalse);
        expect(attempts, 1);
        expect(await load(), isNotNull);
        expect(attempts, 2);
        expect(await ready(), isTrue);
      },
    );
  }

  test('failed prefetch can retry and concurrent capture attempts share one install', () async {
    var tries = 0;
    final retry = Completer<OfflineAsrModelStore>();
    final container = ProviderContainer(
      overrides: [
        offlineAsrStoreProvider.overrideWith((ref) async {
          if (++tries == 1) throw const FileSystemException('no space');
          return retry.future;
        }),
        offlineVadStoreProvider.overrideWith(
          (_) async => _Installed(spec: AsrModelSpec.sileroVad),
        ),
      ],
    );
    addTearDown(container.dispose);
    await expectLater(
      container.read(offlineAsrStoreProvider.future),
      throwsA(isA<FileSystemException>()),
    );
    final load = container.read(asrEngineLoaderProvider);
    final pending = Future.wait([load(), load()]);
    retry.complete(_Installed());
    final results = await pending;
    expect(tries, 2);
    expect(results.first!.vadPath, endsWith('silero_vad.onnx'));
    expect(results.last, results.first);
    expect(await load(), results.first);
    expect(tries, 2);
  });

  test(
    'missing VAD preserves dictation and retries previews on next use',
    () async {
      var tries = 0;
      final container = ProviderContainer(
        overrides: [
          offlineAsrStoreProvider.overrideWith((_) async => _Installed()),
          offlineVadStoreProvider.overrideWith((_) async {
            if (++tries == 1) throw const FileSystemException('interrupted');
            return _Installed(spec: AsrModelSpec.sileroVad);
          }),
        ],
      );
      addTearDown(container.dispose);
      final load = container.read(asrEngineLoaderProvider);
      final first = await load();
      expect(first, isNotNull);
      expect(first!.vadPath, isNull);
      final retry = await load();
      expect(retry!.modelPath, first.modelPath);
      expect(retry.vadPath, isNotNull);
      expect(tries, 2);
    },
  );

  test('reinstall a previously ready model removed by a peer', () async {
    var attempts = 0;
    final first = _Installed();
    final container = ProviderContainer(
      overrides: [
        offlineAsrStoreProvider.overrideWith(
          (_) async => ++attempts == 1 ? first : _Installed(),
        ),
        offlineVadStoreProvider.overrideWith(
          (_) async => _Installed(spec: AsrModelSpec.sileroVad),
        ),
      ],
    );
    addTearDown(container.dispose);
    final load = container.read(asrEngineLoaderProvider);
    expect(await load(), isNotNull);
    first.ready = false;
    expect(await load(), isNotNull);
    expect(attempts, 2);
  });
}
