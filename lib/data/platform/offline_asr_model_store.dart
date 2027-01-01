import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'offline_asr_install.dart';

/// 资产字节加载器（app 层注入 rootBundle.load，data 层不依赖 services）。
typedef AssetByteLoader = Future<ByteData> Function(String assetPath);

/// 流式把资产复制到目标路径（Android 原生 AssetManager 流），避免把
/// 两百多 MB 的模型整体读进内存。由 app 层注入；缺省时退回 [AssetByteLoader]。
typedef AssetFileCopier = Future<void> Function(
  String assetPath,
  String targetPath,
);

/// Resolves a read-only file in the app bundle only after the platform has
/// checked its size and SHA-256 against the pinned manifest.
typedef VerifiedSpeechAsset = Future<String?> Function(
  String asset,
  int bytes,
  String sha256,
);

enum AsrModelFamily { senseVoice, sileroVad }

/// 一个离线模型的文件清单与来源。字节数取自官方 HF 元数据，不匹配即判损坏。
class AsrModelSpec {
  const AsrModelSpec({
    required this.id,
    required this.family,
    required this.files,
    required this.modelFile,
    this.sha256 = const {},
    this.tokensFile,
    this.repo,
    this.assetDir,
  });

  /// 本地目录名（`<root>/asr-model/<id>`）。
  final String id;
  final AsrModelFamily family;
  final Map<String, int> files;
  final Map<String, String> sha256;
  final String modelFile;
  final String? tokensFile;

  /// HF 仓库；null 表示只随包提供、不支持联网下载。
  final String? repo;

  /// pubspec 注册的内置资产目录；null 表示只能下载。
  final String? assetDir;

  int get totalBytes => files.values.reduce((a, b) => a + b);

  /// 内置 SenseVoiceSmall int8（中英日韩粤，开启 ITN 后带标点与数字
  /// 规整，Apache-2.0 等见 sherpa-onnx 发布页）。约 228MB，随包提供。
  /// 注意：2025-09-09 版是粤语微调、官方明确不支持标点，故选 2024-07-17。
  /// HF 仓库仅作资产损坏时的联网兜底。
  static const senseVoiceInt8 = AsrModelSpec(
    id: 'sense-voice-int8-2024-07-17',
    family: AsrModelFamily.senseVoice,
    repo: 'csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17',
    assetDir: 'assets/asr/sense-voice-int8',
    modelFile: 'model.int8.onnx',
    tokensFile: 'tokens.txt',
    files: {'model.int8.onnx': 239233841, 'tokens.txt': 315894},
    sha256: {
      'model.int8.onnx':
          'c71f0ce00bec95b07744e116345e33d8cbbe08cef896382cf907bf4b51a2cd51',
      'tokens.txt':
          'f449eb28dc567533d7fa59be34e2abca8784f771850c78a47fb731a31429a1dc',
    },
  );

  /// 早期版本随包的 Paraformer 安装目录；升级后清理以回收约 78MB。
  static const retiredIds = ['paraformer-zh-small'];

  /// 随包 Silero VAD（约 0.6MB），用于分句与实时预览。
  static const sileroVad = AsrModelSpec(
    id: 'silero-vad',
    family: AsrModelFamily.sileroVad,
    assetDir: 'assets/asr/silero-vad',
    modelFile: 'silero_vad.onnx',
    files: {'silero_vad.onnx': 643854},
    sha256: {
      'silero_vad.onnx':
          '9e2449e1087496d8d4caba907f23e0bd3f78d91fa552479bb9c23ac09cbb1fd6',
    },
  );
}

/// 离线模型的本地安装：随包资产首启复制到本地，或从 HF（失败切镜像）
/// 逐文件下载，文件级断点续传。默认是内置 SenseVoice。
class OfflineAsrModelStore {
  OfflineAsrModelStore(
    this._dio, {
    required this.root,
    this.spec = AsrModelSpec.senseVoiceInt8,
  });

  final Dio _dio;
  final Directory root;
  final AsrModelSpec spec;

  List<String> get _mirrors => [
    if (spec.repo case final repo?) ...[
      'https://huggingface.co/$repo/resolve/main',
      // 大陆可达镜像；内容与 HF 同源。
      'https://hf-mirror.com/$repo/resolve/main',
    ],
  ];

  /// 内置识别模型的资产目录、总量与清单。
  static final assetDir = AsrModelSpec.senseVoiceInt8.assetDir!;
  static int get totalBytes => AsrModelSpec.senseVoiceInt8.totalBytes;
  static Map<String, int> get expectedBytes =>
      Map.unmodifiable(AsrModelSpec.senseVoiceInt8.files);

  /// 删除已退役模型的安装目录（升级后回收空间）。
  static Future<void> removeRetired(Directory root) async {
    for (final id in AsrModelSpec.retiredIds) {
      final dir = Directory('${root.path}/asr-model/$id');
      if (await dir.exists()) await dir.delete(recursive: true);
    }
  }

  Map<String, int> get _expectedBytes => spec.files;

  Directory get _dir => Directory('${root.path}/asr-model/${spec.id}');
  Map<String, String>? _bundle;
  bool get usesBundledFiles => _bundle != null;

  String _path(String name) => _bundle?[name] ?? _target(name).path;
  String get modelPath => _path(spec.modelFile);
  String get tokensPath =>
      spec.tokensFile == null ? '' : _path(spec.tokensFile!);

