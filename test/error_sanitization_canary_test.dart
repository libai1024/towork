import 'package:flutter_test/flutter_test.dart';
import 'package:towork/core/agent/agent_run_card.dart';
import 'package:towork/core/ai/model_failure_text.dart';
import 'package:towork/domain/ai/model_gateway.dart';
import 'package:towork/domain/settings/model_settings.dart';
import 'package:towork/features/chat/widgets/chat_input_bar.dart';

/// 错误脱敏 canary：UI 边界文案永不携带原始异常。
/// 覆盖三处出口——chatFailureMessage（异常 → 文案）、
/// runFailureMessage（失败码 → 文案）、speechProblemMessage（语音
/// problem 白名单）。真实泄漏物（API Key、绝对路径、上游 JSON）
/// 用一个合成字符串模拟。
void main() {
  const leaked =
      'NoSuchFileException: /Users/fixture/secret/credentials.json '
      'Bearer sk-abcdef1234567890 upstream body '
      '{"error":{"message":"Invalid API key provided","code":401}}';

  test('missing-key guidance works for any selected provider', () {
    final message = chatFailureMessage(
      const SettingsFailure(SettingsFailureCode.missingKey),
    );
    expect(message, contains('模型连接'));
    expect(message, isNot(contains('Kimi')));
  });

  test('chatFailureMessage never surfaces raw error text', () {
    final messages = [
      chatFailureMessage(leaked),
      chatFailureMessage(Exception(leaked)),
      chatFailureMessage(StateError(leaked)),
    ];
    expect(messages, isNotEmpty);
    for (final message in messages) {
      expect(message, isNot(contains('sk-abcdef1234567890')));
      expect(message, isNot(contains('/Users/fixture')));
      expect(message, isNot(contains('{"error"')));
      expect(message, isNot(contains('Invalid API key')));
      expect(message, isNot(contains(leaked)));
    }
  });

  test(
    'provider failure gives consistent recovery guidance without raw details',
    () {
      const error = ModelFailure(ModelFailureCode.provider, statusCode: 503);
      final message = runFailureMessage('model_provider');
      expect(message, contains('稍后重试'));
      expect(message, contains('切换模型'));
      expect(message, isNot(contains('503')));
      expect(message, isNot(runFailureMessage('model_network')));
      expect(chatFailureMessage(error), message);
      expect(describeModelSettingsError(error), message);
    },
  );

  test('output exhaustion has its own actionable message', () {
    final output = runFailureMessage('model_outputLimit');
    expect(output, contains('长度上限'));
    expect(output, contains('重试'));
    expect(output, isNot(runFailureMessage('model_budget')));
    expect(output, isNot(runFailureMessage('model_contextBudget')));
  });

  test('runFailureMessage never surfaces raw failure codes', () {
    final messages = [
      runFailureMessage(leaked),
      runFailureMessage('unreviewed_future_code'),
      runFailureMessage(null),
    ];
    for (final message in messages) {
      expect(message, isNot(contains('sk-abcdef1234567890')));
      expect(message, isNot(contains('/Users/fixture')));
      expect(message, isNot(contains('{"error"')));
      expect(message, isNot(contains('unreviewed_future_code')));
    }
  });

  test('speechProblemMessage passes only allow-listed local copy', () {
    // 已知稳定文案原样放行（Toast 提示语义不变）。
    expect(speechProblemMessage('发送失败，文字已保留', hasDraft: true), '发送失败，文字已保留');
    expect(speechProblemMessage('没有听清，请再说一次'), '没有听清，请再说一次');
    for (final problem in ['语音输入已中断', '录音已中断']) {
      expect(speechProblemMessage(problem), problem);
      expect(speechProblemMessage(problem, hasDraft: true), '录音中断，文字已保留在输入框。');
    }
    // 未知/原始异常一律退回通用文案。
    const fallback = '语音输入失败，请重试。';
    expect(speechProblemMessage('发送失败，文字已保留'), fallback);
    expect(speechProblemMessage(leaked, hasDraft: true), '语音输入失败，文字已保留。');
    expect(speechProblemMessage(null), fallback);
    for (final message in [
      speechProblemMessage(leaked),
      speechProblemMessage('Bad state: Future already completed'),
    ]) {
      expect(message, fallback);
      expect(message, isNot(contains('sk-')));
      expect(message, isNot(contains('/Users')));
      expect(message, isNot(contains('{')));
    }
  });
}
