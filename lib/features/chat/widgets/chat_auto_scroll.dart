import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/widgets/glass_surface.dart';

/// Follows rendered content, including streaming text and async layout changes.
/// A user's scroll pauses following until they return or explicitly request it.
class ChatAutoScroll extends StatefulWidget {
  const ChatAutoScroll({
    super.key,
    required this.controller,
    required this.sessionId,
    required this.latestUserId,
    required this.child,
    this.bottomInset = 8,
    this.initiallyFollow = true,
    this.onFollowingChanged,
    this.onJumpToLatest,
  });
  final ScrollController controller;
  final String sessionId;
  final String? latestUserId;
  final Widget child;
  final double bottomInset;
  final bool initiallyFollow;
  final ValueChanged<bool>? onFollowingChanged;
  final VoidCallback? onJumpToLatest;

  @override
  State<ChatAutoScroll> createState() => _ChatAutoScrollState();
}

class _ChatAutoScrollState extends State<ChatAutoScroll> {
  static const _atEnd = 1.0;
  bool _following = true, _scheduled = false, _applying = false;

  @override
  void initState() {
    super.initState();
    _following = widget.initiallyFollow;
    if (!_following) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !widget.controller.hasClients) return;
        final position = widget.controller.position;
        if (position.hasContentDimensions && position.extentAfter < _atEnd) {
          _setFollowing(true);
        }
      });
    }
    _schedule();
  }

  @override
  void didUpdateWidget(ChatAutoScroll oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sessionId != widget.sessionId ||
        oldWidget.latestUserId != widget.latestUserId) {
      _following = true;
    }
    _schedule();
  }

  void _setFollowing(bool value) {
    if (_following == value) return;
    setState(() => _following = value);
    widget.onFollowingChanged?.call(value);
  }

  void _schedule() {
    if (!_following || _scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted || !_following || !widget.controller.hasClients) return;
      final position = widget.controller.position;
      if (!position.hasContentDimensions || position.extentAfter < .5) return;
      _applying = true;
      widget.controller.jumpTo(position.maxScrollExtent);
      _applying = false;
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0 || _applying) return false;
    // A small deliberate scroll still means "let me read". Keyboard and
    // scrollbar movement can emit updates without a user direction event.
    final idle =
        notification is ScrollEndNotification ||
        (notification is UserScrollNotification &&
            notification.direction == ScrollDirection.idle);
    if (!idle &&
        notification is! UserScrollNotification &&
        notification is! ScrollUpdateNotification &&
        !(notification is ScrollStartNotification &&
            notification.dragDetails != null)) {
      return false;
    }
    // Extent after is zero throughout a bottom overscroll. Reattach as soon
    // as the finger reaches the end, before a stream can advance it again.
    _setFollowing(notification.metrics.extentAfter < _atEnd);
    _schedule();
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (notification) {
            if (notification.depth == 0) _schedule();
            return false;
          },
          child: NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: widget.child,
          ),
        ),
        if (!_following)
          Positioned(
            left: 0,
            right: 0,
            bottom: widget.bottomInset,
            child: Center(
              child: GlassIconButton(
                key: const ValueKey('chat-jump-latest'),
                icon: LucideIcons.arrowDown,
                iconSize: 18,
                label: context.strings.scrollToLatest,
                onTap:
                    widget.onJumpToLatest ??
                    () {
                      _setFollowing(true);
                      _schedule();
                    },
              ),
            ),
          ),
      ],
    );
  }
}
