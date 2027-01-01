import '../../../domain/models/memory.dart';

/// Immutable list projection keeps filtering, grouping, and pending-inbox
/// separation independent of rendering.
class MemoryLibrary {
  MemoryLibrary({
    required List<MemoryEntry> entries,
    required this.kinds,
    required this.now,
    String selectedId = 'all',
    String query = '',
    MemorySource? source,
    MemoryExpiryFilter expiry = MemoryExpiryFilter.all,
  }) {
    final keyword = query.trim().toLowerCase();
    bool matchesKeyword(MemoryEntry entry) =>
        keyword.isEmpty ||
        entry.content.toLowerCase().contains(keyword) ||
        (entry.topicKey?.toLowerCase().contains(keyword) ?? false) ||
        entry.aliases.any((a) => a.toLowerCase().contains(keyword)) ||
        entry.entities.any((e) => e.label.toLowerCase().contains(keyword));

    final pendingAll =
        entries
            .where((entry) => entry.reviewStatus == MemoryReviewStatus.pending)
            .toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    totalPendingCount = pendingAll.length;
    inboxEntries = List.unmodifiable(
      pendingAll.where((entry) {
        if (expiry == MemoryExpiryFilter.valid && entry.isExpired(now)) {
          return false;
        }
        if (expiry == MemoryExpiryFilter.expired && !entry.isExpired(now)) {
          return false;
        }
        return matchesKeyword(entry);
      }),
    );

    final confirmed = entries.where(
      (entry) => entry.reviewStatus == MemoryReviewStatus.confirmed,
    );
    scoped = List.unmodifiable(
      confirmed.where((entry) {
        if (source != null && entry.source != source) return false;
        if (expiry == MemoryExpiryFilter.valid && entry.isExpired(now)) {
          return false;
        }
        if (expiry == MemoryExpiryFilter.expired && !entry.isExpired(now)) {
          return false;
        }
        return matchesKeyword(entry);
      }),
    );
    counts = Map.unmodifiable({
      'inbox': inboxEntries.length,
      'all': scoped.length,
      for (final kind in kinds)
        kind.id: scoped.where((entry) => kindId(entry) == kind.id).length,
    });
    visible = selectedId == 'inbox'
        ? inboxEntries
        : List.unmodifiable(
            scoped.where(
              (entry) => selectedId == 'all' || kindId(entry) == selectedId,
            ),
          );
    groups = selectedId == 'inbox'
        ? const []
        : List.unmodifiable([
            for (final kind in kinds)
              if (visible.any((entry) => kindId(entry) == kind.id))
                MemoryGroup(
                  kind,
                  visible.where((entry) => kindId(entry) == kind.id).toList()
                    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)),
                ),
          ]);
  }

  final DateTime now;
  final List<MemoryKind> kinds;
  late final int totalPendingCount;
  late final List<MemoryEntry> inboxEntries;
  late final List<MemoryEntry> scoped;
  late final List<MemoryEntry> visible;
  late final Map<String, int> counts;
  late final List<MemoryGroup> groups;

  /// Imported entries whose custom directory is absent remain visible.
  String kindId(MemoryEntry entry) =>
      kinds.any((kind) => kind.id == entry.typeScopeId)
      ? entry.typeScopeId
      : entry.type.name;
}

class MemoryGroup {
  MemoryGroup(this.kind, List<MemoryEntry> entries)
    : entries = List.unmodifiable(entries);
  final MemoryKind kind;
  final List<MemoryEntry> entries;
}
