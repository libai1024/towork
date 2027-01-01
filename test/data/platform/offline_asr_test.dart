import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/data/platform/native_speech_input.dart';
import 'package:towork/data/platform/offline_asr_model_store.dart';
import 'package:towork/data/platform/sherpa_speech_input.dart';
import 'package:towork/data/platform/speech_input_selector.dart';
import 'package:towork/domain/speech/speech_input.dart';
import 'package:towork/core/widgets/ai_markdown.dart';
import 'package:towork/theme/app_theme.dart';

/// 可编程 dio 适配器：按 URL 片段返回字节或抛错。
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.routes);
  final Map<String, Object> routes;
  final requests = <String>[];
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final url = options.uri.toString();
    requests.add(url);
    for (final entry in routes.entries) {
      if (!url.contains(entry.key)) continue;
      final value = entry.value;
      if (value is List<int>) {
        return ResponseBody(
          Stream.value(Uint8List.fromList(value)),
          200,
          headers: {
            'content-length': ['${value.length}'],
          },
        );
      }
      throw value as DioException;
    }
    throw DioException(requestOptions: options, error: StateError('no route'));
  }
}

/// HF 全部 503，hf-mirror 成功。
class _MirrorAdapter implements HttpClientAdapter {
  _MirrorAdapter({required this.goodBytes});
  final Map<String, List<int>> goodBytes;
  int hfFailures = 0;
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final url = options.uri.toString();
    if (url.contains('huggingface.co')) {
      hfFailures++;
      throw DioException(
        requestOptions: options,
        response: Response(requestOptions: options, statusCode: 503),
      );
    }
    final name = url.split('/').last;
    final bytes = goodBytes[name]!;
    return ResponseBody(
      Stream.value(Uint8List.fromList(bytes)),
      200,
      headers: {
        'content-length': ['${bytes.length}'],
      },
    );
  }
}

Uint8List _bytes(int size) => Uint8List.fromList(List.filled(size, 7));

/// Tiny stand-in so store tests don't allocate the real 228 MB model.
const _tiny = AsrModelSpec(
  id: 'tiny',
  family: AsrModelFamily.senseVoice,
  repo: 'org/tiny',
  assetDir: 'assets/asr/tiny',
  modelFile: 'model.int8.onnx',
  tokensFile: 'tokens.txt',
  files: {'model.int8.onnx': 4096, 'tokens.txt': 64},
);

