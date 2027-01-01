/// Parsing of the JSON event arrays tinyasr returns from session push/finish
/// and tinyasr_file_next. Kept separate so it is unit-testable.
library;

import 'dart:convert';

/// One recognized word.
class TinyAsrWord {
  const TinyAsrWord({
    required this.text,
    required this.start,
    required this.end,
    this.join = false,
  });

  final String text;
  final double start;
  final double end;

  /// True when this word joins the previous one without a space (Chinese,
  /// Japanese, and tinypar's "\n" markers).
  final bool join;

  factory TinyAsrWord.fromJson(Map<String, dynamic> json) => TinyAsrWord(
        text: json['text'] as String,
        start: (json['start'] as num).toDouble(),
        end: (json['end'] as num).toDouble(),
        join: json['join'] == true,
      );

  @override
  bool operator ==(Object other) =>
      other is TinyAsrWord &&
      other.text == text &&
      other.start == start &&
      other.end == end &&
      other.join == join;

  @override
  int get hashCode => Object.hash(text, start, end, join);
}

/// Base class for the events tinyasr emits.
sealed class TinyAsrEvent {
  const TinyAsrEvent();
}

/// Final words; append them to the transcript.
final class CommitEvent extends TinyAsrEvent {
  const CommitEvent(this.words);
  final List<TinyAsrWord> words;
}

/// Not-final words; replace the previous partial with these.
final class PartialEvent extends TinyAsrEvent {
  const PartialEvent({required this.open, required this.tail});
  final List<TinyAsrWord> open;
  final List<TinyAsrWord> tail;
}

/// Replace everything with these words (at finish, when tinypar is set).
final class ReplaceEvent extends TinyAsrEvent {
  const ReplaceEvent(this.words);
  final List<TinyAsrWord> words;
}

/// End-of-turn head fired at a pause. p > 0.5: the sentence ended.
final class EndOfTurnEvent extends TinyAsrEvent {
  const EndOfTurnEvent({required this.at, required this.p});
  final double at;
  final double p;
}

/// Parses a JSON array returned by push/finish/next. Unknown events are skipped
/// (forward compatibility); a malformed payload throws [FormatException].
List<TinyAsrEvent> parseEvents(String? json) {
  if (json == null || json.isEmpty) return const [];
  final decoded = jsonDecode(json);
  if (decoded is! List) {
    throw const FormatException('tinyasr: expected a JSON array of events');
  }
  List<TinyAsrWord> words(Object? raw) => [
        for (final w in (raw as List? ?? const []))
          TinyAsrWord.fromJson(w as Map<String, dynamic>),
      ];
  final events = <TinyAsrEvent>[];
  for (final item in decoded) {
    if (item is! Map<String, dynamic>) continue;
    switch (item['type']) {
      case 'commit':
        events.add(CommitEvent(words(item['words'])));
      case 'partial':
        events.add(PartialEvent(open: words(item['open']), tail: words(item['tail'])));
      case 'replace':
        events.add(ReplaceEvent(words(item['words'])));
      case 'eou':
        events.add(EndOfTurnEvent(
          at: (item['at'] as num).toDouble(),
          p: (item['p'] as num).toDouble(),
        ));
      default:
        continue; // unknown event: ignore
    }
  }
  return events;
}

/// Parses the JSON array of plain words tinyasr_file_next returns (it is a bare
/// word list, not an event envelope).
List<TinyAsrWord> parseFileWords(String? json) {
  if (json == null || json.isEmpty) return const [];
  final decoded = jsonDecode(json);
  if (decoded is! List) {
    throw const FormatException('tinyasr: expected a JSON array of words');
  }
  return [
    for (final w in decoded) TinyAsrWord.fromJson(w as Map<String, dynamic>),
  ];
}

/// Renders words to text: spaces between words, except join=true words.
String renderWords(Iterable<TinyAsrWord> words) {
  final buffer = StringBuffer();
  for (final word in words) {
    if (buffer.isNotEmpty && !word.join) buffer.write(' ');
    buffer.write(word.text);
  }
  return buffer.toString();
}
