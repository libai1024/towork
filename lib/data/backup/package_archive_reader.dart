import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart'
    show
        ArchiveChecksumException,
        ArchiveException,
        ArchiveLimitException,
        ArchiveMacException,
        ArchivePasswordException,
        InputFileStream,
        SinkOutputStream,
        ZipDirectory,
        ZipFileHeader;
import 'package:crypto/crypto.dart';

import 'package_manifest.dart';
import 'package_schema.dart';
import 'package_validator.dart';

/// Validates and streams untrusted portable backup ZIP packages with strict
/// path, symlink, entry-count, size, inflation-ratio and SHA-256 guards.
abstract final class PackageArchiveReader {
  static const List<int> _pngMagic = <int>[
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
  ];
  static const List<int> _jpegMagic = <int>[0xFF, 0xD8, 0xFF];

  static Future<BackupManifest> inspect(File file) async =>
      (await readAndValidate(file)).manifest;

  static Future<({BackupManifest manifest, ValidatedBackupData data})>
  readAndValidate(File file, {Directory? attachmentOutputDir}) async {
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.link) {
      throw const BackupFormatException(BackupFormatException.invalidPath);
    }
    if (type != FileSystemEntityType.file) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    final archiveBytes = await file.length();
    if (archiveBytes > BackupSchema.maxArchiveBytes) {
      throw const BackupFormatException(BackupFormatException.sizeLimit);
    }
    if (archiveBytes < ZipDirectory.eocdSize) {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }

