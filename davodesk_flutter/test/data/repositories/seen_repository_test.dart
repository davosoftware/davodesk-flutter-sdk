import 'dart:convert';

import 'package:davodesk_flutter/davodesk_flutter.dart';
import 'package:davodesk_flutter/src/data/repositories/seen_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// A request the API counts as [unread], last changed at [updated]; the team's last reply
/// came at [sent], and a rating was asked at [asked].
TicketSummary ticket({
  bool unread = true,
  String updated = '2026-11-05T10:00:00.040Z',
  String? sent = '2026-11-05T10:00:00.000Z',
  String? asked,
}) => TicketSummary(
  id: 't1',
  subject: 'Card declined',
  status: 'pending',
  updatedAt: DateTime.parse(updated),
  unread: unread,
  lastMessage: sent == null
      ? null
      : LastMessage(
          senderType: .staff,
          preview: 'On it.',
          sentAt: DateTime.parse(sent),
        ),
  satisfaction: asked == null
      ? null
      : Satisfaction(requestedAt: DateTime.parse(asked)),
);

const id1 = '6a0000000000000000000001';
const id2 = '6a0000000000000000000002';

void main() {
  setUp(
    () => SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty(),
  );

  // App feedback, third round (spec §4): unread is kept on the server. The rule the SDK
  // computed before moved to the API's customer-unread.spec.ts.
  group('shownUnread', () {
    final mark = DateTime.parse('2026-11-05T10:00:00.000Z');

    test('shows what the API says while nothing was marked', () {
      expect(shownUnread(ticket(), const <String, DateTime>{}), isTrue);
      expect(
        shownUnread(ticket(unread: false), const <String, DateTime>{}),
        isFalse,
      );
    });

    test('a request seen as far as its news counts read, though updated_at is a moment later', () {
      expect(shownUnread(ticket(), {'t1': mark}), isFalse);
    });

    test('news after the mark shows the API again', () {
      expect(
        shownUnread(ticket(sent: '2026-11-05T10:05:00.000Z'), {'t1': mark}),
        isTrue,
      );
      expect(
        shownUnread(ticket(asked: '2026-11-05T10:05:00.000Z'), {'t1': mark}),
        isTrue,
      );
    });

    test('with no news to compare, updated_at stands in', () {
      expect(
        shownUnread(ticket(sent: null, updated: '2026-11-05T09:00:00.000Z'), {
          't1': mark,
        }),
        isFalse,
      );
      expect(
        shownUnread(ticket(sent: null, updated: '2026-11-05T11:00:00.000Z'), {
          't1': mark,
        }),
        isTrue,
      );
    });
  });

  group('LegacyMarkers', () {
    test(
      "reads a customer's markers, ticket ids only, or those under unknown",
      () async {
        final store = SharedPreferencesAsync();
        await store.setString(
          'davodesk.seen.ch_1.ada',
          jsonEncode({
            id1: '2026-11-05T10:00:00.000Z',
            'not-a-ticket': '2026-11-05T10:00:00.000Z',
            id2: 'not a time',
          }),
        );
        await store.setString(
          'davodesk.seen.ch_1.unknown',
          jsonEncode({id2: '2026-11-04T10:00:00.000Z'}),
        );

        expect(await LegacyMarkers().read('ch_1', 'ada'), {
          id1: DateTime.utc(2026, 11, 5, 10),
        });
        expect(await LegacyMarkers().read('ch_1', null), {
          id2: DateTime.utc(2026, 11, 4, 10),
        });
        expect(await LegacyMarkers().read('ch_1', 'nobody'), isEmpty);
      },
    );

    // A phone can be shared: another customer's markers wait for that customer.
    test("forget removes one customer's markers and nothing else", () async {
      final store = SharedPreferencesAsync();
      await store.setString('davodesk.seen.ch_1.ada', '{}');
      await store.setString('davodesk.seen.ch_1.unknown', '{}');
      await store.setString('davodesk.seen.ch_2.ada', '{}');
      await store.setString('the-app.theme', 'dark');

      await LegacyMarkers().forget('ch_1', 'ada');
      await LegacyMarkers().forget('ch_1', null);

      expect(await store.getKeys(), {
        'davodesk.seen.ch_2.ada',
        'the-app.theme',
      });
    });

    test('a corrupt store reads as none', () async {
      await SharedPreferencesAsync().setString('davodesk.seen.ch_1.ada', '{');
      expect(await LegacyMarkers().read('ch_1', 'ada'), isEmpty);
    });
  });
}
