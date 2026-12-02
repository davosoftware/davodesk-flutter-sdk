import 'package:davodesk_flutter/src/ui/core/scope.dart';
import 'package:davodesk_flutter/src/ui/features/messages/messages_page.dart';
import 'package:davodesk_flutter/src/ui/widgets/brand_tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/fake_api.dart';
import '../support/pages.dart';

FakeApi withTickets() => FakeApi()
  ..configExtras = {'ai_agent_name': 'Callie'}
  ..tickets = [
    ticketJson(
      'a00000000000a31f07',
      status: 'resolved',
      subject: 'Withdrawal to my bank account',
      updated: '2026-11-03T10:00:00.000Z',
      lastMessage: {'sender_type': 'end_user', 'preview': 'Thanks, it arrived'},
      // Solved, the team asked for a rating, which is still unread.
      satisfaction: {'requested_at': '2026-11-03T10:00:00.000Z'},
      unread: true,
    ),
    ticketJson(
      '6a0000000000009bbc55',
      status: 'pending',
      subject: 'Virtual card refund',
      updated: '2026-11-05T10:00:00.000Z',
      lastMessage: {
        'sender_type': 'bot',
        'preview': 'Here is how refunds work',
        'sent_at': '2026-11-05T10:00:00.000Z',
      },
      unread: true,
    ),
  ];

void main() {
  setUp(
    () => SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty(),
  );

  testWidgets(
    'lists each conversation, newest first, with who wrote last, its state, '
    'reference and an unread dot',
    (tester) async {
      final page = await pumpPage(tester, MessagesPage.new, api: withTickets());
      final refund = tester.getTopLeft(find.text('Virtual card refund'));
      final withdrawal = tester.getTopLeft(
        find.text('Withdrawal to my bank account'),
      );
      expect(refund.dy, lessThan(withdrawal.dy));
      expect(find.text('Callie: Here is how refunds work'), findsOneWidget);
      expect(find.text('You: Thanks, it arrived'), findsOneWidget);
      expect(find.text('Reply · #9BBC55'), findsOneWidget);
      expect(find.text('Solved · #A31F07'), findsOneWidget);
      expect(find.byKey(const Key('unread')), findsNWidgets(2));
      await page.finish(tester);
    },
  );

  // App feedback spec §6.
  testWidgets("a row shows the brand's tile, not the customer's own initial", (
    tester,
  ) async {
    final api = withTickets();
    api.tickets = [
      ...api.tickets,
      ticketJson(
        'b00000000000000d1a5e',
        subject: 'Card limit',
        updated: '2026-11-04T10:00:00.000Z',
        lastMessage: {
          'sender_type': 'staff',
          'sender_display_name': 'Mara',
          'preview': 'Raised it for you',
        },
      ),
    ];
    final page = await pumpPage(tester, MessagesPage.new, api: api);
    final list = find.byType(ListView);
    // The customer wrote last on one, DavoDesk AI on another: the brand on both.
    expect(
      find.descendant(of: list, matching: find.byType(BrandTile)),
      findsNWidgets(2),
    );
    expect(find.text('Y'), findsNothing);
    expect(find.text('C'), findsNothing);
    // A person on the team on the third: their initial.
    expect(find.text('M'), findsOneWidget);
    await page.finish(tester);
  });

  testWidgets('opening a ticket marks it seen, and leads to it', (
    tester,
  ) async {
    final page = await pumpPage(tester, MessagesPage.new, api: withTickets());
    await tester.tap(find.text('Virtual card refund'));
    await tester.pumpAndSettle();
    expect(page.went, [
      isA<TicketPlace>().having(
        (place) => place.id,
        'id',
        '6a0000000000009bbc55',
      ),
    ]);
    expect(find.byKey(const Key('unread')), findsOneWidget);
    expect(page.client.unread.value, 1);
    await page.finish(tester);
  });

  testWidgets('Chats, and the empty state with only the bottom button', (
    tester,
  ) async {
    final page = await pumpPage(tester, MessagesPage.new);
    expect(find.text('Chats'), findsOneWidget);
    expect(find.text('No chats yet'), findsOneWidget);
    expect(find.text('Chats with the team will be shown here'), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.text('Start a new chat'), findsOneWidget);
    await page.finish(tester);
  });

  testWidgets('Start a new chat sits at the bottom and starts a fresh chat', (
    tester,
  ) async {
    final page = await pumpPage(tester, MessagesPage.new, api: withTickets());
    expect(find.bySemanticsLabel('New conversation'), findsNothing);
    final button = find.widgetWithText(FilledButton, 'Start a new chat');
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(tester.getRect(button).bottom, greaterThan(screen.height - 24));
    expect(tester.getRect(button).width, greaterThan(screen.width - 40));
    await tester.tap(button);
    expect(page.went, [
      isA<ConversationPlace>().having((place) => place.fresh, 'fresh', isTrue),
    ]);
    await page.finish(tester);
  });

  // App feedback, third round (spec §1): old requests stay readable, and nothing
  // reaches the team.
  testWidgets(
    'in Assistant only, the Chats page lists old requests with no Start a new chat',
    (tester) async {
      final page = await pumpPage(
        tester,
        MessagesPage.new,
        api: withTickets()..supportMode = 'assistant_only',
      );
      expect(find.text('Virtual card refund'), findsOneWidget);
      expect(find.text('Withdrawal to my bank account'), findsOneWidget);
      expect(find.byKey(const Key('unread')), findsNWidgets(2));
      expect(find.text('Start a new chat'), findsNothing);
      expect(find.byType(FilledButton), findsNothing);
      await page.finish(tester);
    },
  );

  // App feedback, third round (spec §3): one open chat at a time.
  testWidgets('with an open chat, the Chats button says Continue your open chat and opens it '
      'without starting anew', (tester) async {
    final page = await pumpPage(
      tester,
      MessagesPage.new,
      api: withTickets()
        ..openChat = {
          'ticket_id': null,
          'last_activity_at': '2026-12-01T10:00:00.000Z',
        },
    );
    expect(find.text('Start a new chat'), findsNothing);
    await tester.tap(
      find.widgetWithText(FilledButton, 'Continue your open chat'),
    );
    expect(page.went, [
      isA<ConversationPlace>().having((place) => place.fresh, 'fresh', isFalse),
    ]);
    await page.finish(tester);
  });

  testWidgets('without one, Start a new chat starts a fresh chat', (
    tester,
  ) async {
    final page = await pumpPage(tester, MessagesPage.new, api: withTickets());
    expect(find.text('Continue your open chat'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Start a new chat'));
    expect(page.went, [
      isA<ConversationPlace>().having((place) => place.fresh, 'fresh', isTrue),
    ]);
    await page.finish(tester);
  });

  // App feedback, third round (spec §2).
  testWidgets(
    'a row from yesterday says Yesterday, and one from today its time',
    (tester) async {
      final page = await pumpPage(
        tester,
        MessagesPage.new,
        api: FakeApi()
          ..tickets = [
            ticketJson(
              'a00000000000a31f07',
              subject: 'Withdrawal',
              updated: phoneTime(1, 9, 0),
            ),
            ticketJson(
              '6a0000000000009bbc55',
              subject: 'Refund',
              updated: phoneTime(0, 14, 5),
            ),
          ],
      );
      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.text('2:05 PM'), findsOneWidget);
      await page.finish(tester);
    },
  );

  testWidgets('nothing overflows at 200 % text', (tester) async {
    final page = await pumpPage(
      tester,
      MessagesPage.new,
      api: withTickets(),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    await page.finish(tester);
  });
}
