import 'package:characters/characters.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../app/todo/local_search.dart';
import '../../../domain/models/models.dart';

typedef SessionHit = ({ChatSession session, String? messageId, Match? excerpt});
typedef TaskHit = ({Todo todo, Match? excerpt});
typedef WorkspaceResults = ({List<SessionHit> sessions, List<TaskHit> todos});

/// Keep one result per conversation. The provider lives only while the query
/// is visible, so an IME resize or appearance change doesn't rescan history.
final workspaceSearchResultsProvider = Provider.autoDispose
    .family<WorkspaceResults, String>((ref, query) {
      final sessions = ref.watch(sessionListProvider);
      final store = ref.watch(sessionListProvider.notifier);
      final needle = query.isEmpty
          ? null
          : RegExp(RegExp.escape(query), caseSensitive: false, unicode: true);
      final chats = <SessionHit>[];
      final todos = <TaskHit>[];
      for (final session in sessions) {
        if (needle == null || needle.hasMatch(session.title)) {
          chats.add((session: session, messageId: null, excerpt: null));
          continue;
        }
        // Use only projected, visible text. Tool inputs, internal run history
        // and attachment paths do not belong in search or its preview.
        final hit = _findMessage(needle, session, store.messagesOf(session.id));
        if (hit != null) chats.add(hit);
      }
      chats.sort((a, b) => b.session.updatedAt.compareTo(a.session.updatedAt));
      if (needle != null) {
        final indexed =
            ref.watch(indexedTodosProvider(query)).asData?.value ??
            const <Todo>[];
        final rank = {
          for (var i = 0; i < indexed.length; i++) indexed[i].id: i,
        };
        for (final todo in [
          ...indexed,
          ...ref.watch(todoListProvider).where((t) => !rank.containsKey(t.id)),
        ]) {
          if (needle.hasMatch(todo.title)) {
            todos.add((todo: todo, excerpt: null));
            continue;
          }
          for (final text in _taskText(todo)) {
            final match = needle.firstMatch(text);
            if (match == null) continue;
            todos.add((todo: todo, excerpt: match));
            break;
          }
        }
        todos.sort((a, b) {
          final order = (rank[a.todo.id] ?? rank.length).compareTo(
            rank[b.todo.id] ?? rank.length,
          );
          if (order != 0) return order;
          if (a.todo.isActive != b.todo.isActive) {
            return a.todo.isActive ? -1 : 1;
          }
          final aDate = a.todo.dueAt ?? a.todo.createdAt;
          final bDate = b.todo.dueAt ?? b.todo.createdAt;
          return a.todo.isActive
              ? aDate.compareTo(bDate)
              : bDate.compareTo(aDate);
        });
      }
      return (sessions: chats, todos: todos);
    });

SessionHit? _findMessage(
  RegExp needle,
  ChatSession session,
  List<ChatMessage> messages,
) {
  for (final message in messages.reversed) {
    if (message.type != ChatMessageType.text &&
        message.type != ChatMessageType.question) {
      continue;
    }
    final match = needle.firstMatch(message.content);
    if (match != null) {
      return (session: session, messageId: message.id, excerpt: match);
    }
  }
  final preview = needle.firstMatch(session.lastMessagePreview);
  if (preview == null) return null;
  return (session: session, messageId: null, excerpt: preview);
}

Iterable<String> _taskText(Todo todo) sync* {
  if (todo.note case final note?) yield note;
  for (final step in todo.steps) {
    yield step.title;
  }
  for (final tag in todo.tags) {
    yield '#$tag';
  }
}

/// Build an excerpt only as its row enters view. Both the match and its
/// surrounding text stay on grapheme boundaries, including flags and families.
({String before, String hit, String after}) searchExcerpt(Match match) {
  final text = match.input;
  final range = CharacterRange.at(text, match.start, match.end);
  final start = range.stringBeforeLength;
  final matchedEnd = text.length - range.stringAfterLength;
  // Pasting an entire paragraph should not lay out a paragraph in every row.
  if (matchedEnd - start > 80) {
    range.collapseToStart();
    range.expandNext(80);
  }
  final end = text.length - range.stringAfterLength;
  range.expandBack(8);
  if (end == matchedEnd) range.expandNext(48);
  final left = range.stringBeforeLength;
  final right = text.length - range.stringAfterLength;
  String clean(String s) => s.replaceAll(RegExp(r'\s+'), ' ');
  return (
    before: (left > 0 ? '…' : '') + clean(text.substring(left, start)),
    hit: clean(text.substring(start, end)),
    after: clean(text.substring(end, right)) + (right < text.length ? '…' : ''),
  );
}
