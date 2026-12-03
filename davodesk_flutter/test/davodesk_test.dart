import 'dart:async';

import 'package:davodesk_flutter/davodesk_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as m;
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/fake_api.dart';
import 'support/fakes.dart';

/// An app on the framework's Material, with DavoDesk initialized over [api].
Future<
  ({
    BuildContext context,
    FakeApi api,
    List<FakeSocket> sockets,
    List<DavoDeskEvent> events,
  })
>
host(WidgetTester tester, {FakeApi? api, String token = 'ada'}) async {
  tester.view
    ..physicalSize = const Size(1170, 2532)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final (:client, api: fake, :sockets, identities: _) = arrange(
    api: api,
    token: token,
  );
  await DavoDesk.initializeWith(client);
  final events = <DavoDeskEvent>[];
  final listening = DavoDesk.events.listen(events.add);
  addTearDown(listening.cancel);
  late BuildContext context;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (inside) {
          context = inside;
          return const Scaffold(body: Center(child: Text('Acme')));
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (context: context, api: fake, sockets: sockets, events: events);
}

Future<void> finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await DavoDesk.reset();
}

void main() {
  setUp(
    () => SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty(),
  );

  testWidgets('show opens Home, and each page opens its page', (tester) async {
    final (:context, api: _, sockets: _, events: _) = await host(tester);
    final pages = {
      DavoDeskPage.home: 'How can we help?',
      DavoDeskPage.chats: 'No chats yet',
      DavoDeskPage.help: 'Search help articles',
      DavoDeskPage.contact: 'Have a question? Our team is here to help.',
    };
    for (final MapEntry(key: page, value: words) in pages.entries) {
      DavoDesk.show(context, page: page);
      await tester.pumpAndSettle();
      expect(find.text(words), findsOneWidget, reason: '$page');
      Navigator.of(context).popUntil((route) => route.isFirst);
      await tester.pumpAndSettle();
      expect(find.text('Acme'), findsOneWidget);
    }
    await finish(tester);
  });

  // App feedback, third round (spec §1): a brand that only answers from its articles
  // takes no requests.
  testWidgets('in Assistant only, show(contact) opens Help', (tester) async {
    final (:context, api: _, sockets: _, events: _) = await host(
      tester,
      api: FakeApi()..supportMode = 'assistant_only',
    );
    DavoDesk.show(context, page: DavoDeskPage.contact);
    await tester.pumpAndSettle();
    expect(find.text('Search help articles'), findsOneWidget);
    expect(
      find.text('Have a question? Our team is here to help.'),
      findsNothing,
    );
    await finish(tester);
  });

  // App feedback, third round (spec §3, Review Focus 5): no second chat.
  testWidgets(
    'Continue your open chat goes on in the chat Home opened, with no new one',
    (tester) async {
      final (:context, api: _, :sockets, events: _) = await host(
        tester,
        api: FakeApi()
          ..openChat = {
            'ticket_id': null,
            'last_activity_at': '2026-12-01T10:00:00.000Z',
          },
      );
      DavoDesk.show(context);
      await tester.pumpAndSettle();
      expect(sockets, hasLength(1));
      await tester.tap(find.text('Chat with us'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue your open chat'));
      await tester.pumpAndSettle();
      // The chat, on the connection Home opened.
      expect(find.text('Ask a question…'), findsOneWidget);
      expect(sockets, hasLength(1));
      expect(sockets.single.disconnects, 0);
      await finish(tester);
    },
  );

  testWidgets('a row on Home leads to its page, and back comes back', (
    tester,
  ) async {
    final (:context, api: _, sockets: _, events: _) = await host(tester);
    DavoDesk.show(context);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chat with us'));
    await tester.pumpAndSettle();
    expect(find.text('No chats yet'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Back'));
    await tester.pumpAndSettle();
    expect(find.text('How can we help?'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('ask opens a conversation and sends the text', (tester) async {
    final (:context, api: _, :sockets, events: _) = await host(tester);
    DavoDesk.ask(context, 'Where is my order?');
    await tester.pumpAndSettle();
    sockets.single.trigger('session', {
      'id': 'cs1',
      'status': 'answers',
      'ticket_id': null,
      'messages': <Object?>[],
    });
    await tester.pumpAndSettle();
    expect(sockets.single.sent, [
      [
        'message',
        {'content': 'Where is my order?', 'client_id': isA<String>()},
      ],
    ]);
    await finish(tester);
  });

  testWidgets('opening support again reads the channel’s look again', (
    tester,
  ) async {
    final (:context, :api, :sockets, events: _) = await host(
      tester,
      api: FakeApi()..configExtras = {'ai_agent_name': 'Callie'},
    );
    // Read once already, for the unread badge; then once per opening.
    final before = api.configReads;
    DavoDesk.ask(context, 'Where is my order?');
    await tester.pumpAndSettle();
    sockets.single.trigger('session', {
      'id': 'cs1',
      'status': 'answers',
      'ticket_id': null,
      'messages': <Object?>[],
    });
    await tester.pumpAndSettle();
    expect(find.text('Callie'), findsOneWidget);
    expect(api.configReads, before + 1);
    Navigator.of(context).popUntil((route) => route.isFirst);
    await tester.pumpAndSettle();

    // Saved in DavoDesk while the app stays open.
    api.configExtras = {'ai_agent_name': 'Ada'};
    DavoDesk.ask(context, 'And my refund?');
    await tester.pumpAndSettle();
    expect(find.text('Ada'), findsOneWidget);
    expect(find.text('Callie'), findsNothing);
    expect(api.configReads, before + 2);

    Navigator.of(context).popUntil((route) => route.isFirst);
    await tester.pumpAndSettle();
    DavoDesk.show(context);
    await tester.pumpAndSettle();
    expect(find.text('How can we help?'), findsOneWidget);
    expect(api.configReads, before + 3);
    await finish(tester);
  });

  testWidgets(
    'a look that cannot be read again opens support with the last one',
    (tester) async {
      final (:context, :api, :sockets, :events) = await host(
        tester,
        api: FakeApi()..configExtras = {'ai_agent_name': 'Callie'},
      );
      api.refuseNextConfig = 503;
      DavoDesk.ask(context, 'Where is my order?');
      await tester.pumpAndSettle();
      sockets.single.trigger('session', {
        'id': 'cs1',
        'status': 'answers',
        'ticket_id': null,
        'messages': <Object?>[],
      });
      await tester.pumpAndSettle();
      expect(find.text('Callie'), findsOneWidget);
      expect(events.whereType<DavoDeskError>(), isEmpty);
      await finish(tester);
    },
  );

  testWidgets(
    'a slow look opens support with the last one, without waiting long',
    (tester) async {
      final (:context, :api, :sockets, events: _) = await host(
        tester,
        api: FakeApi()..configExtras = {'ai_agent_name': 'Callie'},
      );
      final before = api.configReads;
      final slow = api.holdConfig = Completer<void>();
      api.configExtras = {'ai_agent_name': 'Ada'};
      DavoDesk.ask(context, 'Where is my order?');
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Callie'), findsOneWidget);

      // The read lands for next time, and the open page waited on it rather than asking again.
      slow.complete();
      api.holdConfig = null;
      await tester.pumpAndSettle();
      expect(api.configReads, before + 1);
      sockets.single.trigger('session', {
        'id': 'cs1',
        'status': 'answers',
        'ticket_id': null,
        'messages': <Object?>[],
      });
      await tester.pumpAndSettle();
      await finish(tester);
    },
  );

  // App feedback spec §4.
  testWidgets(
    'after sending, the request opens saying where the message went',
    (tester) async {
      const id = 'a00000000000008dee9d';
      final (:context, :api, sockets: _, events: _) = await host(
        tester,
        api: FakeApi()
          ..raisedTicketId = id
          ..ticketsById = {id: ticketJson(id, subject: 'Card declined')},
      );
      Future<void> send() async {
        DavoDesk.show(context, page: DavoDeskPage.contact);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('subject')),
          'Card declined',
        );
        await tester.enterText(find.byKey(const Key('message')), 'My card…');
        await tester.pump();
        await tester.tap(find.text('Send'));
        await tester.pumpAndSettle();
      }

      await send();
      // On the request itself, which the form gave way to.
      expect(find.text('Card declined'), findsOneWidget);
      expect(find.text('Sent. We’ll reply here.'), findsOneWidget);
      Navigator.of(context).popUntil((route) => route.isFirst);
      await tester.pumpAndSettle();

      api.raiseResumes = true;
      await send();
      expect(find.text('Added to your open request #8DEE9D'), findsOneWidget);
      await finish(tester);
    },
  );

  // App feedback spec §7.
  testWidgets(
    'Start a new chat from Chats while Home is open raises no assertion',
    (tester) async {
      final (:context, api: _, sockets: _, events: _) = await host(tester);
      DavoDesk.show(context);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chat with us'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start a new chat'));
      await tester.pump();
      // Home listens to the chat; it must not be told mid-build.
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await finish(tester);
    },
  );

  // App feedback spec §7: this host is on Flutter's own Material, whose overlay has no
  // material_ui words.
  testWidgets('the attachment sheet opens in an app on Flutter Material', (
    tester,
  ) async {
    final (:context, api: _, :sockets, events: _) = await host(tester);
    await DavoDesk.ask(context, 'My card was declined');
    await tester.pumpAndSettle();
    // With the team, on a ticket: the chat takes files.
    sockets.last.trigger('session', {
      'id': 'cs1',
      'status': 'live',
      'ticket_id': 't1',
      'messages': <Object?>[],
    });
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Attach'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Photo'), findsOneWidget);
    expect(find.text('File'), findsOneWidget);
    await finish(tester);
  });

  testWidgets(
    'the text toolbar opens in an app on Flutter Material',
    (tester) async {
      final (:context, api: _, sockets: _, events: _) = await host(
        tester,
        api: FakeApi()
          ..ticketsById = {
            't1': {
              ...ticketJson('t1', status: 'resolved'),
              'satisfaction': {
                'requested_at': '2026-11-05T10:00:00.000Z',
                'rating': null,
              },
            },
          },
      );
      // Every text field the SDK has: the form, Help's search, a rating's
      // comment, and the chat's box.
      final opens = <String, Future<void> Function()>{
        'contact': () => DavoDesk.show(context, page: DavoDeskPage.contact),
        'help': () => DavoDesk.show(context, page: DavoDeskPage.help),
        'rating': () => DavoDesk.openTicket(context, 't1'),
        'chat': () => DavoDesk.ask(context, 'Hello'),
      };
      for (final MapEntry(key: where, value: open) in opens.entries) {
        unawaited(open());
        await tester.pumpAndSettle();
        final field = find.byType(m.TextField).first;
        await tester.enterText(field, 'Some words here');
        await tester.longPress(field);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: where);
        expect(
          find.byType(m.AdaptiveTextSelectionToolbar),
          findsOneWidget,
          reason: where,
        );
        Navigator.of(context).popUntil((route) => route.isFirst);
        await tester.pumpAndSettle();
      }
      await finish(tester);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('openTicket opens that ticket', (tester) async {
    final (:context, api: _, sockets: _, events: _) = await host(
      tester,
      api: FakeApi()
        ..ticketsById = {
          't1': ticketJson('t1', subject: 'Virtual card refund'),
        },
    );
    DavoDesk.openTicket(context, 't1');
    await tester.pumpAndSettle();
    expect(find.text('Virtual card refund'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('the events: opened and closed, unread, and a raised ticket', (
    tester,
  ) async {
    final (:context, :api, :sockets, :events) = await host(
      tester,
      api: FakeApi()
        ..tickets = [
          ticketJson(
            't0',
            updated: '2026-11-05T10:00:00.000Z',
            lastMessage: teamReply('2026-11-05T10:00:00.000Z'),
            unread: true,
          ),
        ],
    );
    // Read at initialize, for the badge before support is first opened.
    expect(DavoDesk.unread.value, 1);

    api.tickets = [
      ...api.tickets,
      ticketJson(
        't1',
        updated: '2026-11-06T10:00:00.000Z',
        lastMessage: teamReply('2026-11-06T10:00:00.000Z'),
        unread: true,
      ),
    ];
    DavoDesk.show(context);
    await tester.pumpAndSettle();
    expect(events.whereType<DavoDeskOpened>(), hasLength(1));
    expect(
      events,
      contains(isA<DavoDeskUnread>().having((e) => e.count, 'count', 2)),
    );

    sockets.single.trigger('handoff', {
      'ticket_id': '6a0000000000009bbc55',
      'resumed': false,
      'reason': 'customer_requested',
    });
    await tester.pumpAndSettle();
    expect(
      events.whereType<DavoDeskTicketRaised>().single,
      isA<DavoDeskTicketRaised>()
          .having((e) => e.id, 'id', '6a0000000000009bbc55')
          .having((e) => e.reference, 'reference', '#9BBC55'),
    );

    await tester.tap(find.bySemanticsLabel('Close'));
    await tester.pumpAndSettle();
    expect(events.whereType<DavoDeskClosed>(), hasLength(1));
    await finish(tester);
  });

  testWidgets('a refused identity token is an error event, once', (
    tester,
  ) async {
    final (context: _, api: _, sockets: _, :events) = await host(
      tester,
      token: '',
    );
    expect(
      events.whereType<DavoDeskError>().single,
      isA<DavoDeskError>().having((e) => e.code, 'code', 'TOKEN_FAILED'),
    );
    await finish(tester);
  });

  // An app can only listen once initialize returns: an error told before it listened
  // still reaches it, by design rather than by timing.
  testWidgets(
    'an error told before the app listens reaches its first listener',
    (tester) async {
      final (:client, api: _, sockets: _, identities: _) = arrange(token: '');
      await DavoDesk.initializeWith(client);
      await tester.pump(const Duration(seconds: 1));

      final events = <DavoDeskEvent>[];
      final listening = DavoDesk.events.listen(events.add);
      addTearDown(listening.cancel);
      await tester.pump();
      expect(
        events.whereType<DavoDeskError>().single,
        isA<DavoDeskError>().having((e) => e.code, 'code', 'TOKEN_FAILED'),
      );
      await finish(tester);
    },
  );

  testWidgets(
    'logout pops the support routes, clears unread, and ends the session',
    (tester) async {
      final (:context, :api, sockets: _, :events) = await host(
        tester,
        api: FakeApi()
          ..tickets = [
            ticketJson(
              't0',
              updated: '2026-11-05T10:00:00.000Z',
              lastMessage: teamReply('2026-11-05T10:00:00.000Z'),
              unread: true,
            ),
          ],
      );
      DavoDesk.show(context);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chat with us'));
      await tester.pumpAndSettle();

      await DavoDesk.logout();
      await tester.pumpAndSettle();
      expect(find.text('Acme'), findsOneWidget);
      expect(find.text('How can we help?'), findsNothing);
      expect(DavoDesk.unread.value, 0);
      expect(api.loggedOut, isTrue);
      expect(events.whereType<DavoDeskClosed>(), hasLength(1));
      await finish(tester);
    },
  );

  test('a call before initialize throws', () async {
    await DavoDesk.reset();
    expect(
      () => DavoDesk.unread,
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          'Call DavoDesk.initialize first.',
        ),
      ),
    );
    expect(DavoDesk.logout, throwsStateError);
  });

  // App feedback, second round (spec §5): the count stays current.
  testWidgets('refresh reads the requests again and updates unread', (
    tester,
  ) async {
    final (context: _, :api, sockets: _, events: _) = await host(tester);
    expect(DavoDesk.unread.value, 0);
    final reads = api.ticketReads;

    api.tickets = [
      ticketJson(
        't1',
        updated: '2026-11-05T10:00:00.000Z',
        lastMessage: teamReply('2026-11-05T10:00:00.000Z'),
        unread: true,
      ),
    ];
    await DavoDesk.refresh();
    expect(api.ticketReads, reads + 1);
    expect(DavoDesk.unread.value, 1);

    // A read that fails leaves the count as it was, and throws nothing.
    api.refuseNextTickets = 503;
    await DavoDesk.refresh();
    expect(api.ticketReads, reads + 2);
    expect(DavoDesk.unread.value, 1);
    await finish(tester);
  });

  testWidgets('while support is open, the requests are read again every 30 seconds, and not after '
      'it closes', (tester) async {
    final (:context, :api, sockets: _, events: _) = await host(tester);
    final binding = TestWidgetsFlutterBinding.instance;
    void become(List<AppLifecycleState> states) {
      for (final state in states) {
        binding.handleAppLifecycleStateChanged(state);
      }
    }

    DavoDesk.show(context);
    await tester.pumpAndSettle();
    final opened = api.ticketReads;
    await tester.pump(const Duration(seconds: 30));
    expect(api.ticketReads, opened + 1);
    await tester.pump(const Duration(seconds: 30));
    expect(api.ticketReads, opened + 2);

    // In the background, nothing.
    become([.inactive, .hidden, .paused]);
    final paused = api.ticketReads;
    await tester.pump(const Duration(seconds: 30));
    expect(api.ticketReads, paused);
    // Coming back reads once on its own; then every 30 seconds again.
    become([.hidden, .inactive, .resumed]);
    await tester.pumpAndSettle();
    final back = api.ticketReads;
    await tester.pump(const Duration(seconds: 30));
    expect(api.ticketReads, back + 1);

    Navigator.of(context).popUntil((route) => route.isFirst);
    await tester.pumpAndSettle();
    final closed = api.ticketReads;
    await tester.pump(const Duration(seconds: 30));
    await tester.pump(const Duration(seconds: 30));
    expect(api.ticketReads, closed);
    await finish(tester);
  });

  // App feedback, second round (spec §7): the app raises a request itself, such as Report
  // issue on a transaction, and the customer lands on it.
  group('raiseTicket', () {
    const id = '6a0000000000009bbc55';
    FakeApi reporting() => FakeApi()
      ..raisedTicketId = id
      ..ticketsById = {id: ticketJson(id, subject: 'Report an issue')};

    testWidgets(
      'raiseTicket raises, opens the request with its banner, and tells events',
      (tester) async {
        final (:context, :api, sockets: _, :events) = await host(
          tester,
          api: reporting(),
        );
        Future<RaisedTicket> report(String message) => DavoDesk.raiseTicket(
          context,
          subject: 'Report an issue',
          message: message,
          externalId: 'tx:VP-8291',
        );

        final first = report('The transfer VP-8291 failed');
        await tester.pumpAndSettle();
        expect((await first).resumed, isFalse);
        expect(api.raised.single.body['external_id'], 'tx:VP-8291');
        expect(find.text('Sent. We’ll reply here.'), findsOneWidget);
        expect(
          events.whereType<DavoDeskTicketRaised>().single,
          isA<DavoDeskTicketRaised>().having(
            (e) => e.reference,
            'reference',
            '#9BBC55',
          ),
        );
        Navigator.of(context).popUntil((route) => route.isFirst);
        await tester.pumpAndSettle();

        // A second report on the same transaction joins the first.
        api.raiseResumes = true;
        final second = report('It failed again');
        await tester.pumpAndSettle();
        expect((await second).resumed, isTrue);
        expect(find.text('Added to your open request #9BBC55'), findsOneWidget);
        expect(events.whereType<DavoDeskTicketRaised>(), hasLength(1));
        await finish(tester);
      },
    );

    testWidgets('in Assistant only, raiseTicket refuses and opens nothing', (
      tester,
    ) async {
      final (:context, :api, sockets: _, :events) = await host(
        tester,
        api: reporting()..supportMode = 'assistant_only',
      );
      await expectLater(
        DavoDesk.raiseTicket(
          context,
          subject: 'Report an issue',
          message: 'It failed',
        ),
        throwsA(isA<DavoDeskNoRequests>()),
      );
      await tester.pumpAndSettle();
      expect(api.raised, isEmpty);
      expect(find.text('Acme'), findsOneWidget);
      expect(events.whereType<DavoDeskOpened>(), isEmpty);
      await finish(tester);
    });

    testWidgets('a failed raise throws and opens nothing', (tester) async {
      final (:context, :api, sockets: _, :events) = await host(
        tester,
        api: reporting()..refuseNextRaise = 422,
      );
      await expectLater(
        DavoDesk.raiseTicket(
          context,
          subject: 'Report an issue',
          message: 'It failed',
        ),
        throwsA(isA<DavoDeskApiError>().having((e) => e.status, 'status', 422)),
      );
      await tester.pumpAndSettle();
      expect(api.raised, hasLength(1));
      expect(find.text('Acme'), findsOneWidget);
      expect(events.whereType<DavoDeskTicketRaised>(), isEmpty);
      await finish(tester);
    });

    testWidgets(
      'a page gone before the raise ends still raises, and opens nothing',
      (tester) async {
        final (:context, :api, sockets: _, :events) = await host(
          tester,
          api: reporting(),
        );
        // The app's own page, which the customer leaves while the raise is on its way.
        late BuildContext transaction;
        unawaited(
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (inside) {
                transaction = inside;
                return const Scaffold(body: Text('Transfer VP-8291'));
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        api.holdConfig = Completer<void>();
        final raising = DavoDesk.raiseTicket(
          transaction,
          subject: 'Report an issue',
          message: 'It failed',
          externalId: 'tx:VP-8291',
        );
        Navigator.of(transaction).pop();
        await tester.pumpAndSettle();
        expect(find.text('Transfer VP-8291'), findsNothing);

        api.holdConfig!.complete();
        await tester.pumpAndSettle();
        expect((await raising).ticket.id, id);
        expect(api.raised, hasLength(1));
        expect(find.text('Acme'), findsOneWidget);
        expect(find.text('Sent. We’ll reply here.'), findsNothing);
        expect(events.whereType<DavoDeskTicketRaised>(), hasLength(1));
        await finish(tester);
      },
    );
  });
}
