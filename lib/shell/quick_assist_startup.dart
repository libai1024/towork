import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:towork/l10n/strings.dart';

import '../app/assist_provider.dart';
import '../core/widgets/app_button.dart';
import '../features/quick_assist/quick_assist_sheet.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';

/// 工作区还没就绪时面板的样子。
///
/// 加载时保持透明，面板准备好再从底部出现。
/// 打不开时给出重试和关闭。两种情况点空白处都能退出。
class QuickAssistStartup extends ConsumerWidget {
  const QuickAssistStartup({super.key, required this.retry});

  /// 为空表示还在加载。
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final close = ref.read(assistHostProvider).close;
    final retry = this.retry;
    if (retry == null) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: close,
        child: const SizedBox.expand(),
      );
    }
    return Material(
      type: MaterialType.transparency,
      child: QuickAssistSheet(
        onDismiss: close,
        header: const SizedBox(height: 12),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.strings.couldntOpenTheWorkspaceYourDataIs,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.body.copyWith(color: c.labelPrimary),
                ),
                const SizedBox(height: 10),
                AppButton(label: context.strings.reopen, onPressed: retry),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
