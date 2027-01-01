const Object _keep = Object();

/// 两级分类树（规范 §1.5 预设 8 色盘取色，持久化 32 位 ARGB 整数）。
class Category {
  const Category({
    required this.id,
    this.version = 0,
    required this.name,
    required this.colorValue,
    this.iconKey = 'folder',
    this.parentId,
    this.sortOrder = 0,
    this.archived = false,
  }) : assert(colorValue >= 0 && colorValue <= 0xFFFFFFFF);

  final String id;
  final int version;
  final String name;
  final int colorValue;

  /// Lucide 图标键，限客户端策展集（04-categories.md §8.1），缺省 folder。
  final String iconKey;
  final String? parentId;
  final int sortOrder;
  final bool archived;

  Category copyWith({
    String? name,
    int? colorValue,
    String? iconKey,
    Object? parentId = _keep,
    int? sortOrder,
    bool? archived,
  }) {
    return Category(
      id: id,
      version: version,
      name: name ?? this.name,
      colorValue: colorValue ?? this.colorValue,
      iconKey: iconKey ?? this.iconKey,
      parentId: identical(parentId, _keep)
          ? this.parentId
          : parentId as String?,
      sortOrder: sortOrder ?? this.sortOrder,
      archived: archived ?? this.archived,
    );
  }
}
