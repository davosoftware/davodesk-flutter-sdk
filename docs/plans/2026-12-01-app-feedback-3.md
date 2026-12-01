# App feedback, third round (Flutter SDK) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The SDK side of the third round:
- unread comes from the API, and what the customer saw is sent to it, so a dot clears once and stays cleared;
- Assistant only keeps old requests readable and offers no chat or request;
- every message shows when it was sent;
- a customer with an open chat is offered "Continue your open chat".

**Architecture:**
- The models read `unread` and `open_chat`, and `DavoDeskApi` gains `markSeen`.
- The client shows `TicketSummary.unread`, overridden only by what it marked seen in this run (`shownUnread`). The device stops storing markers, after handing the old ones over once.
- A pure `when.dart` computes day lines and runs. The chat and request view models add a `DayItem` and a time on each run's last bubble, and the widgets format the time from the phone's 12/24-hour setting.
- Assistant only is read from `ChannelConfig.answersOnly` on every page that offered a way to the team. The chat stops on an `ASSISTANT_ONLY` refusal.

**Tech Stack:** Flutter 3.47 / Dart 3.13, `material_ui`, `flutter_test`.

**Spec:** `docs/specs/2026-12-01-app-feedback-3-design.md` (copied from davodesk-apps). Paths below are under `davodesk_flutter/`, and commands run there.

## Global Constraints

- No new dependencies and no new permissions; there is no `intl` package. The floor stays Flutter 3.47 / Dart 3.13. The domain imports no UI. Copy is in British English.
- It needs the API from 2026-12-01 (`unread`, `open_chat`, `POST /v1/tickets/me/seen`), so the API is deployed first. Against an older API, `unread` reads false and `openChat` null.
- Copy, verbatim from the spec:
  - "Continue your open chat"; "Chat isn't offered here." with a "Go to Help" button;
  - "Today", "Yesterday", "Mon 17 Nov", "Mon 17 Nov 2025"; list rows "17 Nov" or "17 Nov 2025".
- A run ends when the speaker changes, more than **5 minutes** pass, or the day changes. A chat on screen marks seen at most once every **3 seconds** per request, and the newest time wins.
- Commits are under the owner's identity, with no Co-Authored-By trailer.

## Review Focus

1. A customer who signs out and back in, or reinstalls, sees no dot on a request they already opened. Pinned in Task 2.
2. A list re-read that races a seen mark doesn't bring the dot back on a request just opened. Pinned in Task 2.
3. Messages at 23:58 and 00:03 get a day line between them, and each run ends before it. Pinned in Task 4.
4. A brand switched to Assistant only while the chat is open stops the chat without a retry loop, and shows the note with Go to Help. Pinned in Task 3.
5. "Continue your open chat" never starts a new chat: it lands in the open one. Pinned in Task 5.

---

### Task 1: The models and the API read `unread` and `open_chat`, and send `seen`

**Files:**
- Modify:
  - `lib/src/domain/models.dart`
  - `lib/src/data/services/api_service.dart`
  - `lib/src/client.dart`: `refreshTickets` takes `.tickets` from the new list, and nothing else yet.
  - `test/support/fake_api.dart`:
    - an `openChat` field, answered as `open_chat` on the list;
    - a `seenCalls` list of the bodies posted to `/v1/tickets/me/seen`;
    - `refuseNextSeen`.
- Test: `test/domain/models_test.dart`, `test/data/services/api_service_test.dart`

**Interfaces:**
- Produces:
  - `TicketSummary.unread` (`bool`, `json['unread'] == true`).
  - `class const OpenChat({final String? ticketId, final DateTime? lastActivityAt})`, with `OpenChat.fromJson`.
  - `class const TicketList({final List<TicketSummary> tickets = const [], final OpenChat? openChat})`.
  - `class const SeenMark(final String ticketId, final DateTime upTo)`. It is sent as `{ticket_id, up_to}`, with `upTo` in UTC ISO 8601.
  - `DavoDeskApi.tickets(String token) → Future<TicketList>`.
  - `DavoDeskApi.markSeen(String token, List<SeenMark> seen) → Future<void>`, a `POST /v1/tickets/me/seen` with `{seen: [...]}`.

