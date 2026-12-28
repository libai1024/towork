part of 'chat_page.dart';

extension _ChatHomeGreeting on _ChatPageState {
  Widget _emptyHome(bool desktop) {
    if (!desktop) {
      final winter = PlushEdgeScope.referenceHomeOf(context);
      return ChatComposerColumn(
        content: const Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 32),
            child: ChatHomeWelcome(),
          ),
        ),
        composer: Padding(
          // Give the outside fibers a gutter of their own. The greeting's
          // expanded paint bounds would otherwise crop the entire top edge.
          padding: winter
              ? const EdgeInsets.fromLTRB(18, 24, 18, 14)
              : const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: _composer(true),
        ),
      );
    }
    return Column(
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
                    const ChatHomeWelcome(desktop: true),
                    const SizedBox(height: 32),
                    _composer(false),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
      ],
    );
  }
}
