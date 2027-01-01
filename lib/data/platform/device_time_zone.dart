import 'package:flutter/services.dart';

/// Read on demand so changing the system zone needs no app restart.
Future<String> readDeviceTimeZone() async =>
    await const MethodChannel('towork/time-zone')
        .invokeMethod<String>('current') ??
    '';
