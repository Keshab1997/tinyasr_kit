import 'package:flutter_test/flutter_test.dart';
import 'package:tinyasr_kit/tinyasr_kit.dart';

void main() {
  group('parseEvents', () {
    test('empty input yields no events', () {
      expect(parseEvents(null), isEmpty);
      expect(parseEvents(''), isEmpty);
      expect(parseEvents('[]'), isEmpty);
    });

    test('commit event with words', () {
      final events = parseEvents(
        '[{"type":"commit","words":[{"text":"Hello,","start":0.5,"end":0.9},'
        '{"text":"world","start":0.95,"end":1.4,"join":true}]}]',
      );
      expect(events, hasLength(1));
      final commit = events.single as CommitEvent;
      expect(commit.words, hasLength(2));
      expect(commit.words[0].text, 'Hello,');
      expect(commit.words[1].join, isTrue);
    });

    test('partial event keeps open and tail separate', () {
      final events = parseEvents(
        '[{"type":"partial","open":[{"text":"I am","start":0,"end":0.4}],'
        '"tail":[{"text":"speaking","start":0.5,"end":1.0}]}]',
      );
      final partial = events.single as PartialEvent;
      expect(partial.open.single.text, 'I am');
      expect(partial.tail.single.text, 'speaking');
    });

    test('replace and eou events', () {
      final events = parseEvents(
        '[{"type":"replace","words":[{"text":"Full text.","start":0,"end":1}]},'
        '{"type":"eou","at":3.1,"p":0.93}]',
      );
      expect(events[0], isA<ReplaceEvent>());
      expect(events[1], isA<EndOfTurnEvent>());
      expect((events[1] as EndOfTurnEvent).p, closeTo(0.93, 1e-6));
    });

    test('unknown event types are skipped', () {
      final events = parseEvents('[{"type":"mystery","foo":1}]');
      expect(events, isEmpty);
    });

    test('malformed input throws FormatException', () {
      expect(() => parseEvents('{"type":"commit"}'), throwsFormatException);
    });
  });

  group('parseFileWords', () {
    test('parses a bare word array', () {
      final words = parseFileWords('[{"text":"a","start":0,"end":0.1}]');
      expect(words.single.text, 'a');
    });

    test('null yields empty', () {
      expect(parseFileWords(null), isEmpty);
    });
  });

  group('renderWords', () {
    test('spaces between words, join words attach', () {
      final rendered = renderWords([
        const TinyAsrWord(text: 'Hello', start: 0, end: 1),
        const TinyAsrWord(text: ',', start: 1, end: 1.1, join: true),
        const TinyAsrWord(text: 'world', start: 1.2, end: 2),
      ]);
      expect(rendered, 'Hello, world');
    });
  });
}
