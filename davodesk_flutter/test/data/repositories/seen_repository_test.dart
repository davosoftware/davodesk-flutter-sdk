import 'dart:async';

import 'package:davodesk_flutter/davodesk_flutter.dart';
import 'package:davodesk_flutter/src/data/repositories/seen_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Device storage whose reads wait for [gate].
final class GatedPreferences extends InMemorySharedPreferencesAsync {
  GatedPreferences(super.data) : super.withData();

  final gate = Completer<void>();

  @override
  Future<String?> getString(
    String key,
    SharedPreferencesOptions options,
  ) async {
    await gate.future;
    return super.getString(key, options);
  }
}

/// A ticket raised at [created] that the team last replied to at [updated]; [from] and
/// [sent] say who wrote last and when, when it was otherwise.
TicketSummary ticket(
  String id,
  String created,
  String updated, {
  SenderType from = .staff,
  String? sent,
  Satisfaction? satisfaction,
}) => TicketSummary(
  id: id,
  subject: id,
  status: 'pending',
  createdAt: DateTime.parse(created),
  updatedAt: DateTime.parse(updated),
  lastMessage: LastMessage(
    senderType: from,
    preview: 'Hello',
    sentAt: DateTime.parse(sent ?? updated),
  ),
  satisfaction: satisfaction,
);

