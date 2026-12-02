import 'dart:io';

import 'package:flutter/services.dart';

/// Pulls a fixed Today request from the Android or iOS host. The push is just a wakeup;
/// a cold start can still drain the request when the workspace becomes ready.
class TodayWidgetEntry {
  TodayWidgetEntry({bool? supported, MethodChannel? channel})
    : channel = channel ?? (Platform.isIOS ? iosChannel : androidChannel),
      _supported = supported ?? (Platform.isAndroid || Platform.isIOS);

  static const iosChannel = MethodChannel('towork/ios-today-widget-entry');
  static const androidChannel = MethodChannel(
    'towork/android-today-widget-entry',
  );

  final MethodChannel channel;
  final bool _supported;
  bool _active = false;

  Future<void> start(void Function() openToday) async {
    if (!_supported || _active) return;
    _active = true;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'openTodayAvailable') await _drain(openToday);
      return null;
    });
    await _drain(openToday);
  }

  Future<void> _drain(void Function() openToday) async {
    if (!_active) return;
    final Object? pending;
    try {
      pending = await channel.invokeMethod<Object?>('takeOpenToday');
    } on MissingPluginException {
      return; // Older base package.
    } on PlatformException {
      return;
    }
    if (_active && pending == true) openToday();
  }

  void dispose() {
    if (!_active) return;
    _active = false;
    channel.setMethodCallHandler(null);
  }
}