    final input = InputFileStream(file.path);
    try {
      final headersByPath = _scanCentralDirectory(input);
      final manifestHeader = headersByPath[BackupSchema.manifestPath];
      if (manifestHeader == null) {
        throw const BackupFormatException(BackupFormatException.invalidFormat);
      }

      var totalDecompressed = 0;
      final manifestDecoded = _decompressEntry(
        header: manifestHeader,
        maxEntryBytes: BackupSchema.maxManifestBytes,
        totalSoFar: totalDecompressed,
        retainBytes: true,
      );
      totalDecompressed += manifestDecoded.size;

      late final Object? manifestJson;
      try {
        manifestJson = jsonDecode(utf8.decode(manifestDecoded.bytes!));
      } on FormatException {
        throw const BackupFormatException(BackupFormatException.invalidFormat);
      }
      final manifest = BackupManifest.fromJson(manifestJson);

      final tableHeaders = <String, ZipFileHeader>{};
      final attachmentHeaders = <String, ZipFileHeader>{};
      for (final entry in headersByPath.entries) {
        if (entry.key == BackupSchema.manifestPath) continue;
        if (entry.key.startsWith('tables/')) {
          tableHeaders[entry.key] = entry.value;
        } else if (entry.key.startsWith('attachments/')) {
          attachmentHeaders[entry.key] = entry.value;
        } else {
          throw const BackupFormatException(BackupFormatException.invalidPath);
        }
      }

      for (final path in manifest.files.keys) {
        if (path.startsWith('tables/') && !tableHeaders.containsKey(path)) {
          throw const BackupFormatException(
            BackupFormatException.invalidFormat,
          );
        }
      }
      for (final path in tableHeaders.keys) {
        if (!manifest.files.containsKey(path)) {
          throw const BackupFormatException(
            BackupFormatException.invalidFormat,
          );
        }
      }

      final tableFileBytes = <String, Uint8List>{};
      for (final entry in tableHeaders.entries) {
        final expected = manifest.files[entry.key]!;
        final decoded = _decompressEntry(
          header: entry.value,
          maxEntryBytes: BackupSchema.maxTableFileBytes,
          totalSoFar: totalDecompressed,
          retainBytes: true,
        );
        totalDecompressed += decoded.size;
        if (decoded.size != expected.size ||
            decoded.sha256 != expected.sha256) {
          throw const BackupFormatException(BackupFormatException.checksum);
        }
        tableFileBytes[entry.key] = decoded.bytes!;
      }

      final validated = PackageValidator.validate(
        manifest: manifest,
        tableFileBytes: tableFileBytes,
        archiveAttachmentPaths: attachmentHeaders.keys.toSet(),
      );

      if (attachmentOutputDir != null) {
        if (await FileSystemEntity.type(
              attachmentOutputDir.path,
              followLinks: false,
            ) ==
            FileSystemEntityType.link) {
          throw const BackupFormatException(BackupFormatException.invalidPath);
        }
        await attachmentOutputDir.create(recursive: true);
      }

      for (final entry in validated.expectedAttachments.entries) {
        final header = attachmentHeaders[entry.key];
        if (header == null) {
          throw const BackupFormatException(
            BackupFormatException.missingAttachment,
          );
        }
        final fileName = entry.key.substring('attachments/'.length);
        final outFile = attachmentOutputDir == null
            ? null
            : File('${attachmentOutputDir.path}/$fileName');
        final decoded = _decompressEntry(
          header: header,
          maxEntryBytes: BackupSchema.maxBytesForEntry(entry.key),
          totalSoFar: totalDecompressed,
          retainBytes: false,
          outputFile: outFile,
        );
        totalDecompressed += decoded.size;
        if (decoded.size != entry.value.size ||
            decoded.sha256 != entry.value.sha256) {
          if (outFile != null && outFile.existsSync()) outFile.deleteSync();
          throw const BackupFormatException(BackupFormatException.checksum);
        }
        if (!_matchesImageMagic(decoded.headBytes, entry.value.mime)) {
          if (outFile != null && outFile.existsSync()) outFile.deleteSync();
          throw const BackupFormatException(
            BackupFormatException.invalidFormat,
          );
        }
      }

      return (manifest: manifest, data: validated);
    } finally {
      input.closeSync();
    }
  }

  static Map<String, ZipFileHeader> _scanCentralDirectory(
    InputFileStream input,
  ) {
    final dir = ZipDirectory();
    final headersByPath = <String, ZipFileHeader>{};
    var count = 0;
    var totalCompressed = 0;
    var totalUncompressed = 0;

    try {
      for (final header in dir.headers(input, verify: true)) {
        if (++count > BackupSchema.maxArchiveEntries) {
          throw const BackupFormatException(BackupFormatException.sizeLimit);
        }
        if ((header.generalPurposeBitFlag & 0x1) != 0) {
          throw const BackupFormatException(
            BackupFormatException.unsupportedVersion,
          );
        }
        final hostOs = header.versionMadeBy >> 8;
        final unixMode = header.externalFileAttributes >> 16;
        if (hostOs == 3) {
          final fileType = unixMode & 0xf000;
          if (fileType == 0xa000 ||
              (fileType != 0 && fileType != 0x8000 && fileType != 0x4000)) {
            throw const BackupFormatException(
              BackupFormatException.invalidPath,
            );
          }
        }
        final isDir =
            header.filename.endsWith('/') ||
            (hostOs == 0 && (header.externalFileAttributes & 0x10) != 0) ||
            (hostOs == 3 && (unixMode & 0xf000) == 0x4000);
        if (isDir) {
          if (header.filename == 'tables/' ||
              header.filename == 'attachments/') {
            continue;
          }
          throw const BackupFormatException(BackupFormatException.invalidPath);
        }

        BackupSchema.validateArchiveEntryPath(header.filename);
        if (headersByPath.containsKey(header.filename)) {
          throw const BackupFormatException(
            BackupFormatException.invalidFormat,
          );
        }

        final comp = header.compressedSize;
        final uncomp = header.uncompressedSize;
        if (comp < 0 || uncomp < 0) {
          throw const BackupFormatException(
            BackupFormatException.invalidFormat,
          );
        }
        final entryLimit = BackupSchema.maxBytesForEntry(header.filename);
        if (uncomp > entryLimit ||
            exceedsInflation(
              uncompressed: uncomp,
              compressed: comp,
              slack: BackupSchema.entryInflationSlackBytes,
            )) {
          throw const BackupFormatException(BackupFormatException.sizeLimit);
        }
        totalCompressed += comp;
        totalUncompressed += uncomp;
        if (totalUncompressed > BackupSchema.maxTotalUncompressedBytes ||
            exceedsInflation(
              uncompressed: totalUncompressed,
              compressed: totalCompressed,
              slack: BackupSchema.totalInflationSlackBytes,
            )) {
          throw const BackupFormatException(BackupFormatException.sizeLimit);
        }
        headersByPath[header.filename] = header;
      }
      if (dir.filePosition < 0) {
        throw const BackupFormatException(BackupFormatException.invalidFormat);
      }
    } on BackupFormatException {
      rethrow;
    } on ArchivePasswordException {
      throw const BackupFormatException(
        BackupFormatException.unsupportedVersion,
      );
    } on ArchiveLimitException {
      throw const BackupFormatException(BackupFormatException.sizeLimit);
    } on ArchiveException {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    }
    return headersByPath;
  }

  static ({int size, String sha256, Uint8List? bytes, Uint8List headBytes})
  _decompressEntry({
    required ZipFileHeader header,
    required int maxEntryBytes,
    required int totalSoFar,
    required bool retainBytes,
    File? outputFile,
  }) {
    RandomAccessFile? raf;
    File? tempFile;
    if (outputFile != null) {
      tempFile = File('${outputFile.path}.part')..createSync(exclusive: true);
      raf = tempFile.openSync(mode: FileMode.writeOnly);
    }
    final sink = _BoundedHashSink(
      maxEntryBytes: maxEntryBytes,
      compressedBytes: header.compressedSize,
      totalBeforeEntry: totalSoFar,
      retainBytes: retainBytes,
      writer: raf,
    );
    try {
      final zf = header.file;
      if (zf == null || zf.filename != header.filename) {
        throw const BackupFormatException(BackupFormatException.invalidFormat);
      }
      zf
        ..verify = true
        ..throwOnError = true;
      final outStream = SinkOutputStream(sink);
      zf.decompress(outStream);
      outStream.closeSync();
      if (raf != null) {
        raf.flushSync();
        raf.closeSync();
        raf = null;
        tempFile!.renameSync(outputFile!.path);
        tempFile = null;
      }
      return (
        size: sink.length,
        sha256: sink.digestHex,
        bytes: sink.retainedBytes,
        headBytes: sink.headBytes,
      );
    } on BackupFormatException {
      rethrow;
    } on ArchivePasswordException {
      throw const BackupFormatException(
        BackupFormatException.unsupportedVersion,
      );
    } on ArchiveMacException {
      throw const BackupFormatException(BackupFormatException.checksum);
    } on ArchiveChecksumException {
      throw const BackupFormatException(BackupFormatException.checksum);
    } on ArchiveLimitException {
      throw const BackupFormatException(BackupFormatException.sizeLimit);
    } on ArchiveException {
      throw const BackupFormatException(BackupFormatException.invalidFormat);
    } finally {
      try {
        raf?.closeSync();
      } on FileSystemException {
        // Ignore close error on cleanup path.
      }
      if (tempFile != null && tempFile.existsSync()) {
        try {
          tempFile.deleteSync();
        } on FileSystemException {
          // Ignore delete error on cleanup path.
        }
      }
    }
  }

  static bool exceedsInflation({
    required int uncompressed,
    required int compressed,
    required int slack,
  }) => uncompressed > (compressed + slack) * BackupSchema.maxInflationRatio;

  static bool _matchesImageMagic(Uint8List head, String mime) {
    final magic = mime == 'image/png' ? _pngMagic : _jpegMagic;
    if (head.length < magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (head[i] != magic[i]) return false;
    }
    return true;
  }
}

