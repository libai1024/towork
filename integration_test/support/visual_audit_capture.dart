import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Capture only the app boundary and write to the current test's isolated
/// directory. No status bar, system notifications or other applications.
Future<void> captureAuditFrame({
  required GlobalKey boundaryKey,
  required String platform,
  required String scene,
  required ThemeMode theme,
  required Map<String, String> shots,
  required Directory auditDir,
}) async {
  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: 1.5);
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final filename = 'audit-$platform-$scene-${theme.name}';
    final png = bytes!.buffer.asUint8List();
    shots[filename] = base64Encode(png);
    if (const bool.fromEnvironment('DEVICE_SCREENSHOTS')) {
      await File('${auditDir.path}/$filename.png').writeAsBytes(png);
    }
  } finally {
    image.dispose();
  }
}
