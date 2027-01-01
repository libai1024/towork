import 'dart:ui' show Color;

import '../domain/models/category.dart';
import '../domain/models/report.dart';
import '../domain/repositories/category_store.dart';

/// Presentation-layer ARGB -> [Color] mapping for pure-Dart domain entities.
extension CategoryColorPresentation on Category {
  Color get color => Color(colorValue);
}

extension ReportCategoryColorPresentation on ReportCategoryRef {
  Color get color => Color(colorValue);
}

extension CategoryStoreColorCommands on CategoryStore {
  Category createWithColor({
    required String name,
    required Color color,
    String iconKey = 'folder',
    String? parentId,
  }) => createCategory(
    name: name,
    colorValue: color.toARGB32(),
    iconKey: iconKey,
    parentId: parentId,
  );

  void updateWithColor(
    String id, {
    String? name,
    Color? color,
    String? iconKey,
  }) => updateCategory(
    id,
    name: name,
    colorValue: color?.toARGB32(),
    iconKey: iconKey,
  );
}