  /// Publish all paths together. Never mix a stale vocabulary with a new
  /// model, or use a bundle path as a staging or deletion target.
  Future<bool> useVerifiedBundle(VerifiedSpeechAsset resolve) async {
    final assets = spec.assetDir;
    if (assets == null) return false;
    final paths = <String, String>{};
    for (final entry in _expectedBytes.entries) {
      final hash = spec.sha256[entry.key];
      if (hash == null) return false;
      final path = await resolve('$assets/${entry.key}', entry.value, hash);
      if (path == null || !_matchesLength(path, entry.value)) return false;
      paths[entry.key] = path;
    }
    _bundle = paths;
    return true;
  }

  bool _matchesLength(String path, int bytes) {
    final stat = File(path).statSync();
    return stat.type == FileSystemEntityType.file && stat.size == bytes;
  }

  /// Old iOS copies are app-managed caches. Remove known files only once all
  /// immutable replacements have been verified. A cleanup failure is harmless.
  Future<void> removeRedundantCopy() async {
    if (!usesBundledFiles || !isReady || !await _dir.exists()) return;
    await withAsrInstallLock(_dir, () async {
      if (!isReady) return;
      for (final name in _expectedBytes.keys) {
        for (final suffix in ['', '.verified', '.part']) {
          final local = _target('$name$suffix');
          if (await local.exists() &&
              !await FileSystemEntity.identical(local.path, _path(name))) {
            await local.delete();
          }
        }
      }
    });
  }

  bool get isReady => !kIsWeb && _expectedBytes.keys.every(_fileComplete);

  Future<void> delete() => withAsrInstallLock(_dir, () async {
    if (await _dir.exists()) await _dir.delete(recursive: true);
  });

  Future<void>? _installing;

  /// 同引擎共享一次复制。主界面与快问会在持锁后重新检查对方的安装结果。
  Future<void> installFromAssets(
    AssetByteLoader load, {
    AssetFileCopier? copy,
    void Function(int installedBytes)? onProgress,
  }) {
    if (kIsWeb) return Future.value();
    if (spec.assetDir == null) {
      return Future.error(StateError('${spec.id} is not bundled'));
    }
    if (isReady) {
      onProgress?.call(spec.totalBytes);
      return Future.value();
    }
    _bundle = null;
    return _installing ??= _install(
      onProgress: onProgress,
      stage: (name, part, publish, _) async {
        final assetPath = '${spec.assetDir}/$name';
        if (copy != null) {
          await copy(assetPath, part.path);
        } else {
          final asset = await load(assetPath);
          if (asset.lengthInBytes != _expectedBytes[name]) {
            throw StateError('asset size mismatch: $name');
          }
          await part.writeAsBytes(
            asset.buffer.asUint8List(asset.offsetInBytes, asset.lengthInBytes),
            flush: true,
          );
        }
        await publish();
      },
    ).whenComplete(() => _installing = null);
  }

  /// 逐文件下载，已验证的文件可复用。镜像也必须通过同一份清单校验。
  Future<void> download({
    void Function(int downloadedBytes)? onProgress,
    CancelToken? cancelToken,
  }) async {
    if (usesBundledFiles && isReady) {
      onProgress?.call(spec.totalBytes);
      return;
    }
    if (_mirrors.isEmpty) {
      throw StateError('${spec.id} has no download source');
    }
    _bundle = null;
    await _install(
      cancelToken: cancelToken,
      onProgress: onProgress,
      stage: (name, part, publish, done) async {
        for (final base in _mirrors) {
          try {
            await _dio.download(
              '$base/$name',
              part.path,
              cancelToken: cancelToken,
              options: Options(
                headers: const {'Accept': 'application/octet-stream'},
              ),
              onReceiveProgress: (count, _) => onProgress?.call(done + count),
            );
            await publish();
            return;
          } on DioException catch (error) {
            if (CancelToken.isCancel(error)) rethrow;
          } on FileSystemException {
            rethrow;
          } on StateError {
            // Reject incomplete or mismatched bytes and try the next mirror.
          }
        }
        throw StateError('model download failed: $name');
      },
    );
  }

  Future<void> _install({
    required Future<void> Function(
      String name,
      File part,
      Future<void> Function() publish,
      int done,
    )
    stage,
    void Function(int)? onProgress,
    CancelToken? cancelToken,
  }) => withAsrInstallLock(_dir, () async {
    final missing = <String>[];
    var done = 0;
    for (final entry in _expectedBytes.entries) {
      if (cancelToken?.cancelError case final error?) throw error;
      final name = entry.key;
      if (await adoptAsrFile(_target(name), entry.value, spec.sha256[name])) {
        done += entry.value;
      } else {
        if (cancelToken?.cancelError case final error?) throw error;
        await discardRejectedAsrFile(_target(name));
        missing.add(name);
      }
    }
    onProgress?.call(done);
    if (missing.isEmpty) return;
    await withAsrStaging(_dir, _expectedBytes.keys, (staging) async {
      for (final name in missing) {
        if (cancelToken?.cancelError case final error?) throw error;
        final part = File('${staging.path}/$name.part');
        final size = _expectedBytes[name]!;
        await stage(
          name,
          part,
          () => publishAsrFile(
            part,
            _target(name),
            size,
            spec.sha256[name],
            cancelToken: cancelToken,
          ),
          done,
        );
        done += size;
        onProgress?.call(done);
      }
    });
    if (!isReady) throw StateError('Incomplete offline model installation');
  }, cancelToken: cancelToken);

  File _target(String name) => File('${_dir.path}/$name');

  bool _fileComplete(String name) => usesBundledFiles
      ? _matchesLength(_path(name), _expectedBytes[name]!)
      : asrFileReady(_target(name), _expectedBytes[name]!, spec.sha256[name]);
}
