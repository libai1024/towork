import 'dart:convert';

import 'provider_catalog.dart';

export 'provider_catalog.dart';

typedef JsonObject = Map<String, Object?>;

/// Credentials belong to a vault, never to a serializable provider profile.
class ModelProfile {
  ModelProfile({
    required this.model,
    this.region = ProviderRegion.china,
    this.product = ProviderKind.moonshot,
    this.revision = 1,
    this.disableThinking = false,
    this.baseUrl,
  }) {
    if (model.trim().isEmpty || model != model.trim() || revision < 1) {
      throw const ModelFailure(ModelFailureCode.configuration);
    }
    if (descriptor.needsBaseUrl && !isValidCustomBaseUrl(baseUrl)) {
      throw const ModelFailure(ModelFailureCode.configuration);
    }
  }

  /// Whether [host] refers to the local machine (loopback only).
  /// Plaintext HTTP is allowed only on loopback so keys and content never
  /// cross a network unencrypted.
  static bool isLoopbackHost(String host) {
    final lower = host.toLowerCase();
    if (lower == 'localhost') return true;
    if (lower.contains(':')) {
      try {
        final bytes = Uri.parseIPv6Address(lower);
        for (var i = 0; i < 15; i++) {
          if (bytes[i] != 0) return false;
        }
        return bytes[15] == 1;
      } on FormatException {
        return false;
      }
    }
    final parts = lower.split('.');
    if (parts.length != 4) return false;
    for (var i = 0; i < 4; i++) {
      final part = parts[i];
      if (part.isEmpty || (part.length > 1 && part.startsWith('0'))) {
        return false;
      }
      final octet = int.tryParse(part);
      if (octet == null || octet < 0 || octet > 255) return false;
      if (i == 0 && octet != 127) return false;
    }
    return true;
  }

  /// Validates an OpenAI-compatible base URL: remote hosts require HTTPS;
  /// local loopback hosts (`localhost`, `127.0.0.0/8`, `::1`) may use HTTP.
  static bool isValidCustomBaseUrl(String? raw) {
    if (raw == null || raw.isEmpty || raw != raw.trim()) return false;
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment) {
      return false;
    }
    if (uri.scheme == 'https') return true;
    if (uri.scheme == 'http') return isLoopbackHost(uri.host);
    return false;
  }

  /// 仅需要自填地址的服务商使用：OpenAI 兼容接口根地址（远端仅限 https，本机回环允许 http）。
  final String? baseUrl;
  final String model;
  final ProviderRegion region;
  final ProviderKind product;
  final int revision;

  /// 「少思考」意图。具体发什么参数由服务商描述决定，见 [reasoningParameters]。
  final bool disableThinking;

  ProviderDescriptor get descriptor => ProviderCatalog.of(product);

  Uri get completionsUri =>
      descriptor.completionsUri(region, customBase: baseUrl);

  /// 同一个「少思考」意图在各家的写法不同：能关的发 `thinking.disabled`，
  /// 不能关的压到 `reasoning_effort: low`，其余不发，避免被服务商拒绝。
  JsonObject get reasoningParameters {
    if (!disableThinking) return const {};
    return switch (descriptor.thinkingFor(model)) {
      ThinkingControl.toggle => const {
        'thinking': {'type': 'disabled'},
      },
      ThinkingControl.effort => const {'reasoning_effort': 'low'},
      ThinkingControl.none => const {},
    };
  }

  /// 连接测试的输出上限：仅在服务商实际关闭思考时收紧到 128；其余模型
  /// （含自定义接口的本地思考模型）保留 2048，避免思考耗尽额度后判为截断。
  int get probeMaxTokens =>
      disableThinking && descriptor.thinkingFor(model) == ThinkingControl.toggle
      ? 128
      : 2048;

  ModelProfile copyWith({
    String? model,
    int? revision,
    bool? disableThinking,
  }) => ModelProfile(
    model: model ?? this.model,
    region: region,
    product: product,
    revision: revision ?? this.revision,
    disableThinking: disableThinking ?? this.disableThinking,
    baseUrl: baseUrl,
  );
}

enum ModelFailureCode {
  configuration,
  authentication,
  forbidden,
  rateLimited,

  /// 订阅额度或账户余额用尽；与一时的限流不同，等一会儿重试没有用。
  quota,
  unavailableModel,
  provider,
  network,
  timeout,
  cancelled,
  protocol,
  truncated,

