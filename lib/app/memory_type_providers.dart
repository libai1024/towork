import '../data/repositories/memory_type_repository.dart';
import '../domain/models/memory.dart';
import '../domain/repositories/memory_type_store.dart';
import 'store_providers.dart';

/// Composition root; catalogue survives navigation alongside the mock memory store.
final memoryTypesProvider = StoreProvider<MemoryTypeStore, List<MemoryKind>>(
  (ref) => MemoryTypeRepository(),
);
