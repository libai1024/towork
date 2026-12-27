part of 'chat_page.dart';

extension _ChatHomeGreeting on _ChatPageState {
  Widget _emptyHome(AppColors c, bool desktop) {
    final copy = context.strings;
    final name = ref
        .watch(userProfileProvider)
        .displayName(copy.defaultNickname);
    final greeting = copy.hiWhatsOnYourListToday(name);
    if (!desktop) {
      final winter = PlushEdgeScope.referenceHomeOf(context);
      return Column(
        children: [
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const WorkMark(size: 28),
                    const SizedBox(height: 12),
                    Text(
                      greeting,
                      key: const ValueKey('home-greeting'),
                      textAlign: TextAlign.center,
                      style: AppTextStyles.display.copyWith(
                        color: c.labelPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            // Give the outside fibers a gutter of their own. The greeting's
            // expanded paint bounds would otherwise crop the entire top edge.
            padding: winter
                ? const EdgeInsets.fromLTRB(18, 24, 18, 14)
                : const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: _composer(true),
          ),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        children: [
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(28, 16, 28, 32),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 768),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const WorkMark(size: 32),
                      const SizedBox(height: 12),
                      Text(
                        greeting,
                        key: const ValueKey('home-greeting'),
                        textAlign: TextAlign.center,
                        style: AppTextStyles.display.copyWith(
                          color: c.labelPrimary,
                        ),
                      ),
                      const SizedBox(height: 24),
                      _composer(false),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }
}
