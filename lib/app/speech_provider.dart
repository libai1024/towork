import 'package:towork/l10n/strings.dart';

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart'
    show MethodChannel, PlatformException, rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart' show SqlError, SqliteException;

import '../data/platform/native_speech_input.dart';
import '../data/platform/offline_asr_model_store.dart';
import '../data/platform/sherpa_speech_input.dart';
import '../data/platform/speech_input_selector.dart';
import '../domain/speech/speech_input.dart';

/// Android streams from the APK. iOS can read verified files in place.
/// Keep the large asset out of the Dart heap on both mobile platforms.
const _assetChannel = MethodChannel('towork/assets');
AssetFileCopier? _assetCopier(AsrModelSpec spec) {
  if (Platform.isAndroid) {
    return (asset, target) => _assetChannel.invokeMethod<void>('copyAsset', {
      'asset': asset,
      'target': target,
      'bytes': spec.files[asset.split('/').last],
    });
  }
  if (Platform.isIOS) {
    // The in-place asset failed verification. Adopt a verified older
    // installation if available, never read unverified bytes into memory.
    return (_, _) async => throw StateError('Invalid bundled speech asset');
  }
  return null;
}

Future<String?> _resolveBundle(String asset, int bytes, String sha256) =>
    _assetChannel.invokeMethod<String>('verifiedSpeechAsset', {
      'asset': asset,
      'bytes': bytes,
      'sha256': sha256,
    });

Future<OfflineAsrModelStore> _prepareStore(AsrModelSpec spec) async {
  final support = await getApplicationSupportDirectory();
  final store = OfflineAsrModelStore(Dio(), root: support, spec: spec);
  if (spec.family == AsrModelFamily.senseVoice) {
    await OfflineAsrModelStore.removeRetired(support).catchError((_) {});
  }
  if (Platform.isIOS && await store.useVerifiedBundle(_resolveBundle)) {
    unawaited(store.removeRedundantCopy().catchError((_) {}));
    return store;
  }
  await store.installFromAssets(rootBundle.load, copy: _assetCopier(spec));
  return store;
}

/// Publish only ready stores. First capture shares the ongoing preparation.
final offlineAsrStoreProvider = FutureProvider<OfflineAsrModelStore>(
  (_) => _prepareStore(AsrModelSpec.senseVoiceInt8),
);

int get offlineAsrModelTotalBytes => OfflineAsrModelStore.totalBytes;

final offlineVadStoreProvider = FutureProvider<OfflineAsrModelStore>(
  (_) => _prepareStore(AsrModelSpec.sileroVad),
);

bool get _preferOffline => Platform.isAndroid || Platform.isIOS;

final prefetchOfflineSpeechProvider = Provider<void Function()>(
  (ref) => () {
    if (!_preferOffline) return;
    ref.read(offlineAsrStoreProvider.future).ignore();
    ref.read(offlineVadStoreProvider.future).ignore();
  },
);

/// 每次开始录音时解析引擎：内置 SenseVoice + VAD（分句与实时预览）。
final asrEngineLoaderProvider = Provider<AsrEngineLoader>((ref) {
  Future<OfflineAsrModelStore> load(
    FutureProvider<OfflineAsrModelStore> provider,
  ) {
    // Prefetch failures are cached by Riverpod. Retry on a new request, never
    // while an earlier request is still loading or in a background loop.
    final state = ref.read(provider);
    if (!state.isLoading &&
        (state.hasError || state.valueOrNull?.isReady == false)) {
      return ref.refresh(provider.future);
    }
    return ref.read(provider.future);
  }

  return () async {
    final preview = load(offlineVadStoreProvider).then<String?>(
      (store) => store.isReady ? store.modelPath : null,
      onError: (Object _) => null,
    );
    try {
      final bundled = await load(offlineAsrStoreProvider);
      return SherpaSpeechInput.engineOf(bundled, vadPath: await preview);
    } catch (error) {
      // Android asset copy, POSIX ENOSPC, or a full model lock store.
      if (error is PlatformException && error.code == 'no_space' ||
          error is FileSystemException && error.osError?.errorCode == 28 ||
          error is SqliteException &&
              error.resultCode == SqlError.SQLITE_FULL) {
        throw const SpeechFailure(SpeechFailureCode.storage);
      }
      rethrow;
    }
  };
});

/// 离线语音模型状态：未就绪 / 内置安装中 / 下载中（进度）/ 就绪 / 失败。
class OfflineAsrModelState {
  const OfflineAsrModelState({
    this.ready = false,
    this.installing = false,
    this.downloading = false,
    this.downloadedBytes = 0,
    this.error,
  });
  final bool ready;
  final bool installing;
  final bool downloading;
  final int downloadedBytes;
  final String? error;
}