- [ ] **Step 1: Failing tests:**
  - `test('a ticket reads unread, false when absent')`.
  - `test('the list reads open_chat, null when absent')`.
  - `test('markSeen posts the marks as the API reads them')`.
- [ ] **Step 2: Run** `flutter test test/domain/models_test.dart test/data/services/api_service_test.dart` and expect a FAIL: there is no such getter.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter test` and expect PASS. **Commit** `feat: the models read unread and open_chat, and the API sends seen`

### Task 2: Unread comes from the API, and what the customer saw is sent to it

**Files:**
- Modify:
  - `lib/src/data/repositories/seen_repository.dart`: replace `isUnread`, `unreadCount` and `SeenStore` with the two pieces in Interfaces.
  - `lib/src/client.dart`:
    - `isUnread` and `_recount` use `shownUnread` over `_seenUpTo` (`Map<String, DateTime>`, this run only).
    - `markSeen` marks at the summary's `updatedAt`.
    - `openTicket` marks the request, and the one it was merged into, at the target's `updatedAt`.
    - `markSeenAt` is throttled per request.
    - A successful mark raises `_seenUpTo` and recounts; a failed one changes nothing.
    - The hand-over runs once per client, after the first ticket read.
    - `logout` no longer touches device storage, and clears `_seenUpTo`.
- Test:
  - `test/data/repositories/seen_repository_test.dart`, rewritten. The device rule's tests move to the API's `customer-unread.spec.ts`. Ledger that as a Ruling.
  - `test/client_test.dart`
  - `test/ui/conversation_page_test.dart`

**Interfaces:**
- Consumes: Task 1's `TicketSummary.unread`, `SeenMark` and `DavoDeskApi.markSeen`.
- Produces:
  - `bool shownUnread(TicketSummary t, Map<String, DateTime> seenUpTo)`. It is `t.unread`, unless `seenUpTo[t.id]` is set and `t.updatedAt` is not after it.
  - `class LegacyMarkers`:
    - `Future<Map<String, DateTime>> read(String channelId, String? subject)` reads the key `davodesk.seen.<channelId>.<subject, or unknown>`;
    - `Future<void> forgetAll()` removes every key starting with `davodesk.seen.`.
  - The hand-over sends the newest 100 markers in one `markSeen`, then calls `forgetAll()`. When the call fails, it keeps them for the next run.

- [ ] **Step 1: Failing tests:**
  - In `client_test.dart`:
    - `test('unread comes from the API, and a sign-out keeps it')` (Review Focus 1). The API says `unread: false` after a seen mark. A logout followed by a new session still shows 0.
    - `test('a re-read that races a mark keeps the request read')` (Review Focus 2). The fake answers `unread: true` once more after the mark, with the same `updated_at`.
    - `test('a request updated after the mark shows the API again')`.
    - `test('hands the stored markers over once, then forgets every stored marker')`.
    - `test('keeps the markers when the hand-over fails')`.
    - `test('a failed mark keeps the dot')`.
  - `client_test.dart`'s existing tests change, each with a Ruling. "Unread follows refreshTickets and markSeen", "opening a merged ticket follows it, and marks both seen", and the logout test now assert `api.seenCalls` and the API's flag instead of stored keys.
  - In `conversation_page_test.dart`:
    - the round-2 tests "a reply read in the open chat leaves no unread" and "the chat marks its request read at the server's time" assert the seen call with `upTo` equal to the message's `sent_at`, with a Ruling;
    - new: `testWidgets('a chat on screen marks seen at most once every 3 seconds, the newest time last')`.
- [ ] **Step 2: Run** `flutter test test/client_test.dart test/data/repositories/seen_repository_test.dart test/ui/conversation_page_test.dart` and expect FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter test` and `flutter analyze`, and expect PASS: no timer is left pending at the end of a test. **Commit** `feat: unread comes from the API, and what the customer saw is sent to it`

### Task 3: Assistant only: old requests readable, no chat and no request