final _pinned = AsrModelSpec(
  id: 'pinned',
  family: AsrModelFamily.senseVoice,
  assetDir: 'assets/asr/pinned',
  repo: 'org/test',
  modelFile: 'tiny.onnx',
  files: const {'tiny.onnx': 128},
  sha256: {'tiny.onnx': sha256.convert(_bytes(128)).toString()},
);

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('asr-store-');
  });
  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  test(
    'bundled specs pin all recognition files, including the vocabulary',
    () async {
      for (final spec in [
        AsrModelSpec.senseVoiceInt8,
        AsrModelSpec.sileroVad,
      ]) {
        expect(spec.sha256.keys, unorderedEquals(spec.files.keys));
        for (final entry in spec.files.entries) {
          final asset = File('${spec.assetDir}/${entry.key}');
          expect(await asset.length(), entry.value);
          if (entry.key.endsWith('.onnx')) {
            expect(
              File('tool/fetch_asr_models.sh').readAsStringSync(),
              contains('${asset.path}|${spec.sha256[entry.key]}|'),
            );
          } else {
            expect(
              (await sha256.bind(asset.openRead()).first).toString(),
              spec.sha256[entry.key],
            );
          }
        }
      }
    },
  );

  test(
    'a verified upgrade adopts the original model without copying it again',
    () async {
      final store = OfflineAsrModelStore(Dio(), root: dir, spec: _pinned);
      final installed = File(store.modelPath);
      await installed.parent.create(recursive: true);
      await installed.writeAsBytes(_bytes(128));
      final previous = await installed.lastModified();
      expect(store.isReady, isFalse);
      final loads = <String>[];
      await store.installFromAssets((path) async {
        loads.add(path);
        return ByteData(128);
      });
      expect(loads, isEmpty);
      expect(await installed.lastModified(), previous);
      expect(store.isReady, isTrue);
      expect(
        OfflineAsrModelStore(Dio(), root: dir, spec: _pinned).isReady,
        isTrue,
      );
    },
  );

  test(
    'same-length damage is rejected and repaired on fresh install and upgrade',
    () async {
      final store = OfflineAsrModelStore(Dio(), root: dir, spec: _pinned);
      final model = File(store.modelPath);
      await model.parent.create(recursive: true);
      await model.writeAsBytes(Uint8List(128));
      expect(store.isReady, isFalse);
      await expectLater(
        store.installFromAssets((_) async => ByteData(128)),
        throwsStateError,
      );
      expect(store.isReady, isFalse);
      await store.installFromAssets(
        (_) async => ByteData.sublistView(_bytes(128)),
      );
      expect(store.isReady, isTrue);
      expect(await model.readAsBytes(), _bytes(128));
      await model.writeAsBytes(Uint8List(128));
      await model.setLastModified(DateTime.utc(2020));
      final reopened = OfflineAsrModelStore(Dio(), root: dir, spec: _pinned);
      expect(reopened.isReady, isFalse);
      await reopened.installFromAssets(
        (_) async => ByteData.sublistView(_bytes(128)),
      );
      expect(reopened.isReady, isTrue);
      expect(await model.readAsBytes(), _bytes(128));
    },
  );

  test('use verified iOS files in place and remove only redundant app-owned copies', () async {
    final bundle = await dir.createTemp('bundle-');
    final store = OfflineAsrModelStore(Dio(), root: dir, spec: _pinned);
    final old = File(store.modelPath);
    await old.parent.create(recursive: true);
    await old.writeAsBytes(_bytes(128));
    await File('${old.path}.verified').writeAsString('legacy');
    final other = File('${old.parent.path}/other.bin');
    await other.writeAsBytes([42]);
    final signed = File('${bundle.path}/tiny.onnx');
    await signed.writeAsBytes(_bytes(128));
    expect(
      await store.useVerifiedBundle((asset, size, sha) async {
        expect(asset, 'assets/asr/pinned/tiny.onnx');
        expect(size, 128);
        expect(sha, _pinned.sha256.values.single);
        return signed.path;
      }),
      isTrue,
    );
    expect(store.usesBundledFiles, isTrue);
    expect(store.modelPath, signed.path);
    expect(store.isReady, isTrue);
    await store.installFromAssets((_) => throw StateError('no heap load'));
    await store.download();
    await store.removeRedundantCopy();
    expect(await other.readAsBytes(), [42]);
    expect(await old.exists(), isFalse);
    expect(await File('${old.path}.verified').exists(), isFalse);
    expect(bundle.listSync(), hasLength(1));
    expect(store.isReady, isTrue);
    await store.delete();
    expect(await signed.readAsBytes(), _bytes(128));
  });

  test(
    'an incomplete signed bundle never displaces a usable cached model',
    () async {
      final spec = AsrModelSpec(
        id: 'twofiles',
        family: AsrModelFamily.senseVoice,
        assetDir: 'assets/asr/fixtures',
        modelFile: 'model',
        tokensFile: 'tokens',
        files: const {'model': 4, 'tokens': 3},
        sha256: {
          'model': sha256.convert(_bytes(4)).toString(),
          'tokens': sha256.convert(_bytes(3)).toString(),
        },
      );
      final store = OfflineAsrModelStore(Dio(), root: dir, spec: spec);
      await store.installFromAssets(
        (asset) async =>
            ByteData.sublistView(_bytes(asset.endsWith('model') ? 4 : 3)),
      );
      final before = store.modelPath;
      final signed = await File('${dir.path}/signed').writeAsBytes(_bytes(4));
      for (final response in [null, signed.path]) {
        expect(
          await store.useVerifiedBundle(
            (asset, size, sha) async =>
                asset.endsWith('model') ? signed.path : response,
          ),
          isFalse,
        );
        await store.removeRedundantCopy();
        expect(store.usesBundledFiles, isFalse);
        expect(store.modelPath, before);
        expect(store.isReady, isTrue);
        expect(await File(before).exists(), isTrue);
      }
    },
  );

  test(
    'release space occupied by a damaged model before staging its replacement',
    () async {
      final store = OfflineAsrModelStore(Dio(), root: dir, spec: _pinned);
      final model = File(store.modelPath);
      final receipt = File('${model.path}.verified');
      await model.parent.create(recursive: true);
      await model.writeAsBytes(Uint8List(128));
      await receipt.writeAsString('broken');
      var writes = 0;
      await expectLater(
        store.installFromAssets(
          (_) => throw StateError('unexpected heap load'),
          copy: (asset, target) async {
            expect(await model.exists(), isFalse);
            expect(await receipt.exists(), isFalse);
            await File(target).writeAsBytes([7]);
            writes++;
            throw const FileSystemException('out of disk space');
          },
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(writes, 1);
      expect(store.isReady, isFalse);
      expect(model.parent.listSync(), isEmpty);
      await store.installFromAssets(
        (_) async => ByteData.sublistView(_bytes(128)),
      );
      expect(store.isReady, isTrue);
    },
  );

  test('a wrong mirror payload of the right size is never published', () async {
    final adapter = _FakeAdapter({
      'huggingface.co': Uint8List(128),
      'hf-mirror.com': _bytes(128),
    });
    final store = OfflineAsrModelStore(
      Dio()..httpClientAdapter = adapter,
      root: dir,
      spec: _pinned,
    );
    await store.download();
    expect(adapter.requests, hasLength(2));
    expect(store.isReady, isTrue);
    expect(await File(store.modelPath).readAsBytes(), _bytes(128));
    await store.delete();
    adapter.routes['hf-mirror.com'] = Uint8List(128);
    await expectLater(store.download(), throwsStateError);
    expect(store.isReady, isFalse);
    expect(await File(store.modelPath).exists(), isFalse);
    expect(
      dir.listSync(recursive: true).where((e) => e.path.endsWith('.part')),
      isEmpty,
    );
  });

  test('download writes files, verifies sizes and reports progress', () async {
    final entries = _tiny.files;
    final store = OfflineAsrModelStore(
      Dio()
        ..httpClientAdapter = _FakeAdapter({
          for (final e in entries.entries) e.key: _bytes(e.value),
        }),
      root: dir,
      spec: _tiny,
    );
    final progress = <int>[];
    await store.download(onProgress: progress.add);
    expect(store.isReady, isTrue);
    expect(progress.last, entries.values.reduce((a, b) => a + b));
    // 已完整文件跳过：再次下载进度立即到达总量。
    final again = <int>[];
    await store.download(onProgress: again.add);
    expect(again.first, entries.values.reduce((a, b) => a + b));
  });

  test('huggingface failure falls back to hf-mirror', () async {
    final entries = _tiny.files;
    final adapter = _MirrorAdapter(
      goodBytes: {for (final e in entries.entries) e.key: _bytes(e.value)},
    );
    final store = OfflineAsrModelStore(
      Dio()..httpClientAdapter = adapter,
      root: dir,
      spec: _tiny,
    );
    await store.download();
    expect(store.isReady, isTrue);
    expect(adapter.hfFailures, greaterThanOrEqualTo(2));
  });

  test('size mismatch keeps store not ready', () async {
    final entries = _tiny.files;
    final store = OfflineAsrModelStore(
      Dio()
        ..httpClientAdapter = _FakeAdapter({
          for (final e in entries.entries) e.key: _bytes(e.value - 1),
        }),
      root: dir,
      spec: _tiny,
    );
    await expectLater(store.download(), throwsA(isA<StateError>()));
    expect(store.isReady, isFalse);
  });

  test('installFromAssets copies verified bundled assets', () async {
    final entries = _tiny.files;
    final loads = <String>[];
    final progress = <int>[];
    final store = OfflineAsrModelStore(Dio(), root: dir, spec: _tiny);
    await store.installFromAssets((path) {
      loads.add(path);
      return Future.value(
        ByteData.sublistView(_bytes(entries[path.split('/').last]!)),
      );
    }, onProgress: progress.add);
    expect(store.isReady, isTrue);
    expect(loads, [
      for (final e in entries.entries) '${_tiny.assetDir}/${e.key}',
    ]);
    expect(progress.last, entries.values.reduce((a, b) => a + b));
    // 已就绪时再次安装为空操作，不再读取资产。
    loads.clear();
    await store.installFromAssets((path) async {
      loads.add(path);
      return ByteData.sublistView(_bytes(1));
    });
    expect(loads, isEmpty);
  });

  test('installFromAssets rejects wrong-size assets and can retry', () async {
    final entries = _tiny.files;
    final store = OfflineAsrModelStore(Dio(), root: dir, spec: _tiny);
    // 资产尺寸不符：拒绝且不落盘完整文件。
    await expectLater(
      store.installFromAssets(
        (path) async =>
            ByteData.sublistView(_bytes(entries[path.split('/').last]! - 1)),
      ),
      throwsA(isA<StateError>()),
    );
    expect(store.isReady, isFalse);
    // 修正后重试成功。
    await store.installFromAssets(
      (path) async =>
          ByteData.sublistView(_bytes(entries[path.split('/').last]!)),
    );
    expect(store.isReady, isTrue);
  });

  testWidgets('AiMarkdown renders bold, list and code blocks', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: AiMarkdown(
            text: '**重点** 待办\n\n- 第一项\n- 第二项\n\n```\nblock\n```',
          ),
        ),
      ),
    );
    expect(find.text('重点 待办'), findsOneWidget);
    expect(find.text('第一项'), findsOneWidget);
    expect(find.text('第二项'), findsOneWidget);
    expect(find.text('block'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('SenseVoice is the bundled default and matches its asset', () {
    final store = OfflineAsrModelStore(Dio(), root: dir);
    expect(store.spec, AsrModelSpec.senseVoiceInt8);
    expect(OfflineAsrModelStore.assetDir, 'assets/asr/sense-voice-int8');
    expect(
      store.modelPath,
      endsWith('sense-voice-int8-2024-07-17/model.int8.onnx'),
    );
    for (final e in AsrModelSpec.senseVoiceInt8.files.entries) {
      final file = File('assets/asr/sense-voice-int8/${e.key}');
      expect(
        file.lengthSync(),
        e.value,
        reason: '${e.key}: run tool/fetch_asr_models.sh',
      );
    }
  });

  test('streaming copier installs without loading bytes into memory', () async {
    final copies = <String>[];
    final store = OfflineAsrModelStore(Dio(), root: dir, spec: _tiny);
    await store.installFromAssets(
      (_) => throw StateError('must not load whole assets'),
      copy: (asset, target) async {
        copies.add(asset);
        await File(target)
            .writeAsBytes(_bytes(_tiny.files[asset.split('/').last]!));
      },
    );
    expect(store.isReady, isTrue);
    expect(copies, [
      'assets/asr/tiny/model.int8.onnx',
      'assets/asr/tiny/tokens.txt',
    ]);
    expect(
      dir.listSync(recursive: true).where((f) => f.path.endsWith('.part')),
      isEmpty,
    );
  });

  test(
    'truncated streaming copy is rejected and leaves no part file',
    () async {
      final store = OfflineAsrModelStore(Dio(), root: dir, spec: _tiny);
      await expectLater(
        store.installFromAssets(
          (_) => throw StateError('unused'),
          copy: (asset, target) => File(target).writeAsBytes(_bytes(10)),
        ),
        throwsStateError,
      );
      expect(store.isReady, isFalse);
      expect(
        dir.listSync(recursive: true).where((f) => f.path.endsWith('.part')),
        isEmpty,
      );
    },
  );

  test('retired Paraformer install is removed on upgrade', () async {
    final old = Directory('${dir.path}/asr-model/paraformer-zh-small')
      ..createSync(recursive: true);
    File('${old.path}/model.int8.onnx').writeAsBytesSync(_bytes(8));
    final vad = Directory('${dir.path}/asr-model/silero-vad')
      ..createSync(recursive: true);
    await OfflineAsrModelStore.removeRetired(dir);
    expect(old.existsSync(), isFalse);
    expect(vad.existsSync(), isTrue);
  });

  test('VAD is bundle-only and installs from assets', () async {
    const spec = AsrModelSpec.sileroVad;
    final store = OfflineAsrModelStore(Dio(), root: dir, spec: spec);
    await expectLater(store.download(), throwsStateError);
    await store.installFromAssets((path) async {
      expect(path, 'assets/asr/silero-vad/silero_vad.onnx');
      return ByteData.sublistView(await File(path).readAsBytes());
    });
    expect(store.isReady, isTrue);
    expect(store.tokensPath, isEmpty);
  });

  test('bundled VAD asset matches the pinned size', () {
    final file = File('assets/asr/silero-vad/silero_vad.onnx');
    expect(file.lengthSync(), AsrModelSpec.sileroVad.files['silero_vad.onnx']);
  });

  test(
    'selector routes to offline when native bridge is unavailable',
    () async {
      // 伪就绪模型目录。
      final modelDir = Directory('${dir.path}/asr-model/tiny')
        ..createSync(recursive: true);
      for (final e in _tiny.files.entries) {
        File('${modelDir.path}/${e.key}').writeAsBytesSync(_bytes(e.value));
      }
      final store = OfflineAsrModelStore(Dio(), root: dir, spec: _tiny);
      expect(store.isReady, isTrue);

      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final offline = SherpaSpeechInput(
        store: store,
        recorderFactory: () async => _DenyRecorder(),
      );
      // 测试环境无原生桥 → native.prepare 抛错，选择器必须回退到离线输入。
      final selector = SpeechInputSelector(NativeSpeechInput(), offline);
      addTearDown(offline.dispose);
      addTearDown(selector.dispose);

      final caps = await selector.prepare('zh-CN');
      expect(caps.available, isTrue, reason: '模型就绪时离线可用');

      await expectLater(
        selector.start('cap1', locale: 'zh-CN', onDevice: false),
        throwsA(
          isA<SpeechFailure>().having(
            (f) => f.code,
            'code',
            SpeechFailureCode.permissionDenied,
          ),
        ),
        reason: '无麦克风权限的失败必须来自离线输入（证明路由正确）',
      );
    },
  );
}

class _DenyRecorder implements AsrRecorder {
  @override
  Future<bool> hasPermission({bool request = true}) async => false;
  @override
  Future<Stream<Uint8List>> startPcm() => throw StateError('no');
  @override
  Future<void> stopPcm() async {}
  @override
  Future<void> dispose() async {}
}
