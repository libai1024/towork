/// The local attachment chooses the allowed operations for the current
/// message. Neither an image caption nor model-supplied arguments set a scope.
class ImageToolScope {
  const ImageToolScope(this.tableId);

  final String tableId;
  bool get isImport => tableId.isNotEmpty;

  static const _chat = {
    'calculate',
    'calendar_lookup',
    'show_question',
    'todo_create',
  };

  static const _rowWrites = {'data_row_create', 'data_row_update'};
  static const _table = {
    'data_table_get',
    'data_row_list',
    'data_row_get',
    ..._rowWrites,
  };

  bool allows(Object? name) => (isImport ? _table : _chat).contains(name);
  bool requiresUncertainty(Object? name) =>
      isImport && _rowWrites.contains(name);

  bool accepts(Object? name, Map<String, Object?> arguments) =>
      allows(name) &&
      (!isImport || arguments['table_id'] == tableId) &&
      (!requiresUncertainty(name) || arguments['uncertain_field_ids'] is List);
}