  /// The model explicitly ended an incomplete reply at its token ceiling.
  /// No tool arguments from that reply may be used. Retrying is user-driven.
  outputLimit,
  budget,
  contextBudget,
}

/// Deliberately excludes upstream messages, request bodies and credentials.
class ModelFailure implements Exception {
  const ModelFailure(this.code, {this.statusCode});

  final ModelFailureCode code;
  final int? statusCode;

  @override
  String toString() => 'ModelFailure(${code.name}, status: $statusCode)';
}

/// A detachable cancellation signal that is independent of the HTTP library.
class ModelCancellation {
  bool _cancelled = false;
  bool _configurationChanged = false;
  final Set<void Function()> _listeners = {};

  bool get isCancelled => _cancelled;

  /// A change of connection interrupts work but leaves an accepted input
  /// retryable. The first reason wins if the user also taps Stop.
  bool get configurationChanged => _configurationChanged;

  void checkCancelled() {
    if (_configurationChanged) {
      throw const ModelFailure(ModelFailureCode.configuration);
    }
    if (_cancelled) throw const ModelFailure(ModelFailureCode.cancelled);
  }

  void cancel({bool configurationChanged = false}) {
    if (_cancelled) return;
    _configurationChanged = configurationChanged;
    _cancelled = true;
    final pending = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in pending) {
      listener();
    }
  }

  void Function() onCancel(void Function() listener) {
    if (_cancelled) {
      listener();
    } else {
      _listeners.add(listener);
    }
    return () => _listeners.remove(listener);
  }
}

/// Copies JSON deeply so in-flight requests cannot change after approval.
JsonObject immutableJson(JsonObject value) {
  Object? freeze(Object? item) => switch (item) {
    Map<String, Object?> map => Map<String, Object?>.unmodifiable(
      map.map((key, value) => MapEntry(key, freeze(value))),
    ),
    List<Object?> list => List<Object?>.unmodifiable(list.map(freeze)),
    null || String() || bool() || num() => item,
    _ => throw const ModelFailure(ModelFailureCode.configuration),
  };
  // Reject non-JSON numbers before handing a request to a transport.
  try {
    jsonEncode(value);
  } on JsonUnsupportedObjectError {
    throw const ModelFailure(ModelFailureCode.configuration);
  }
  return freeze(value)! as JsonObject;
}

class ModelRequest {
  ModelRequest({
    required this.profile,
    required List<JsonObject> messages,
    List<JsonObject> tools = const [],
    this.maxTokens = 4096,
  }) : messages = List.unmodifiable(messages.map(immutableJson)),
       tools = List.unmodifiable(tools.map(immutableJson)) {
    if (messages.isEmpty || maxTokens < 1 || maxTokens > 32768) {
      throw const ModelFailure(ModelFailureCode.configuration);
    }
  }

  final ModelProfile profile;
  final List<JsonObject> messages;
  final List<JsonObject> tools;
  final int maxTokens;

  JsonObject toJson() => {
    'model': profile.model,
    'messages': messages,
    'stream': true,
    'stream_options': {'include_usage': true},
    'max_tokens': maxTokens,
    ...profile.reasoningParameters,
    if (tools.isNotEmpty) 'tools': tools,
  };
}

sealed class ModelEvent {
  const ModelEvent();
}

class ModelTextDelta extends ModelEvent {
  const ModelTextDelta(this.text);
  final String text;
}

/// Only this terminal event may supply tool calls to the execution layer.
class ModelCompleted extends ModelEvent {
  ModelCompleted({
    required JsonObject assistantMessage,
    required this.finishReason,
    JsonObject? usage,
  }) : assistantMessage = immutableJson(assistantMessage),
       usage = usage == null ? null : immutableJson(usage);

  final JsonObject assistantMessage;
  final String finishReason;
  final JsonObject? usage;

  String get text => assistantMessage['content'] as String? ?? '';
}

abstract interface class ModelDirectory {
  Future<List<String>> listModels(
    Uri endpoint, {
    required String apiKey,
    required ModelCancellation cancellation,
  });
}

abstract interface class ModelGateway {
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
  });
}

/// A transport that may await user consent before submitting a request.
/// Recheck the selected destination once that wait is over.
abstract interface class DeferredModelGateway implements ModelGateway {
  @override
  Stream<ModelEvent> stream(
    ModelRequest request, {
    required String apiKey,
    ModelCancellation? cancellation,
    Future<void> Function()? beforeSend,
  });
}
