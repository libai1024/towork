import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/workspace_state.dart';
import '../../../theme/app_colors.dart';
import '../chat_message_layout.dart';
import 'chat_auto_scroll.dart';

/// A matched message is the scroll origin. The two lazy slivers grow away
/// from it, so jumping to an old message doesn't measure the intervening rows.
class ChatHistoryViewport extends ConsumerStatefulWidget {
  const ChatHistoryViewport({
    super.key,
    required this.sessionId,
    required this.controller,
    required this.latestUserId,
    required this.padding,
    required this.rows,
    required this.itemBuilder,
  });

  final String sessionId;
  final ScrollController controller;
  final String? latestUserId;
  final EdgeInsets padding;
  final List<ChatMessageRowLayout> rows;
  final IndexedWidgetBuilder itemBuilder;

  @override
  ConsumerState<ChatHistoryViewport> createState() =>
      _ChatHistoryViewportState();
}

class _ChatHistoryViewportState extends ConsumerState<ChatHistoryViewport> {
  ChatLocation? _origin;
  bool _highlight = false;

  @override
  Widget build(BuildContext context) {
    final location = ref.watch(chatLocationProvider);
    if (location != null &&
        location.sessionId == widget.sessionId &&
        !identical(location, _origin)) {
      _origin = location;
      _highlight = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(ref.read(chatLocationProvider), location)) {
          ref.read(chatLocationProvider.notifier).state = null;
        }
      });
    }
    final indices = {
      for (final (i, row) in widget.rows.indexed) row.message.id: i,
    };
    final origin = _origin;
    final at = indices[origin?.messageId];
    int? indexFor(Key key) =>
        key is ValueKey<String> ? indices[key.value] : null;
    Widget item(BuildContext context, int i) {
      final row = widget.itemBuilder(context, i);
      final key = ValueKey(widget.rows[i].message.id);
      if (i != at || MediaQuery.disableAnimationsOf(context)) {
        return KeyedSubtree(key: key, child: row);
      }
      return TweenAnimationBuilder<Color?>(
        key: key,
        tween: ColorTween(
          begin: _highlight
              ? AppColors.of(context).accentSoft
              : Colors.transparent,
          end: Colors.transparent,
        ),
        duration: const Duration(milliseconds: 1900),
        curve: Curves.easeIn,
        onEnd: () {
          if (identical(_origin, origin)) _highlight = false;
        },
        builder: (_, color, child) => DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(16),
          ),
          child: child,
        ),
        child: row,
      );
    }

    const listKey = ValueKey('chat-message-list');
    const center = ValueKey('chat-matched-rows');
    final padding = widget.padding;
    return ChatAutoScroll(
      key: ObjectKey(origin),
      bottomInset: padding.bottom,
      controller: widget.controller,
      sessionId: widget.sessionId,
      latestUserId: widget.latestUserId,
      initiallyFollow: at == null,
      child: at == null
          ? ListView.builder(
              key: listKey,
              controller: widget.controller,
              padding: padding,
              itemCount: widget.rows.length,
              findChildIndexCallback: indexFor,
              itemBuilder: item,
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final height = constraints.maxHeight;
                final anchor = height > 0
                    ? ((padding.top + 12) / height).clamp(0.0, .5)
                    : 0.0;
                return CustomScrollView(
                  key: listKey,
                  controller: widget.controller,
                  center: center,
                  anchor: anchor,
                  semanticChildCount: widget.rows.length,
                  slivers: [
                    if (at > 0)
                      SliverPadding(
                        padding: padding.copyWith(bottom: 0),
                        sliver: SliverList(
                          delegate: SliverChildBuilderDelegate(
                            (context, i) => item(context, at - 1 - i),
                            childCount: at,
                            semanticIndexCallback: (_, i) => at - 1 - i,
                            findChildIndexCallback: (key) {
                              final i = indexFor(key);
                              return i == null || i >= at ? null : at - 1 - i;
                            },
                          ),
                        ),
                      ),
                    SliverPadding(
                      key: center,
                      padding: padding.copyWith(top: 0),
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, i) => item(context, i + at),
                          childCount: widget.rows.length - at,
                          semanticIndexOffset: at,
                          findChildIndexCallback: (key) {
                            final i = indexFor(key);
                            return i == null || i < at ? null : i - at;
                          },
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
    );
  }
}
