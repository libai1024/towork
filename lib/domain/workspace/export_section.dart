/// Optional private content is excluded unless explicitly selected.
enum ExportSection {
  tasks,
  tables,
  reports,
  chatTitles,
  memories;

  static const defaults = {tasks, tables, reports};
}
