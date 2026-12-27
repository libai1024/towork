import '../../../domain/models/memory.dart';
import '../../../l10n/strings.dart';

extension MemoryKindLabel on MemoryKind {
  String get displayLabel => isBuiltIn ? localizedBuiltin(label) : label;
}

/// Retain an imported ID when its directory is unavailable. Editing the text
/// alone must not recategorize an entry.
MemoryKind memoryEditorKind(
  List<MemoryKind> kinds, {
  MemoryEntry? existing,
  String? initialKindId,
}) {
  final id = existing?.typeScopeId ?? initialKindId;
  final selected = kinds.where((kind) => kind.id == id).firstOrNull;
  if (selected != null) return selected;
  if (existing?.customTypeId != null) {
    return MemoryKind(
      id: existing!.typeScopeId,
      label: localizedBuiltin(existing.typeLabel),
    );
  }
  return MemoryKind.builtIn.firstWhere(
    (kind) => kind.semanticType == (existing?.type ?? MemoryType.fact),
  );
}
