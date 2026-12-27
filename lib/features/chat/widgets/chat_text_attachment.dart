part of 'chat_input_bar.dart';

/// Budget the localized file name, question and truncation notice first.
/// The preview and submission must agree as the question is being edited.
class _TextAttachment {
  _TextAttachment(this.file, this.prompt, this.copy);

  final SelectedTextFile file;
  final String prompt;
  final AppLocalizations copy;

  String _wrap(String body) => prompt.isEmpty
      ? copy.contentsOf(file.name, body)
      : copy.contentsOfSubmitwithattachment(prompt, file.name, body);

  late final _remaining = chatInputLimit - _wrap('').length;
  late final truncated =
      file.content.length > textFileContentLimit ||
      file.content.length > _remaining;
  late final _budget = (_remaining - copy.contentTruncated('').length).clamp(
    0,
    textFileContentLimit,
  );
  late final _prefix = prefixWithinCodeUnits(file.content, _budget);

  String? get warning {
    if (!truncated) return null;
    // Do not copy up to 18k code units on every keystroke for the chip.
    return _budget == 0 || file.content.characters.first.length > _budget
        ? copy.shortenQuestionForFile
        : copy.fileBeginningOnly;
  }

  String? compose() {
    if (!truncated) return _wrap(file.content);
    if (_prefix.isEmpty) return null;
    return _wrap(copy.contentTruncated(_prefix));
  }
}
