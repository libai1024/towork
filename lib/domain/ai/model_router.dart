import '../settings/model_accounts.dart';
import 'model_gateway.dart';

/// 手动指定的已知纯文字模型。未知能力的自定义模型仍由用户决定。
class SelectedModelCannotSeeImages implements Exception {
  const SelectedModelCannotSeeImages();
}

/// 自动路由没有可用候选。用户可以明确选择一个账户再发送。
class AutomaticModelUnavailable implements Exception {
  const AutomaticModelUnavailable({required this.needsVision});
  final bool needsVision;
}

/// 一次失败后路由该怎么办。
class FailoverAdvice {
  const FailoverAdvice({required this.cooldown, required this.reason});

  /// 这个账户暂停多久。服务商给了重置时间时由调用方覆盖。
  final Duration cooldown;

  /// 冷却原因，展示给用户。
  final String reason;
}

/// 在多个账户之间选择由谁回答。纯函数，不读写任何状态。
abstract final class ModelRouter {
  /// 额度用到这个比例以上的账户排到后面，留给真正需要时再用。
  static const nearlySpent = 0.9;

  /// 按优先级排好的候选账户。
  ///
  /// 排除：没有 Key、不参与路由、在冷却中、已知额度用尽、[exclude] 里的。
  /// [needsVision] 时只留能看图的模型；未收录的模型能力未知，仍然保留，
  /// 排在已知可用的之后。
  static List<ModelAccount> candidates(
    Iterable<ModelAccount> accounts, {
    required DateTime now,
    bool needsVision = false,
    Set<String> exclude = const {},
  }) {
    final scored = <(int, ModelAccount)>[];
    for (final account in accounts) {
      if (!account.hasCredential ||
          !account.autoRoute ||
          exclude.contains(account.id) ||
          account.coolingAt(now)) {
        continue;
      }
      final quota = account.quota?.currentAt(now);
      if (quota != null && quota.exhausted) continue;
      final preset = account.descriptor.preset(account.profile.model);
      var penalty = 0;
      if (needsVision) {
        if (preset != null && !preset.vision) continue;
        if (preset == null) penalty += 2;
      }
      if ((quota?.tightest?.usedRatio ?? 0) >= nearlySpent) penalty += 1;
      scored.add((penalty, account));
    }
    scored.sort((a, b) {
      final byPenalty = a.$1.compareTo(b.$1);
      if (byPenalty != 0) return byPenalty;
      return a.$2.position.compareTo(b.$2.position);
    });
    return [for (final item in scored) item.$2];
  }

  /// 旧版本将原因保存在账户行里。仅额度不足允许余额查询解除冷却。
  static bool isQuotaReason(String? reason) =>
      reason == adviceFor(ModelFailureCode.quota)!.reason;

  /// 切换模型能解决原模型不存在或无权访问的问题。额度、密钥和
  /// 服务商限流属于账户，不能靠切换模型绕过。
  static bool clearsModelCooldown(ModelAccount before, ModelProfile after) =>
      before.profile.model != after.model &&
      (before.cooldownReason ==
              adviceFor(ModelFailureCode.unavailableModel)!.reason ||
          before.cooldownReason ==
              adviceFor(ModelFailureCode.forbidden)!.reason);

  /// 哪些失败值得换一个账户重试。
  ///
  /// 额度、限流、鉴权、权限、模型不存在、服务商故障：换账户有意义。
  /// 网络、超时、取消、协议、预算：换账户也解决不了，交给用户重试。
  static FailoverAdvice? adviceFor(ModelFailureCode code) => switch (code) {
    ModelFailureCode.quota => const FailoverAdvice(
      cooldown: Duration(hours: 1),
      reason: '额度已用尽',
    ),
    ModelFailureCode.rateLimited => const FailoverAdvice(
      cooldown: Duration(minutes: 1),
      reason: '请求过于频繁',
    ),
    ModelFailureCode.authentication => const FailoverAdvice(
      cooldown: Duration(days: 365),
      reason: 'Key 无效',
    ),
    ModelFailureCode.forbidden => const FailoverAdvice(
      cooldown: Duration(hours: 6),
      reason: '没有访问权限',
    ),
    ModelFailureCode.unavailableModel => const FailoverAdvice(
      cooldown: Duration(hours: 6),
      reason: '模型不可用',
    ),
    ModelFailureCode.provider => const FailoverAdvice(
      cooldown: Duration(minutes: 2),
      reason: '服务暂时异常',
    ),
    _ => null,
  };

  /// 运行记录里的失败码（`model_quota` 这种）对应的建议。
  static FailoverAdvice? adviceForRunFailure(String? failureCode) {
    if (failureCode == null || !failureCode.startsWith('model_')) return null;
    final name = failureCode.substring('model_'.length);
    for (final code in ModelFailureCode.values) {
      if (code.name == name) return adviceFor(code);
    }
    return null;
  }
}
