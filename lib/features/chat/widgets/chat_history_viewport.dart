import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart' show sessionListProvider;
import '../../../app/workspace_state.dart';
import '../../../theme/app_colors.dart';
import '../chat_message_layout.dart';
import 'chat_auto_scroll.dart';

// Keep only scroll coordinates and stable IDs, scoped to this workspace window.
// Each position has its own bucket so switching routes cannot mix conversations.
final _readingPositions = Provider((ref) {
  ref.watch(sessionListProvider.notifier);
  return <String, _ReadingPosition>{};
});

class _ReadingPosition {
  _ReadingPosition(this.latestUserId, this.split, [this.origin]);
  final String? latestUserId;
  final int? split;
  final ChatLocation? origin;
  final bucket = PageStorageBucket();
}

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
  late _ReadingPosition _position;
  bool _highlight = false;
  bool _paused = false;

  // A short conversation starts under the header. Long histories are built
  // from the end on their first frame, then grow forward during streaming.
  _ReadingPosition _latest() => _ReadingPosition(
    widget.latestUserId,
    widget.rows.length < 12 ? null : widget.rows.length,
  );

  @override
  void initState() {
    super.initState();
    final stored = ref.read(_readingPositions)[widget.sessionId];
    _paused = stored != null && stored.latestUserId == widget.latestUserId;
    _position = _paused ? stored! : _latest();
  }

  void _remember(bool following) {
    _paused = !following;
    final cache = ref.read(_readingPositions)..remove(widget.sessionId);
    if (following) return;
    cache[widget.sessionId] = _position;
    if (cache.length > 32) cache.remove(cache.keys.first);
  }

  void _goToLatest() {
    _position = _latest();
    _remember(true);
    _highlight = false;
  }

  @override
  void didUpdateWidget(ChatHistoryViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sessionId != widget.sessionId ||
        oldWidget.latestUserId != widget.latestUserId) {
      _goToLatest();
    }
  }

  @override
  Widget build(BuildContext context) {
    final location = ref.watch(chatLocationProvider);
    if (location != null &&
        location.sessionId == widget.sessionId &&
        !identical(location, _position.origin)) {
      _position = location.messageId == null
          ? _latest()
          : _ReadingPosition(widget.latestUserId, null, location);
      _remember(location.messageId == null);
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
    final origin = _position.origin;
    final match = indices[origin?.messageId];
    final split = _position.split;
    final at = match ?? split?.clamp(0, widget.rows.length);
    final tail = at != null && at == widget.rows.length;
    int? indexFor(Key key) =>
        key is ValueKey<String> ? indices[key.value] : null;
    Widget item(BuildContext context, int i) {
      final row = widget.itemBuilder(context, i);
      final key = ValueKey(widget.rows[i].message.id);
      if (i != match || MediaQuery.disableAnimationsOf(context)) {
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
          if (identical(_position.origin, origin)) _highlight = false;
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
    return SelectionArea(
      key: ObjectKey(_position),
      child: PageStorage(
        bucket: _position.bucket,
        child: KeyedSubtree(
          key: const PageStorageKey('chat-scroll-position'),
          child: ChatAutoScroll(
            bottomInset: padding.bottom,
            controller: widget.controller,
            sessionId: widget.sessionId,
            latestUserId: widget.latestUserId,
            initiallyFollow:
                !_paused || (match == null && _position.origin != null),
            onFollowingChanged: _remember,
            onJumpToLatest: at == null ? null : () => setState(_goToLatest),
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
                      final anchor = match == null
                          ? 1.0
                          : height > 0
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
                              padding: tail
                                  ? padding
                                  : padding.copyWith(bottom: 0),
                              sliver: SliverList(
                                delegate: SliverChildBuilderDelegate(
                                  (context, i) => item(context, at - 1 - i),
                                  childCount: at,
                                  semanticIndexCallback: (_, i) => at - 1 - i,
                                  findChildIndexCallback: (key) {
                                    final i = indexFor(key);
                                    return i == null || i >= at
                                        ? null
                                        : at - 1 - i;
                                  },
                                ),
                              ),
                            ),
                          SliverPadding(
                            key: center,
                            padding: tail
                                ? EdgeInsets.zero
                                : padding.copyWith(top: 0),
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
          ),
        ),
      ),
    );
  }
}