**Files:**
- Modify:
  - `lib/src/client.dart`: `start` in Assistant only reads the requests but opens no socket. `refreshTickets` loses its early return.
  - `lib/src/davodesk.dart`: `show(page: DavoDeskPage.contact)` opens `HelpPage` when `config.answersOnly`.
  - `lib/src/ui/features/messages/messages_view_model.dart` and `messages_page.dart`: no pinned button in Assistant only. The empty state keeps its words.
  - `lib/src/ui/features/ticket/ticket_view_model.dart` and `ticket_page.dart`: in Assistant only there is no chat button and no Reopen. The rating stays.
  - `lib/src/data/repositories/chat_repository.dart`: a `chat_error` with code `ASSISTANT_ONLY` sets `_stopped` before it is emitted, so the disconnect after it doesn't reconnect.
  - `lib/src/domain/conversation.dart`: `ChatErrorEvent(code: 'ASSISTANT_ONLY')` ends the chat with `ended: 'assistant_only'`.
  - `lib/src/ui/features/conversation/conversation_view_model.dart` and `conversation_page.dart`: `notOffered` shows "Chat isn't offered here." and a **Go to Help** button that goes to `HelpPlace`, in place of the composer.
- Test:
  - `test/client_test.dart`: the existing "an answers-only brand opens no socket and reads no tickets" becomes "an answers-only brand opens no socket, and reads the requests", with a Ruling (spec §1: old requests stay readable).
  - `test/davodesk_test.dart`
  - `test/ui/messages_page_test.dart`
  - `test/ui/ticket_page_test.dart`
  - `test/data/repositories/chat_repository_test.dart`
  - `test/ui/conversation_page_test.dart`

- [ ] **Step 1: Failing tests:**
  - `testWidgets('in Assistant only, show(contact) opens Help')`.
  - `testWidgets('in Assistant only, the Chats page lists old requests with no Start a new chat')`.
  - `testWidgets('in Assistant only, a request has no chat button and no Reopen')`.
  - `test('an ASSISTANT_ONLY refusal stops reconnecting')` (Review Focus 4): after `trigger('chat_error', {code: 'ASSISTANT_ONLY'})` and a server disconnect, no new socket opens.
  - `testWidgets("a refused chat says chat isn't offered, with Go to Help")`.
- [ ] **Step 2: Run** those files and expect FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter test` and `flutter analyze`, and expect PASS. **Commit** `feat: Assistant only keeps old requests readable and offers no chat`

### Task 4: Times on messages and rows

**Files:**
- Create:
  - `lib/src/ui/when.dart`
  - `test/ui/when_test.dart`
- Modify:
  - `conversation_view_model.dart`:
    - add `final class const DayItem(final String label) extends ChatItem`;
    - `BubbleItem.time` is a `DateTime?`, set only on a run's last message;
    - `bubbleOf` gains `DateTime? time`;
    - the items put a `DayItem` before each day's first message.
  - `conversation_page.dart`: draws a `DayItem` as a small centred label.
  - `lib/src/ui/widgets/message_bubble.dart`: under a bubble with `time`, `timeLabel` on the bubble's side, small and in `ink3`. On the customer's own message it shares the status line: "Sending…" and "Not sent" stay as they are, and a sent message shows the time.
  - `ticket_view_model.dart`: `TicketState.items` becomes `List<ChatItem>`, with day lines and times. `ticket_page.dart` draws them.
  - `messages_view_model.dart`: `MessageRow.day` becomes `MessageRow.when` (`DateTime?`, from `updatedAt`). `messages_page.dart` writes `rowWhen(context, row.when, DateTime.now())`.
- Test:
  - `test/ui/when_test.dart`
  - `test/ui/conversation_page_test.dart`
  - `test/ui/ticket_page_test.dart`
  - `test/ui/messages_page_test.dart`

**Interfaces:**
- Produces, in `when.dart`:
  - `String dayLabel(DateTime at, DateTime now)`: by local date, "Today", "Yesterday", "Mon 17 Nov", or "Mon 17 Nov 2025" in another year.
  - `String timeLabel(BuildContext context, DateTime at)`: `MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(at.toLocal()), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))`.
  - `String rowWhen(BuildContext context, DateTime at, DateTime now)`: today's `timeLabel`, "Yesterday", "17 Nov", or "17 Nov 2025".
  - `List<bool> dayStarts(List<ChatMessage> messages)` and `List<bool> runEnds(List<ChatMessage> messages)`. A speaker is `senderType` plus `senderDisplayName`. A message with no `sentAt` neither starts a day nor ends a run by time.

- [ ] **Step 1: Failing tests.** Build times from local parts, such as `DateTime(2026, 12, 1, 14, 5)`.
  - `test('names the day: Today, Yesterday, a weekday date, and the year when it differs')`.
  - `test('a run ends on a new speaker, a pause over 5 minutes, or a new day')` (Review Focus 3): 23:58 and 00:03 from one speaker are two runs.
  - `testWidgets("the time follows the phone's 24-hour setting")`: under `MediaQuery(alwaysUse24HourFormat: true)` it reads "14:05", and under `false` it reads "2:05 PM".
  - `testWidgets('the chat shows a day line, and a time under each run')`. Two quick messages share one time.
  - `testWidgets("a request's messages show day lines and times")`.
  - `testWidgets('a row from yesterday says Yesterday, and one from today its time')`.
- [ ] **Step 2: Run** `flutter test test/ui/when_test.dart test/ui/conversation_page_test.dart test/ui/ticket_page_test.dart test/ui/messages_page_test.dart` and expect FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter test` and `flutter analyze`, and expect PASS. **Commit** `feat: times on messages, day lines, and times on list rows`

