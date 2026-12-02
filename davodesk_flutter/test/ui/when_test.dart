import 'package:davodesk_flutter/davodesk_flutter.dart';
import 'package:davodesk_flutter/src/ui/when.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A message from [who] at [at], the phone's time, or with no time.
ChatMessage said(
  String id,
  DateTime? at, {
  SenderType who = SenderType.staff,
  String? name = 'Mara',
}) => ChatMessage(
  id: id,
  senderType: who,
  senderDisplayName: name,
  content: 'Hello',
  sentAt: at,
);

/// What [read] gives inside the SDK's localizations, 24-hour or not.
Future<String> inPhone(
  WidgetTester tester,
  String Function(BuildContext context) read, {
  bool use24Hours = false,
}) async {
  late String said;
  await tester.pumpWidget(
    Localizations(
      locale: const Locale('en', 'US'),
      delegates: const [
        DefaultMaterialLocalizations.delegate,
        DefaultWidgetsLocalizations.delegate,
      ],
      child: MediaQuery(
        data: MediaQueryData(alwaysUse24HourFormat: use24Hours),
        child: Builder(
          builder: (context) {
            said = read(context);
            return const SizedBox();
          },
        ),
      ),
    ),
  );
  return said;
}

void main() {
  // App feedback, third round (spec §2).
  test('names the day: Today, Yesterday, a weekday date, and the year when it differs', () {
    final now = DateTime(2026, 12, 1, 9, 30);
    expect(dayLabel(DateTime(2026, 12, 1, 0, 5), now), 'Today');
    expect(dayLabel(DateTime(2026, 11, 30, 23, 55), now), 'Yesterday');
    expect(dayLabel(DateTime(2026, 11, 17, 12), now), 'Tue 17 Nov');
    expect(dayLabel(DateTime(2025, 11, 17, 12), now), 'Mon 17 Nov 2025');
    expect(
      dayLabel(DateTime(2026, 12, 31, 23), DateTime(2027, 1, 1, 8)),
      'Yesterday',
    );
  });

  test('a run ends on a new speaker, a pause over 5 minutes, or a new day', () {
    final messages = [
      // Five minutes is not more than five: one run.
      said('m1', DateTime(2026, 12, 1, 10, 0)),
      said('m2', DateTime(2026, 12, 1, 10, 5)),
      said('m3', DateTime(2026, 12, 1, 10, 10, 1)),
      // Another person on the team is another speaker.
      said('m4', DateTime(2026, 12, 1, 10, 11), name: 'Ade'),
      said('m5', DateTime(2026, 12, 1, 10, 12), who: .endUser, name: null),
      // 23:58 and 00:03 are five minutes apart, on two days.
      said('m6', DateTime(2026, 12, 1, 23, 58), name: 'Ade'),
      said('m7', DateTime(2026, 12, 2, 0, 3), name: 'Ade'),
    ];
    expect(runEnds(messages), [false, true, true, true, true, true, true]);
    expect(dayStarts(messages), [
      true,
      false,
      false,
      false,
      false,
      false,
      true,
    ]);

    // A message with no time neither starts a day nor ends a run by time.
    final untimed = [
      said('a', DateTime(2026, 12, 1, 10, 0)),
      said('b', null),
      said('c', DateTime(2026, 12, 1, 10, 30)),
    ];
    expect(dayStarts(untimed), [true, false, false]);
    expect(runEnds(untimed), [false, false, true]);
  });

  // The chat's lines are keyed by their day: one day, one line.
  test('a day opens once, though the times go back', () {
    expect(
      dayStarts([
        said('m1', DateTime(2026, 12, 1, 10, 0)),
        said('m2', DateTime(2026, 12, 2, 9, 0)),
        said('m3', DateTime(2026, 12, 1, 11, 0)),
        said('m4', DateTime(2026, 12, 2, 12, 0)),
      ]),
      [true, true, false, false],
    );
  });

  testWidgets("the time follows the phone's 24-hour setting", (tester) async {
    final at = DateTime(2026, 12, 1, 14, 5);
    expect(
      await inPhone(
        tester,
        (context) => timeLabel(context, at),
        use24Hours: true,
      ),
      '14:05',
    );
    expect(
      await inPhone(tester, (context) => timeLabel(context, at)),
      '2:05 PM',
    );
  });

  testWidgets(
    'a row says its time today, Yesterday, a date, and the year when it differs',
    (tester) async {
      final now = DateTime(2026, 12, 1, 16, 0);
      Future<String> row(DateTime at) =>
          inPhone(tester, (context) => rowWhen(context, at, now));
      expect(await row(DateTime(2026, 12, 1, 14, 5)), '2:05 PM');
      expect(await row(DateTime(2026, 11, 30, 23, 55)), 'Yesterday');
      expect(await row(DateTime(2026, 11, 17, 12)), '17 Nov');
      expect(await row(DateTime(2025, 11, 17, 12)), '17 Nov 2025');
    },
  );
}
