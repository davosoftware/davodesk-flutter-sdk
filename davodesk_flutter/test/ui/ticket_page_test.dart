import 'package:davodesk_flutter/src/ui/core/scope.dart';
import 'package:davodesk_flutter/src/ui/features/ticket/ticket_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/fake_api.dart';
import '../support/pages.dart';

const id = '6a0000000000009bbc55';

FakeApi withTicket(Map<String, Object?> extra) => FakeApi()
  ..configExtras = {'ai_agent_name': 'Callie'}
  ..ticketsById = {
    id: {
      ...ticketJson(id, subject: 'Virtual card refund', status: 'pending'),
      'messages': [
        {
          'id': 'm1',
          'sender_type': 'end_user',
          'content': 'Where is my refund?',
        },
        {'id': 'm2', 'sender_type': 'bot', 'content': 'Refunds take 3 days.'},
        {
          'id': 'm3',
          'sender_type': 'staff',
          'sender_display_name': 'Mara',
          'content': 'It is back on your card.',
        },
      ],
      ...extra,
    },
  };

Future<PageHarness> openTicket(WidgetTester tester, FakeApi api) =>
    pumpPage(tester, () => const TicketPage(id: id), api: api);

void main() {
  setUp(
    () => SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty(),
  );

  testWidgets('a notice sits at the top, though the request will not load', (
    tester,
  ) async {
    final page = await pumpPage(
      tester,
      () => const TicketPage(id: 'gone', notice: 'Sent. We’ll reply here.'),
      api: withTicket({}),
    );
    expect(find.text('Sent. We’ll reply here.'), findsOneWidget);
    expect(find.text('Start again'), findsOneWidget);
    await page.finish(tester);
  });

  testWidgets('the subject, its state chip, and its messages with names', (
    tester,
  ) async {
    final page = await openTicket(tester, withTicket({}));
    expect(find.text('Virtual card refund'), findsOneWidget);
    expect(find.text('Reply · #9BBC55'), findsOneWidget);
    expect(find.text('Where is my refund?'), findsOneWidget);
    expect(find.text('Callie'), findsOneWidget);
    expect(find.text('Mara'), findsOneWidget);
    expect(find.text('How was the help?'), findsNothing);
    expect(find.text('Reopen it'), findsNothing);
    await tester.tap(find.text('Continue the chat'));
    expect(page.went, [isA<ConversationPlace>()]);
    await page.finish(tester);
  });

  testWidgets(
    'Continue the chat sits at the bottom, as Start a new chat does',
    (tester) async {
      final page = await openTicket(tester, withTicket({}));
      final button = find.widgetWithText(FilledButton, 'Continue the chat');
      expect(button, findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ListView),
          matching: find.text('Continue the chat'),
        ),
        findsNothing,
      );
      final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
      expect(tester.getRect(button).bottom, greaterThan(screen.height - 24));
      expect(tester.getRect(button).width, greaterThan(screen.width - 40));
      await page.finish(tester);
    },
  );

  testWidgets('no Continue the chat for a ticket that failed to load', (
    tester,
  ) async {
    final page = await openTicket(tester, FakeApi());
    expect(find.text('Something went wrong here.'), findsOneWidget);
    expect(find.text('Continue the chat'), findsNothing);
    await page.finish(tester);
  });

  testWidgets('the rating only when asked: Good or Bad, a comment, then Send', (
    tester,
  ) async {
    final page = await openTicket(
      tester,
      withTicket({
        'status': 'resolved',
        'satisfaction': {
          'requested_at': '2026-11-05T10:00:00.000Z',
          'rating': null,
        },
      }),
    );
    expect(find.text('How was the help?'), findsOneWidget);
    expect(find.byType(SegmentedButton<String>), findsOneWidget);
    await tester.tap(find.text('Good'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Quick, thanks');
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    final (ticket, body) = page.api.rated.single;
    expect(ticket, id);
    expect(body, {'rating': 'good', 'comment': 'Quick, thanks'});
    expect(find.text('How was the help?'), findsNothing);
    await page.finish(tester);
  });

  testWidgets('Reopen it only when it can be reopened', (tester) async {
    final page = await openTicket(
      tester,
      withTicket({'status': 'resolved', 'reopenable': true}),
    );
    await tester.tap(find.text('Reopen it'));
    await tester.pumpAndSettle();
    expect(page.api.reopened, [id]);
    expect(find.text('Reopen it'), findsNothing);
    expect(find.text('Open · #9BBC55'), findsOneWidget);
    await page.finish(tester);
  });

  // App feedback, third round (spec §1): the request stays readable, and the rating.
  testWidgets('in Assistant only, a request has no chat button and no Reopen', (
    tester,
  ) async {
    final open = await openTicket(
      tester,
      withTicket({})..supportMode = 'assistant_only',
    );
    expect(find.text('It is back on your card.'), findsOneWidget);
    expect(find.text('Continue the chat'), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
    await open.finish(tester);

    final solved = await openTicket(
      tester,
      withTicket({
        'status': 'resolved',
        'reopenable': true,
        'satisfaction': {
          'requested_at': '2026-11-05T10:00:00.000Z',
          'rating': null,
        },
      })..supportMode = 'assistant_only',
    );
    expect(find.text('Reopen it'), findsNothing);
    expect(find.text('How was the help?'), findsOneWidget);
    await solved.finish(tester);

    final closed = await openTicket(
      tester,
      withTicket({'status': 'closed'})..supportMode = 'assistant_only',
    );
    expect(find.text('This chat was closed.'), findsOneWidget);
    expect(find.text('Start a new chat'), findsNothing);
    await closed.finish(tester);
  });

  // App feedback, third round (spec §3): one open chat at a time.
  testWidgets(
    'a closed request offers Continue your open chat while one is open',
    (tester) async {
      final page = await openTicket(
        tester,
        withTicket({'status': 'closed'})
          ..openChat = {
            'ticket_id': null,
            'last_activity_at': '2026-12-01T10:00:00.000Z',
          },
      );
      // The list's read tells of the open chat; the page follows it.
      await page.client.refreshTickets();
      await tester.pumpAndSettle();
      expect(find.text('Start a new chat'), findsNothing);
      await tester.tap(find.text('Continue your open chat'));
      expect(page.went, [
        isA<ConversationPlace>().having(
          (place) => place.fresh,
          'fresh',
          isFalse,
        ),
      ]);
      await page.finish(tester);
    },
  );

  // App feedback, third round (spec §2).
  testWidgets("a request's messages show day lines and times", (tester) async {
    final page = await openTicket(
      tester,
      withTicket({
        'messages': [
          {
            'id': 'm1',
            'sender_type': 'end_user',
            'content': 'Where is my refund?',
            'sent_at': phoneTime(1, 9, 0),
          },
          {
            'id': 'm3',
            'sender_type': 'staff',
            'sender_display_name': 'Mara',
            'content': 'It is back on your card.',
            'sent_at': phoneTime(0, 14, 5),
          },
        ],
      }),
    );
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('9:00 AM'), findsOneWidget);
    expect(find.text('2:05 PM'), findsOneWidget);
    await page.finish(tester);
  });

  testWidgets('a closed ticket shows the closed line, and Start a new chat', (
    tester,
  ) async {
    final page = await openTicket(tester, withTicket({'status': 'closed'}));
    expect(find.text('This chat was closed.'), findsOneWidget);
    expect(find.text('Continue the chat'), findsNothing);
    await tester.tap(find.text('Start a new chat'));
    expect(page.went, [
      isA<ConversationPlace>().having((place) => place.fresh, 'fresh', isTrue),
    ]);
    await page.finish(tester);
  });

  testWidgets('a merged ticket opens the ticket it was merged into', (
    tester,
  ) async {
    final api =
        withTicket({'merged_into': 'b00000000000b0b0b0', 'status': 'closed'})
          ..ticketsById['b00000000000b0b0b0'] = ticketJson(
            'b00000000000b0b0b0',
            subject: 'Refunds, all in one place',
          );
    final page = await openTicket(tester, api);
    expect(find.text('Refunds, all in one place'), findsOneWidget);
    expect(find.text('Virtual card refund'), findsNothing);
    await page.finish(tester);
  });
}