### Task 5: "Continue your open chat"

**Files:**
- Modify:
  - `lib/src/client.dart`: `refreshTickets` keeps `open_chat` in a `ValueNotifier`, and `logout` clears it.
  - `messages_view_model.dart` and `messages_page.dart`: with an open chat, the pinned button reads "Continue your open chat" and goes to `ConversationPlace()`. Without one it reads "Start a new chat" and goes to `ConversationPlace(fresh: true)`.
  - `ticket_view_model.dart` and `ticket_page.dart`: a closed request's button follows the same rule. An open request keeps "Continue the chat".
- Test: `test/ui/messages_page_test.dart`, `test/ui/ticket_page_test.dart`, `test/client_test.dart`

**Interfaces:**
- Consumes: Task 1's `TicketList.openChat`.
- Produces: `DavoDeskClient.openChat` (`ValueListenable<OpenChat?>`).

- [ ] **Step 1: Failing tests:**
  - `test('refreshTickets keeps the open chat, and logout forgets it')`.
  - `testWidgets('with an open chat, the Chats button says Continue your open chat and opens it without starting anew')` (Review Focus 5): no fresh chat, and no new socket beyond the one that is open.
  - `testWidgets('without one, Start a new chat starts a fresh chat')`.
  - `testWidgets('a closed request offers Continue your open chat while one is open')`.
- [ ] **Step 2: Run** them and expect FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter test` and `flutter analyze`, and expect PASS. **Commit** `feat: Continue your open chat`

### Task 6: README and CHANGELOG

- [ ] **README:**
  - "Show the unread count": unread is kept on the server, so a sign-out, a reinstall or a second phone keeps it. It needs the API from 2026-12-01.
  - Assistant only: what the customer gets (Help and old requests, read-only), and `ASSISTANT_ONLY`.
  - What the chat does on its own: times, day lines, and "Continue your open chat".
- [ ] **CHANGELOG:** a 2026-12-01 entry that says it needs the API from 2026-12-01. **Commit** `docs: unread on the server, Assistant only, times and the open chat`

### Task 7: Prove it on the owner's device

- [ ] **On the device the owner connects (never the emulator: the owner's word, 2026-11-23),** and only when the owner says to run it, against a local API with davodesk-apps' plan merged. Check:
  - day lines and times, with the phone's 24-hour setting on and off;
  - "Continue your open chat" from the Chats list and from a closed request;
  - a dot that clears on opening and stays cleared after sign-out and sign-in;
  - Assistant only: the Chats page with no button, Contact opening Help, a request read-only, and the note when the brand switches while the chat is open.

  Screenshots go into a fresh `screens-app-feedback-3`.
