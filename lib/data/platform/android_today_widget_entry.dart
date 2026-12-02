import 'dart:io';

import 'package:flutter/services.dart';

/// Pulls a fixed Today request from the Android host. The push is just a wakeup;
/// a cold start can still drain the request when the workspace becomes ready.
class AndroidTodayWidgetEntry {
  AndroidTodayWidgetEntry({
    bool? supported,
    this.channel = const MethodChannel('towork/android-today-widget-entry'),
  }) : _supported = supported ?? Platform.isAndroid;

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
      return; // Older Android base package.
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
