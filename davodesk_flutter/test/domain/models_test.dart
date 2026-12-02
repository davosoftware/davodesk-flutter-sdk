import 'package:davodesk_flutter/davodesk_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

// Chat look spec: the API says which bot messages the AI wrote, and a channel's corners.
void main() {
  Map<String, Object?> bot([Map<String, Object?> extra = const {}]) => {
    'id': 'm1',
    'sender_type': 'bot',
    'content': 'Hi Chidi, how can we help today?',
    ...extra,
  };

  test('reads whether the AI wrote a message', () {
    expect(ChatMessage.fromJson(bot({'ai_written': true})).aiWritten, isTrue);
    expect(ChatMessage.fromJson(bot({'ai_written': false})).aiWritten, isFalse);
    // An API from before the field: no ✦ rather than a guess.
    expect(ChatMessage.fromJson(bot()).aiWritten, isNull);
  });

  test("reads the client id that comes back on the customer's own message", () {
    final mine = {
      'id': 'm2',
      'sender_type': 'end_user',
      'content': 'Hi',
      'client_id': 'c-1',
    };
    expect(ChatMessage.fromJson(mine).clientId, 'c-1');
    expect(ChatMessage.fromJson(bot()).clientId, isNull);
  });

  test('reads the channel’s corners', () {
    ChannelLook look(Object? corners) =>
        ChannelLook.fromJson({'accent_color': '#0e9384', 'corners': ?corners});
    expect(look('square').corners, DavoDeskCorners.square);
    expect(look('rounded').corners, DavoDeskCorners.rounded);
    expect(look(null).corners, isNull);
    expect(look('round').corners, isNull);
  });

  // App feedback, third round (spec §3 and §4): unread kept on the server, and the open chat.
  test('a ticket reads unread, false when absent', () {
    final ticket = {'id': 't1', 'subject': 'My card', 'status': 'open'};
    expect(TicketSummary.fromJson({...ticket, 'unread': true}).unread, isTrue);
    expect(TicketSummary.fromJson(ticket).unread, isFalse);
  });

  test('the list reads open_chat, null when absent', () {
    final list = TicketList.fromJson({
      'tickets': [
        {'id': 't1', 'subject': 'My card', 'status': 'open'},
      ],
      'open_chat': {
        'ticket_id': null,
        'last_activity_at': '2026-12-01T09:00:00.000Z',
      },
    });
    expect(list.tickets.single.id, 't1');
    expect(list.openChat, isNotNull);
    expect(list.openChat!.ticketId, isNull);
    expect(list.openChat!.lastActivityAt, DateTime.utc(2026, 12, 1, 9));
    expect(TicketList.fromJson({'tickets': <Object?>[]}).openChat, isNull);
  });

  // App feedback, second round (spec §4 and §6): unread reads the last message's time,
  // and a request carries the app's own id for what it is about.
  test("a ticket reads its last message time and the app's external id", () {
    final json = {
      'id': '6a0000000000009bbc55',
      'subject': 'Report an issue',
      'status': 'open',
      'external_id': 'tx:VP-8291',
      'last_message': {
        'sender_type': 'staff',
        'preview': 'We are looking into it.',
        'sent_at': '2026-11-23T10:15:00.000Z',
      },
    };
    final summary = TicketSummary.fromJson(json);
    expect(summary.lastMessage?.sentAt, DateTime.utc(2026, 11, 23, 10, 15));
    expect(summary.externalId, 'tx:VP-8291');
    expect(CustomerTicket.fromJson(json).externalId, 'tx:VP-8291');

    final without = TicketSummary.fromJson({
      'id': 't1',
      'subject': 'My card',
      'status': 'open',
      'last_message': {'sender_type': 'staff', 'preview': 'Hello'},
    });
    expect(without.lastMessage?.sentAt, isNull);
    expect(without.externalId, isNull);
    expect(CustomerTicket.fromJson({'id': 't1'}).externalId, isNull);
  });
}