class _DigestCapture implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

class _BoundedHashSink implements Sink<List<int>> {
  _BoundedHashSink({
    required this.maxEntryBytes,
    required this.compressedBytes,
    required this.totalBeforeEntry,
    required this.retainBytes,
    this.writer,
  }) {
    _hashInput = sha256.startChunkedConversion(_digestCapture);
  }

  final int maxEntryBytes;
  final int compressedBytes;
  final int totalBeforeEntry;
  final bool retainBytes;
  final RandomAccessFile? writer;

  final _digestCapture = _DigestCapture();
  late final ByteConversionSink _hashInput;
  final BytesBuilder _builder = BytesBuilder(copy: false);
  final List<int> _head = <int>[];
  int _written = 0;

  int get length => _written;
  String get digestHex => _digestCapture.value!.toString();
  Uint8List? get retainedBytes => retainBytes ? _builder.takeBytes() : null;
  Uint8List get headBytes => Uint8List.fromList(_head);

  @override
  void add(List<int> data) {
    if (data.isEmpty) return;
    _written += data.length;
    final totalNow = totalBeforeEntry + _written;
    if (_written > maxEntryBytes ||
        totalNow > BackupSchema.maxTotalUncompressedBytes ||
        PackageArchiveReader.exceedsInflation(
          uncompressed: _written,
          compressed: compressedBytes,
          slack: BackupSchema.entryInflationSlackBytes,
        )) {
      throw const BackupFormatException(BackupFormatException.sizeLimit);
    }
    if (_head.length < 16) {
      final needed = 16 - _head.length;
      _head.addAll(data.length <= needed ? data : data.take(needed));
    }
    _hashInput.add(data);
    if (retainBytes) {
      _builder.add(Uint8List.fromList(data));
    }
    writer?.writeFromSync(data);
  }

  @override
  void close() => _hashInput.close();
}
