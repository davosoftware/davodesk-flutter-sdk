import 'dart:async';
import 'dart:convert';

import 'package:davodesk_flutter/davodesk_flutter.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/fake_api.dart';

const uuidV4 =
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(
    () => SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty(),
  );

  test(
    "reads the config once, and Home's name and help centre from the session",
    () async {
      final (:client, :api, sockets: _, :identities) = arrange();
      await client.start();
      expect((await client.config()).brandName, 'Davopay');
      await client.config();
      expect(api.configReads, 1);
      expect(client.customerName, 'Ada Lovelace');
      expect(await client.hasHelpCentre(), isTrue);
      expect(await client.hasHelpCentre(), isTrue);
      expect(api.articleReads, 1);
      expect(identities(), 1);
      client.dispose();
    },
  );

  test(
    'forgetConfig reads the config again, but keeps a read on its way',
    () async {
      final (:client, :api, sockets: _, identities: _) = arrange();
      final reading = client.config();
      // Two openings at once: one read.
      client.forgetConfig();
      expect(identical(client.config(), reading), isTrue);
      await reading;
      expect(api.configReads, 1);

      client.forgetConfig();
      await client.config();
      expect(api.configReads, 2);
      client.dispose();
    },
  );

  test('the conversation follows the chat, and startNew begins anew', () async {
    final (:client, api: _, :sockets, identities: _) = arrange();
    await client.start();
    sockets.single.trigger('session', {
      'id': 'cs1',
      'status': 'live',
      'ticket_id': 't1',
      'messages': <Object?>[],
    });
    await pumpEventQueue();
    expect(client.conversation.value.status, 'live');

    await client.startNew();
    expect(client.conversation.value.status, 'none');
    expect(sockets, hasLength(2));
    client.dispose();
  });

  test(
    'a chat that ended helped or idle starts afresh; a closed ticket waits',
    () async {
      final (:client, api: _, :sockets, identities: _) = arrange();
      await client.start();
      sockets.single.trigger('ended', {'reason': 'ticket_closed'});
      await pumpEventQueue();
      expect(sockets, hasLength(1));
      sockets.single.trigger('ended', {'reason': 'helped'});
      await pumpEventQueue();
      expect(sockets, hasLength(2));
      sockets.last.trigger('ended', {'reason': 'idle'});
      await pumpEventQueue();
      expect(sockets, hasLength(3));
      client.dispose();
    },
  );

  test('tells how the session stands, for the app\'s error events', () async {
    final (:client, api: _, sockets: _, identities: _) = arrange(token: '');
    final states = <SessionState>[];
    final changes = client.sessionChanges.listen(states.add);
    await expectLater(
      client.refreshTickets(),
      throwsA(isA<DavoDeskUnavailable>()),
    );
    await pumpEventQueue();
    expect(
      states.last,
      isA<SessionUnavailable>().having((s) => s.code, 'code', 'TOKEN_FAILED'),
    );
    await changes.cancel();
    client.dispose();
  });

  test('a handoff or an ended chat reads the tickets again', () async {
    final (:client, :api, :sockets, identities: _) = arrange();
    await client.start();
    final reads = api.ticketReads;
    sockets.single.trigger('handoff', {
      'ticket_id': 't1',
      'resumed': false,
      'reason': 'customer_requested',
    });
    await pumpEventQueue();
    expect(api.ticketReads, reads + 1);
    sockets.single.trigger('ended', {'reason': 'ticket_closed'});
    await pumpEventQueue();
    expect(api.ticketReads, reads + 2);
    client.dispose();
  });

  // App feedback, third round (spec §1): old requests stay readable in Assistant only.
  test(
    'an answers-only brand opens no socket, and reads the requests',
    () async {
      final (:client, :api, :sockets, identities: _) = arrange();
      api
        ..supportMode = 'assistant_only'
        ..tickets = [
          ticketJson(
            't1',
            updated: '2026-11-05T10:00:00.000Z',
            lastMessage: teamReply('2026-11-05T10:00:00.000Z'),
            unread: true,
          ),
        ];
      await client.start();
      await pumpEventQueue();
      expect(sockets, isEmpty);
      expect(api.ticketReads, 1);
      expect(client.tickets.value.single.id, 't1');
      expect(client.unread.value, 1);
      client.dispose();
    },
  );

  test(
    'a chat refused as Assistant only starts again once the brand offers chat',
    () async {
      final (:client, api: _, :sockets, identities: _) = arrange();
      await client.start();
      await pumpEventQueue();
      sockets.single
        ..trigger('chat_error', {'code': 'ASSISTANT_ONLY'})
        ..trigger('disconnect', 'io server disconnect');
      await pumpEventQueue();
      expect(client.conversation.value.ended, 'assistant_only');

      // Support opens again, and the brand offers chat once more.
      await client.start(refresh: true);
      await pumpEventQueue();
      expect(sockets, hasLength(2));
      expect(client.conversation.value.ended, isNull);
      client.dispose();
    },
  );

  test('unread follows refreshTickets and markSeen', () async {
    final (:client, :api, sockets: _, identities: _) = arrange();
    api.tickets = [
      ticketJson(
        't1',
        updated: '2026-11-05T10:00:00.000Z',
        lastMessage: teamReply('2026-11-05T10:00:00.000Z'),
        unread: true,
      ),
      ticketJson('t2'),
    ];
    await client.refreshTickets();
    expect(client.tickets.value.map((ticket) => ticket.id), ['t1', 't2']);
    expect(client.unread.value, 1);

    await client.markSeen(client.tickets.value.first);
    expect(client.unread.value, 0);

    api.tickets = [
      ticketJson(
        't1',
        updated: '2026-11-06T08:00:00.000Z',
        lastMessage: teamReply('2026-11-06T08:00:00.000Z'),
        unread: true,
      ),
      ticketJson('t2'),
    ];
    await client.refreshTickets();
    expect(client.unread.value, 1);
    client.dispose();
  });

  // App feedback, third round (spec §3).
  test('refreshTickets keeps the open chat, and logout forgets it', () async {
    final (:client, :api, sockets: _, identities: _) = arrange();
    api.openChat = {
      'ticket_id': null,
      'last_activity_at': '2026-12-01T10:00:00.000Z',
    };
    await client.refreshTickets();
    expect(client.openChat.value?.ticketId, isNull);
    expect(
      client.openChat.value?.lastActivityAt,
      DateTime.utc(2026, 12, 1, 10),
    );

    api.openChat = null;
    await client.refreshTickets();
    expect(client.openChat.value, isNull);

    api.openChat = {
      'ticket_id': 't1',
      'last_activity_at': '2026-12-01T10:05:00.000Z',
    };
    await client.refreshTickets();
    expect(client.openChat.value?.ticketId, 't1');
    await client.logout();
    expect(client.openChat.value, isNull);
    client.dispose();
  });

  test('opening a merged ticket follows it, and marks both seen', () async {
    final (:client, :api, sockets: _, identities: _) = arrange();
    api.ticketsById = {
      't1': ticketJson(
        't1',
        updated: '2026-11-04T10:00:00.000Z',
        mergedInto: 't2',
      ),
      't2': ticketJson('t2', updated: '2026-11-05T10:00:00.000Z'),
    };
    final ticket = await client.openTicket('t1');
    expect(ticket.id, 't2');
    // Sent to the API, which keeps it (app feedback, third round, spec §4).
    expect(api.seenCalls, [
      [
        {'ticket_id': 't1', 'up_to': '2026-11-05T10:00:00.000Z'},
        {'ticket_id': 't2', 'up_to': '2026-11-05T10:00:00.000Z'},
      ],
    ]);
    client.dispose();
  });

  test(
    'a malformed identity token hands over the markers kept under unknown',
    () async {
      const id = '6a0000000000000000000001';
      await SharedPreferencesAsync().setString(
        'davodesk.seen.ch_1.unknown',
        jsonEncode({id: '2026-11-05T10:00:00.000Z'}),
      );
      final (:client, :api, sockets: _, identities: _) = arrange(
        token: 'not-a-jwt',
      );
      await client.refreshTickets();
      expect(api.seenCalls.first, [
        {'ticket_id': id, 'up_to': '2026-11-05T10:00:00.000Z'},
      ]);
      client.dispose();
    },
  );

  // App feedback, third round (spec §4): unread is kept on the server.
  group('unread on the server', () {
    const id1 = '6a0000000000000000000001';
    const id2 = '6a0000000000000000000002';
    Map<String, Object?> replied(String id, String at) =>
        ticketJson(id, updated: at, lastMessage: teamReply(at), unread: true);

    test('unread comes from the API, and a sign-out keeps it', () async {
      final (:client, :api, sockets: _, identities: _) = arrange();
      api.tickets = [replied(id1, '2026-11-05T10:00:00.000Z')];
      await client.refreshTickets();
      expect(client.unread.value, 1);

      await client.markSeen(client.tickets.value.single);
      expect(api.seenCalls.single, [
        {'ticket_id': id1, 'up_to': '2026-11-05T10:00:00.000Z'},
      ]);
      // The API now says it was seen; a new session on this phone reads that.
      api.tickets = [
        ticketJson(id1, updated: '2026-11-05T10:00:00.000Z', unread: false),
      ];
      await client.logout();
      await client.refreshTickets();
      expect(client.unread.value, 0);
      client.dispose();
    });

    test('a re-read that races a mark keeps the request read', () async {
      final (:client, :api, sockets: _, identities: _) = arrange();
      api.tickets = [replied(id1, '2026-11-05T10:00:00.000Z')];
      await client.refreshTickets();
      await client.markSeen(client.tickets.value.single);
      // A re-read that left before the mark landed still says unread.
      await client.refreshTickets();
      expect(client.unread.value, 0);
      client.dispose();
    });

    test('a request updated after the mark shows the API again', () async {
      final (:client, :api, sockets: _, identities: _) = arrange();
      api.tickets = [replied(id1, '2026-11-05T10:00:00.000Z')];
      await client.refreshTickets();
      await client.markSeen(client.tickets.value.single);
      api.tickets = [replied(id1, '2026-11-05T10:05:00.000Z')];
      await client.refreshTickets();
      expect(client.unread.value, 1);
      client.dispose();
    });

    test("hands the stored markers over once, and keeps another customer's for them", () async {
      final store = SharedPreferencesAsync();
      await store.setString(
        'davodesk.seen.ch_1.example-ada',
        jsonEncode({
          id1: '2026-11-04T10:00:00.000Z',
          id2: '2026-11-05T10:00:00.000Z',
          'not-a-ticket': '2026-11-05T10:00:00.000Z',
        }),
      );
      await store.setString(
        'davodesk.seen.ch_1.someone-else',
        jsonEncode({id1: '2026-11-01T10:00:00.000Z'}),
      );
      final (:client, :api, sockets: _, identities: _) = arrange();

      await client.refreshTickets();
      expect(api.seenCalls.first, [
        {'ticket_id': id2, 'up_to': '2026-11-05T10:00:00.000Z'},
        {'ticket_id': id1, 'up_to': '2026-11-04T10:00:00.000Z'},
      ]);
      // A phone can be shared: another customer's wait for that customer.
      expect(
        (await store.getKeys()).where(
          (key) => key.startsWith('davodesk.seen.'),
        ),
        {'davodesk.seen.ch_1.someone-else'},
      );

      await client.refreshTickets();
      expect(api.seenCalls, hasLength(1));
      client.dispose();
    });

    test('keeps the markers when the hand-over fails', () async {
      final store = SharedPreferencesAsync();
      await store.setString(
        'davodesk.seen.ch_1.example-ada',
        jsonEncode({id1: '2026-11-04T10:00:00.000Z'}),
      );
      final (:client, :api, sockets: _, identities: _) = arrange();
      api.refuseNextSeen = 503;

      await client.refreshTickets();
      expect(
        await store.getString('davodesk.seen.ch_1.example-ada'),
        isNotNull,
      );
      client.dispose();
    });

    test('a failed mark keeps the dot', () async {
      final (:client, :api, sockets: _, identities: _) = arrange();
      api.tickets = [replied(id1, '2026-11-05T10:00:00.000Z')];
      await client.refreshTickets();
      api.refuseNextSeen = 503;

      await client.markSeen(client.tickets.value.single);
      expect(client.unread.value, 1);
      client.dispose();
    });

    test(
      'a read after the hand-over that fails leaves the first read standing',
      () async {
        await SharedPreferencesAsync().setString(
          'davodesk.seen.ch_1.example-ada',
          jsonEncode({id1: '2026-11-04T10:00:00.000Z'}),
        );
        final (:client, :api, sockets: _, identities: _) = arrange();
        api
          ..tickets = [replied(id1, '2026-11-05T10:00:00.000Z')]
          ..onSeen = () => api.refuseNextTickets = 503;

        await client.refreshTickets();
        expect(api.seenCalls, hasLength(1));
        expect(client.tickets.value.single.id, id1);
        client.dispose();
      },
    );
  });

  // App feedback, third round (spec §3): the honest button is honest at once.
  test('the open chat is known as soon as the customer writes in it', () async {
    final (:client, api: _, :sockets, identities: _) = arrange();
    await client.start();
    await pumpEventQueue();
    sockets.single.trigger('message', {
      'id': 'm1',
      'sender_type': 'bot',
      'content': 'Hi! How can I help?',
      'sent_at': '2026-12-01T09:59:00.000Z',
    });
    await pumpEventQueue();
    expect(client.openChat.value, isNull);

    sockets.single.trigger('message', {
      'id': 'm2',
      'sender_type': 'end_user',
      'content': 'Where is my refund?',
      'sent_at': '2026-12-01T10:00:00.000Z',
    });
    await pumpEventQueue();
    expect(
      client.openChat.value?.lastActivityAt,
      DateTime.utc(2026, 12, 1, 10),
    );
    client.dispose();
  });

  test('raiseTicket puts the extra field on the first line', () async {
    final (:client, :api, sockets: _, identities: _) = arrange();
    await client.raiseTicket(
      subject: 'Card declined',
      message: 'My card…',
      extraLabel: 'Order ID',
      extraValue: ' #VP-8291 ',
    );
    expect(api.raised.last.body, {
      'subject': 'Card declined',
      'message': 'Order ID: #VP-8291\n\nMy card…',
    });

    await client.raiseTicket(
      subject: 'Again',
      message: 'Hello',
      extraLabel: 'Order ID',
      extraValue: '  ',
    );
    expect(api.raised.last.body['message'], 'Hello');

    final keys = [for (final each in api.raised) each.key];
    expect(keys, everyElement(matches(uuidV4)));
    expect(keys.toSet(), hasLength(2));
    client.dispose();
  });

  test('raiseTicket passes the brand’s subject key on', () async {
    final (:client, :api, sockets: _, identities: _) = arrange();
    await client.raiseTicket(
      subject: 'Card declined',
      message: 'My card…',
      subjectKey: 'rsub_1',
    );
    expect(api.raised.last.body, {
      'subject': 'Card declined',
      'message': 'My card…',
      'subject_key': 'rsub_1',
    });
    client.dispose();
  });

  // App feedback, second round (spec §6).
  test('raiseTicket passes the external id on', () async {
    final (:client, :api, sockets: _, identities: _) = arrange();
    await client.raiseTicket(
      subject: 'Report an issue',
      message: 'The transfer failed',
      externalId: ' tx:VP-8291 ',
    );
    expect(api.raised.last.body, {
      'subject': 'Report an issue',
      'message': 'The transfer failed',
      'external_id': 'tx:VP-8291',
    });

    // A blank id is none.
    await client.raiseTicket(
      subject: 'Report an issue',
      message: 'Still failing',
      externalId: '  ',
    );
    expect(api.raised.last.body.containsKey('external_id'), isFalse);
    client.dispose();
  });

  test('retries a raise lost in transit with the same key', () {
    fakeAsync((async) {
      final (:client, :api, sockets: _, identities: _) = arrange();
      api.dropNextRaise = true;
      RaisedTicket? raised;
      client
          .raiseTicket(subject: 'Card declined', message: 'My card…')
          .then((value) => raised = value);
      async.elapse(const Duration(seconds: 2));
      expect(raised?.ticket.id, 't9');
      expect(api.raised, hasLength(2));
      expect(api.raised.first.key, api.raised.last.key);
      client.dispose();
    });
  });

  // App feedback spec §1: a send that gives up shows as not sent. One written to a
  // connection that had already died is never answered.
  group('a message the server never answers', () {
    const snapshot = {
      'id': 'cs1',
      'status': 'bot',
      'ticket_id': null,
      'messages': <Object?>[],
    };
    bool failed(DavoDeskClient client) =>
        client.conversation.value.pending.single.failed;

    test('shows as not sent after 20 seconds live', () {
      fakeAsync((async) {
        final (:client, api: _, :sockets, identities: _) = arrange();
        unawaited(client.start());
        async.flushMicrotasks();
        sockets.single
          ..trigger('session', snapshot)
          ..answers['message'] = Completer<Object?>().future;
        unawaited(client.send('Hello?'));
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 19));
        expect(failed(client), isFalse);
        async.elapse(const Duration(seconds: 1));
        expect(failed(client), isTrue);
        client.dispose();
      });
    });

    test(
      'waits as Sending… while the chat reconnects, and counts again once live',
      () {
        fakeAsync((async) {
          final (:client, api: _, :sockets, identities: _) = arrange();
          unawaited(client.start());
          async.flushMicrotasks();
          final socket = sockets.single
            ..trigger('session', snapshot)
            ..answers['message'] = Completer<Object?>().future;
          unawaited(client.send('Hello?'));
          async.flushMicrotasks();
          async.elapse(const Duration(seconds: 10));
          socket.trigger('disconnect', 'transport close');
          async.elapse(const Duration(minutes: 1));
          expect(failed(client), isFalse);

          // Back, and the server's snapshot has not got it.
          socket.trigger('session', snapshot);
          async.elapse(const Duration(seconds: 19));
          expect(failed(client), isFalse);
          // A refresh while live does not start the count again.
          socket.trigger('session', snapshot);
          async.elapse(const Duration(seconds: 1));
          expect(failed(client), isTrue);
          client.dispose();
        });
      },
    );
  });

  test('a 401 opens a fresh session and tries once more', () async {
    final (:client, :api, sockets: _, identities: _) = arrange();
    api
      ..tickets = [ticketJson('t1')]
      ..refuseNextTickets = 401;
    await client.refreshTickets();
    expect(api.opens, 2);
    expect(api.ticketReads, 2);
    expect(client.tickets.value, hasLength(1));
    client.dispose();
  });

  test(
    'the app coming back opens a fresh session and reads the tickets again',
    () async {
      final (:client, :api, sockets: _, :identities) = arrange();
      await client.refreshTickets();
      final binding = TestWidgetsFlutterBinding.instance;
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
      ]) {
        binding.handleAppLifecycleStateChanged(state);
      }
      expect(identities(), 1);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pumpEventQueue();
      expect(identities(), 2);
      expect(api.ticketReads, 2);
      client.dispose();
    },
  );

  // App feedback spec §3.
  test('asks for a fresh snapshot when the chat opens again and when the app comes back', () async {
    final (:client, api: _, :sockets, identities: _) = arrange();
    await client.start();
    sockets.single.trigger('session', {
      'id': 'cs1',
      'status': 'bot',
      'ticket_id': null,
      'messages': <Object?>[],
    });
    await pumpEventQueue();
    int syncs() =>
        sockets.single.sent.where((sent) => sent[0] == 'session:sync').length;

    // Home starting the chat asks for nothing more.
    await client.start();
    await pumpEventQueue();
    expect(syncs(), 0);

    await client.start(refresh: true);
    await pumpEventQueue();
    expect(syncs(), 1);

    final binding = TestWidgetsFlutterBinding.instance;
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      binding.handleAppLifecycleStateChanged(state);
    }
    await pumpEventQueue();
    expect(syncs(), 2);
    client.dispose();
  });

  test(
    'logout ends the session, forgets the markers, and asks again next time',
    () async {
      final (:client, :api, sockets: _, :identities) = arrange();
      api
        ..tickets = [ticketJson('t1', updated: '2026-11-05T10:00:00.000Z')]
        ..ticketsById = {
          't1': ticketJson('t1', updated: '2026-11-05T10:00:00.000Z'),
        };
      await client.refreshTickets();
      await client.openTicket('t1');

      await client.logout();
      expect(api.loggedOut, isTrue);
      expect(
        await SharedPreferencesAsync().getString(
          'davodesk.seen.ch_1.example-ada',
        ),
        isNull,
      );
      expect(client.tickets.value, isEmpty);
      expect(client.unread.value, 0);
      expect(client.customerName, isNull);

      await client.refreshTickets();
      expect(identities(), 2);
      client.dispose();
    },
  );
}
