import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/data/platform/offline_asr_model_store.dart';

const _spec = AsrModelSpec(
  id: 'fixture',
  family: AsrModelFamily.senseVoice,
  assetDir: 'assets/asr/test',
  repo: 'org/tiny',
  modelFile: 'weights',
  files: {'weights': 4, 'vocabulary': 2},
);

OfflineAsrModelStore _store(Directory dir) =>
    OfflineAsrModelStore(Dio(), root: dir, spec: _spec);

Future<ByteData> _neverLoad(String path) =>
    throw StateError('Expected a streaming copy');

List<int> _source(String asset) =>
    asset.endsWith('weights') ? const [1, 3, 5, 7] : const [9, 8];

Future<List<String>> _secondInstance(String root, SendPort ready) =>
    Isolate.run(() async {
      final peer = _store(Directory(root));
      final copies = <String>[];
      ready.send(null);
      await peer.installFromAssets(
        _neverLoad,
        copy: (asset, target) async {
          copies.add(asset);
          await File(target).writeAsBytes(_source(asset));
        },
      );
      return copies;
    });

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('towork-asr-install-');
  });
  tearDown(() async => root.delete(recursive: true));

  Iterable<FileSystemEntity> unfinished() => root
      .listSync(recursive: true)
      .where(
        (f) =>
            f.path.endsWith('.part') ||
            f.uri.pathSegments.any((part) => part.startsWith('.install-')),
      );

  test(
    'Quick Ask waits for the main isolate to publish a complete model',
    () async {
      final started = Completer<void>(), finish = Completer<void>();
      final main = _store(root);
      final primary = main.installFromAssets(
        _neverLoad,
        copy: (asset, target) async {
          if (asset.endsWith('weights')) {
            await File(target).writeAsBytes([1, 3]);
            started.complete();
            await finish.future;
          }
          await File(target).writeAsBytes(_source(asset));
        },
      );
      final peerReady = ReceivePort();
      addTearDown(peerReady.close);
      await started.future;
      final peer = _secondInstance(root.path, peerReady.sendPort);
      final settled = Future.wait([primary.then((_) => <String>[]), peer]);
      await peerReady.first;
      await Future<void>.delayed(const Duration(milliseconds: 120));
      final readyEarly = _store(root).isReady;
      finish.complete();
      final results = await settled;
      expect(readyEarly, isFalse);
      expect(results.last, isEmpty);
      expect(main.isReady, isTrue);
      expect(await File(main.modelPath).readAsBytes(), _source('weights'));
      expect(unfinished(), isEmpty);
    },
  );

  test(
    'an interrupted native copy leaves no part and the next owner can retry',
    () async {
      final main = _store(root);
      final attempts = <String>[];
      await expectLater(
        main.installFromAssets(
          _neverLoad,
          copy: (asset, target) async {
            attempts.add(target);
            await File(target).writeAsBytes([0, 0]);
            throw const FileSystemException('interrupted');
          },
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(main.isReady, isFalse);
      expect(unfinished(), isEmpty);
      await _store(root).installFromAssets(
        _neverLoad,
        copy: (asset, target) async {
          attempts.add(target);
          await File(target).writeAsBytes(_source(asset));
        },
      );
      expect(attempts[0], isNot(attempts[1]));
      expect(main.isReady, isTrue);
      expect(unfinished(), isEmpty);
    },
  );

  test(
    'an interrupted owner does not strand the peer or its partial files',
    () async {
      final main = _store(root);
      final started = Completer<void>(), finish = Completer<void>();
      final primary = main.installFromAssets(
        _neverLoad,
        copy: (asset, target) async {
          if (asset.endsWith('weights')) {
            await File(target).writeAsBytes(_source(asset));
            return;
          }
          started.complete();
          await finish.future;
          throw const FileSystemException('window closed');
        },
      );
      final failed = expectLater(primary, throwsA(isA<FileSystemException>()));
      await started.future;
      final copied = <String>[];
      final recovery = _store(root).installFromAssets(
        _neverLoad,
        copy: (asset, target) async {
          copied.add(asset);
          await File(target).writeAsBytes(_source(asset));
        },
      );
      finish.complete();
      await Future.wait([failed, recovery]);
      expect(copied, ['assets/asr/test/vocabulary']);
      expect(main.isReady, isTrue);
      expect(unfinished(), isEmpty);
    },
  );

  test('a retry clears crash leftovers and retains completed files', () async {
    final store = _store(root);
    final model = File(store.modelPath);
    await model.parent.create(recursive: true);
    await model.writeAsBytes(_source('weights'));
    await File('${model.path}.part').writeAsBytes([1]);
    final staging = await model.parent.createTemp('.install-');
    await File('${staging.path}/old.part').writeAsBytes([1]);
    final copies = <String>[];
    await store.installFromAssets(
      _neverLoad,
      copy: (asset, target) async {
        copies.add(asset);
        await File(target).writeAsBytes(_source(asset));
      },
    );
    expect(copies, ['assets/asr/test/vocabulary']);
    expect(unfinished(), isEmpty);
  });

  test('cancelled downloads never queue work after an asset copy', () async {
    final store = _store(root);
    final started = Completer<void>(), finish = Completer<void>();
    final primary = store.installFromAssets(
      _neverLoad,
      copy: (asset, target) async {
        if (asset.endsWith('weights')) {
          started.complete();
          await finish.future;
        }
        await File(target).writeAsBytes(_source(asset));
      },
    );
    await started.future;
    final token = CancelToken();
    final download = _store(root).download(cancelToken: token);
    final cancelled = expectLater(
      download,
      throwsA(
        isA<DioException>().having(
          (error) => CancelToken.isCancel(error),
          'cancelled',
          isTrue,
        ),
      ),
    );
    token.cancel();
    try {
      await cancelled.timeout(const Duration(seconds: 2));
    } finally {
      finish.complete();
      await primary;
    }
    expect(store.isReady, isTrue);
    expect(unfinished(), isEmpty);
  });
}
