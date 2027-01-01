part of 'chat_drawer.dart';

// Compare calendar dates rather than two local midnights, which can be
// separated by 23 or 25 hours around a daylight saving transition.
DateTime _calendarDay(DateTime date) {
  final local = date.toLocal();
  return DateTime(local.year, local.month, local.day);
}

extension _ChatDrawerHistory on _ChatDrawerState {
  Widget _sidebarList(
    AppColors c,
    List<ChatSession> sessions,
    Uri route, {
    required EdgeInsets padding,
    required List<Widget> leading,
  }) {
    final drafts = ref.watch(chatDraftsProvider);
    final today = ref.watch(
      workspaceClockProvider.select((time) => _calendarDay(time.now)),
    );
    final copy = context.strings;
    bool visible(String? id) =>
        route.path == '/' && widget.currentSessionId == id;
    final home = drafts.existing(null);
    if (!visible(null) && home != null && home.text.isNotEmpty) {
      leading.add(_draftRow(c, home, label: copy.newChat));
    } else if (sessions.isEmpty) {
      leading.add(
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            copy.noChatsYet,
            style: AppTextStyles.footnote.copyWith(color: c.labelTertiary),
          ),
        ),
      );
    }
    final slivers = <Widget>[SliverList.list(children: leading)];
    final text = AppTextStyles.body;
    final rowHeight = math.max(
      widget.desktop ? 44.0 : 48.0,
      (MediaQuery.textScalerOf(context).scale(text.fontSize!) * text.height! +
              14)
          .ceilToDouble(),
    );
    // The session projection is newest first. A fixed extent for one-line
    // titles lets a scrollbar jump skip all intervening row builds.
    var next = 0;
    void section(String label, DateTime? since) {
      final start = next;
      while (next < sessions.length &&
          (since == null || !sessions[next].updatedAt.isBefore(since))) {
        next++;
      }
      if (start == next) return;
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            key: ValueKey('sidebar-group-${sessions[start].id}'),
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
            child: Text(
              label,
              style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
            ),
          ),
        ),
      );
      slivers.add(
        SliverFixedExtentList.builder(
          itemCount: next - start,
          itemExtent: rowHeight,
          itemBuilder: (context, index) {
            final session = sessions[start + index];
            final selected = visible(session.id);
            return KeyedSubtree(
              key: ValueKey('sidebar-session-${session.id}'),
              child: _draftRow(
                c,
                selected ? null : drafts.existing(session.id),
                id: session.id,
                label: session.title,
                selected: selected,
              ),
            );
          },
        ),
      );
    }

    DateTime daysAgo(int days) =>
        DateTime(today.year, today.month, today.day - days);
    section(copy.today, today);
    section(copy.yesterdayGroup, daysAgo(1));
    section(copy.lastDays, daysAgo(6));
    section(copy.earlier, null);
    return CustomScrollView(
      key: const ValueKey('sidebar-list'),
      slivers: [
        SliverPadding(
          padding: padding,
          sliver: SliverMainAxisGroup(slivers: slivers),
        ),
      ],
    );
  }

  Widget _draftRow(
    AppColors c,
    ChatDraft? draft, {
    String? id,
    required String label,
    bool selected = false,
  }) {
    Widget row(bool hasDraft) => _row(
      c,
      label: label,
      trailing: hasDraft ? context.strings.chatDraft : null,
      selected: selected,
      onTap: () {
        _close();
        if (id == null) {
          widget.onNewSession();
        } else {
          widget.onSessionSelected(id);
        }
      },
    );
    if (draft == null) return row(false);
    // A delayed write may finish while this row is visible. No other row
    // needs to rebuild, and the sidebar never shows the user's unsent text.
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: draft,
      builder: (_, value, _) => id == null && value.text.isEmpty
          ? const SizedBox.shrink()
          : row(value.text.isNotEmpty),
    );
  }
}