void main() {
  setUp(
    () => SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty(),
  );

  test('a ticket changed since it was seen is unread; one never opened counts from '
      'when it was raised; clock skew is not unread', () {
    const seen = {
      'a': '2026-11-05T09:00:00.000Z',
      'b': '2026-11-05T12:00:00.000Z',
    };
    final tickets = [
      ticket('a', '2026-11-01T09:00:00Z', '2026-11-05T10:00:00Z'),
      ticket('b', '2026-11-01T09:00:00Z', '2026-11-05T10:00:00Z'),
      ticket('new', '2026-11-05T10:00:00Z', '2026-11-05T10:00:00Z'),
      ticket('old', '2026-11-01T09:00:00Z', '2026-11-05T10:00:00Z'),
      ticket('skew', '2026-11-05T10:00:01Z', '2026-11-05T10:00:00Z'),
    ];
    expect(
      [for (final each in tickets) isUnread(each, seen)],
      [true, false, false, true, false],
    );
    expect(unreadCount(tickets, seen), 2);
    expect(
      isUnread(
        const TicketSummary(id: 'x', subject: 'x', status: 'open'),
        seen,
      ),
      isFalse,
    );
  });

  // App feedback, second round (spec §4): unread is something new for the customer, not a
  // change to the request.
  group('unread is something new', () {
    const raised = '2026-11-19T09:00:00Z';
    const seen = {'t1': '2026-11-20T09:00:00.000Z'};

    test('a reply from the team, DavoDesk AI or an automation since the customer looked is '
        'unread', () {
      for (final from in <SenderType>[.staff, .bot, .automation]) {
        final replied = ticket(
          't1',
          raised,
          '2026-11-20T10:00:00Z',
          from: from,
        );
        expect(isUnread(replied, seen), isTrue, reason: '$from');
      }
    });

    test("a status change or the customer's own message is not", () {
      // The team solved it at 10:00, after the customer looked; its last reply came before.
      final solved = ticket(
        't1',
        raised,
        '2026-11-20T10:00:00Z',
        sent: '2026-11-20T08:00:00Z',
      );
      // The customer wrote at 10:00, after they looked.
      final theirs = ticket(
        't1',
        raised,
        '2026-11-20T10:00:00Z',
        from: .endUser,
      );
      expect(isUnread(solved, seen), isFalse);
      expect(isUnread(theirs, seen), isFalse);
    });

    test('a rating request counts until it is answered', () {
      Satisfaction asked(String at, {String? rating}) =>
          Satisfaction(requestedAt: DateTime.parse(at), rating: rating);
      TicketSummary solved(Satisfaction satisfaction) => ticket(
        't1',
        raised,
        '2026-11-20T11:00:00Z',
        from: .endUser,
        satisfaction: satisfaction,
      );
      expect(isUnread(solved(asked('2026-11-20T10:00:00Z')), seen), isTrue);
      expect(
        isUnread(solved(asked('2026-11-20T10:00:00Z', rating: 'good')), seen),
        isFalse,
      );
      // Asked before the customer last looked: not news.
      expect(isUnread(solved(asked('2026-11-20T08:00:00Z')), seen), isFalse);
    });

    test('never opened, it counts from when it was raised', () {
      // The team only moved it on at 10:00; the last message is still the customer's own.
      final moved = ticket(
        't2',
        '2026-11-20T09:00:00Z',
        '2026-11-20T10:00:00Z',
        from: .endUser,
        sent: '2026-11-20T09:00:00Z',
      );
      final replied = ticket(
        't2',
        '2026-11-20T09:00:00Z',
        '2026-11-20T11:00:00Z',
      );
      expect(isUnread(moved, const {}), isFalse);
      expect(isUnread(replied, const {}), isTrue);
    });
  });

  test(
    'keeps markers per channel and customer, and clears them on logout',
    () async {
      final store = SeenStore();
      await store.load('ch_1', 'example-ada');
      await store.mark('t1', DateTime.utc(2026, 11, 5, 10));
      await store.mark('t1', DateTime.utc(2026, 11, 5, 9));
      expect(store.markers, {'t1': '2026-11-05T10:00:00.000Z'});

      final other = SeenStore();
      await other.load('ch_1', 'example-ben');
      expect(other.markers, isEmpty);
      await other.load('ch_2', 'example-ada');
      expect(other.markers, isEmpty);
      await other.load('ch_1', 'example-ada');
      expect(other.markers, {'t1': '2026-11-05T10:00:00.000Z'});

      await store.clear();
      expect(store.markers, isEmpty);
      final after = SeenStore();
      await after.load('ch_1', 'example-ada');
      expect(after.markers, isEmpty);
    },
  );

  test(
    'a customer without a readable subject keys markers under unknown',
    () async {
      final store = SeenStore();
      await store.load('ch_1', null);
      await store.mark('t1', DateTime.utc(2026, 11, 5, 10));
      expect(
        await SharedPreferencesAsync().getString('davodesk.seen.ch_1.unknown'),
        contains('t1'),
      );
    },
  );

  test(
    'a second load waits for the first, so a mark keeps the stored markers',
    () async {
      final preferences = GatedPreferences({
        'davodesk.seen.ch_1.example-ada': '{"t0":"2026-11-01T09:00:00.000Z"}',
      });
      SharedPreferencesAsyncPlatform.instance = preferences;
      final store = SeenStore();
      final first = store.load('ch_1', 'example-ada');
      var secondDone = false;
      final second = store
          .load('ch_1', 'example-ada')
          .then((_) => secondDone = true);
      await pumpEventQueue();
      expect(secondDone, isFalse);

      preferences.gate.complete();
      await second;
      await store.mark('t1', DateTime.utc(2026, 11, 5, 10));
      await first;
      const both = {
        't0': '2026-11-01T09:00:00.000Z',
        't1': '2026-11-05T10:00:00.000Z',
      };
      expect(store.markers, both);
      final again = SeenStore();
      await again.load('ch_1', 'example-ada');
      expect(again.markers, both);
    },
  );

  test(
    'keeps counting in memory when the device storage is unavailable',
    () async {
      SharedPreferencesAsyncPlatform.instance = null;
      final store = SeenStore();
      await store.load('ch_1', 'example-ada');
      await store.mark('t1', DateTime.utc(2026, 11, 5, 10));
      expect(store.markers, {'t1': '2026-11-05T10:00:00.000Z'});
      await store.clear();
      expect(store.markers, isEmpty);
    },
  );
}