class OfflineAsrModelController extends StateNotifier<OfflineAsrModelState> {
  OfflineAsrModelController(this._store) : super(const OfflineAsrModelState());
  final OfflineAsrModelStore _store;
  CancelToken? _cancel;

  void refresh() {
    if (state.downloading || state.installing) return;
    state = OfflineAsrModelState(ready: _store.isReady);
  }

  /// 从随包资产安装模型（无需网络）。冷启动已在后台尝试，这里用于
  /// 弹层打开时的兜底/进度展示；与后台安装共享同一次安装。
  Future<void> install() async {
    if (state.installing || state.downloading) return;
    if (_store.isReady) {
      state = const OfflineAsrModelState(ready: true);
      return;
    }
    state = const OfflineAsrModelState(installing: true);
    try {
      await _store.installFromAssets(
        rootBundle.load,
        copy: _assetCopier(_store.spec),
      );
      state = const OfflineAsrModelState(ready: true);
    } catch (_) {
      // 回到下载兜底；失败原因多为包体异常，提示用户联网下载。
      state = const OfflineAsrModelState();
    }
  }

  Future<void> download() async {
    if (state.downloading || _store.isReady) return;
    _cancel = CancelToken();
    state = const OfflineAsrModelState(downloading: true);
    try {
      await _store.download(
        cancelToken: _cancel,
        onProgress: (bytes) {
          state = OfflineAsrModelState(
            downloading: true,
            downloadedBytes: bytes,
          );
        },
      );
      state = const OfflineAsrModelState(ready: true);
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) {
        state = const OfflineAsrModelState();
        return;
      }
      state = OfflineAsrModelState(
        error: strings.modelDownloadFailedCheckYourConnectionAnd,
      );
    } catch (_) {
      state = OfflineAsrModelState(
        error: strings.modelDownloadFailedTryAgainLater,
      );
    } finally {
      _cancel = null;
    }
  }

  void cancelDownload() => _cancel?.cancel();

  /// 放弃安装等待（资产复制本身不中断，仅解除 UI 等待态）。
  void cancelInstall() {
    if (state.installing) state = const OfflineAsrModelState();
  }

  Future<void> delete() async {
    await _store.delete();
    state = const OfflineAsrModelState();
  }
}

/// store 未就绪时的占位（路径指向临时目录，任何检查都返回未就绪）。
OfflineAsrModelStore _placeholderStore() => OfflineAsrModelStore(
  Dio(),
  root: Directory('${Directory.systemTemp.path}/towork-asr-placeholder'),
);

final offlineAsrModelProvider =
    StateNotifierProvider<OfflineAsrModelController, OfflineAsrModelState>((
      ref,
    ) {
      final store = ref.watch(offlineAsrStoreProvider).valueOrNull;
      final controller = OfflineAsrModelController(
        store ?? _placeholderStore(),
      );
      controller.refresh();
      return controller;
    });

/// Inspect existing files or an in-progress prefetch. The diagnostic screen
/// alone must not initiate an install, cleanup or permission prompt.
final offlineSpeechReadyProvider = Provider<Future<bool> Function()>(
  (ref) => () async {
    try {
      if (ref.exists(offlineAsrStoreProvider)) {
        return (await ref.read(offlineAsrStoreProvider.future)).isReady;
      }
      final store = OfflineAsrModelStore(
        Dio(),
        root: await getApplicationSupportDirectory(),
      );
      return store.isReady ||
          Platform.isIOS && await store.useVerifiedBundle(_resolveBundle);
    } catch (_) {
      return false;
    }
  },
);

/// 离线输入（预热用）。
final _offlineSpeechProvider = Provider<SherpaSpeechInput>((ref) {
  final input = SherpaSpeechInput(
    loadEngine: ref.watch(asrEngineLoaderProvider),
    inspectReady: ref.watch(offlineSpeechReadyProvider),
  );
  ref.onDispose(() => unawaited(input.dispose()));
  return input;
});

/// Mobile hosts use the bundled recognizer. macOS can also use system ASR.
final speechInputProvider = Provider<SpeechInput>((ref) {
  final input = SpeechInputSelector(
    NativeSpeechInput(),
    ref.watch(_offlineSpeechProvider),
    preferOffline: _preferOffline,
  );
  ref.onDispose(() => unawaited(input.dispose()));
  return input;
});

/// 预热入口：`ref.read(warmOfflineSpeechProvider)` 得到可调用函数。
final warmOfflineSpeechProvider = Provider<Future<void> Function()>((ref) {
  final offline = ref.watch(_offlineSpeechProvider);
  return offline.warmUp;
});
