# App feedback, second round (Flutter SDK) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The SDK side of the second round:
- the header says the team will reply while a chat waits for it;
- unread counts only new replies and rating requests, and a watched chat counts as read;
- `DavoDesk.refresh()`, and re-reads every 30 seconds while support is open;
- a public `DavoDesk.raiseTicket` with `externalId` that opens the request.

**Architecture:**
- The models gain `sent_at` and `external_id`.
- The seen store's rule moves from `updated_at` to the last message and the rating request. The chat's view model marks its request read at each newest message's server time.
- `_Support` in `davodesk.dart` owns `refresh()`, the 30-second timer and `raiseTicket`. The request page's banner copy moves into `words.dart`, so the contact form and `raiseTicket` share it.

**Tech Stack:** Flutter 3.47 / Dart 3.13, `material_ui`, `flutter_test`.

**Spec:** `docs/specs/2026-11-23-app-feedback-2-design.md` (copied from davodesk-apps).

## Global Constraints

- No new dependencies and no new permissions.
- The floor stays Flutter 3.47 / Dart 3.13. The domain imports no UI. Copy is in British English, like the rest of the SDK.
- Old APIs:
  - `external_id` is sent only when the app passes one. An API from before this change refuses it with a `400`, so the API is deployed first.
  - `last_message.sent_at` is already sent by today's API.
- Copy, verbatim from the spec:
  - "The team will reply here", plus " · #9BBC55" once there is a request.
  - The request page's banner is the contact form's: "Added to your open request #…" or "Sent. We’ll reply here."
- Commits are under the owner's identity, with no Co-Authored-By trailer.

## Review Focus

1. A request the customer raised whose last message is theirs is never unread, whatever the team later changes on it. Pinned in Task 2.
2. A live chat where the team replies while the customer watches leaves no unread once the chat closes. Pinned in Task 3.
3. A phone whose clock runs behind marks a watched chat read at the server's time, so a reply sent a moment later still counts. Pinned in Task 3.
4. The 30-second re-reads stop when support closes, and while the app is in the background. Pinned in Task 5.
5. `DavoDesk.raiseTicket` from a page that is gone by the time the raise ends still raises and returns. It opens nothing and throws nothing. Pinned in Task 6.

---

### Task 1: The models read `sent_at` and `external_id`

**Files:**
- Modify: `lib/src/domain/models.dart`
  - `LastMessage.sentAt` (`DateTime?`, from `sent_at`).
  - `TicketSummary.externalId` and `CustomerTicket.externalId` (`String?`, from `external_id`).
- Test: `test/domain/models_test.dart`

**Interfaces:**
- Produces: `LastMessage.sentAt`, `TicketSummary.externalId`, `CustomerTicket.externalId`.

- [ ] **Step 1: Failing test** `test('a ticket reads its last message time and the app's external id')`.
  - With `sent_at` and `external_id: 'tx:VP-8291'`, both are read.
  - Without them, both are null.
- [ ] **Step 2: Run** `flutter test test/domain/models_test.dart` and expect a FAIL: there is no such getter.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the test again and expect PASS. **Commit** `feat: the models read the last message's time and the external id`

### Task 2: Unread counts new replies and rating requests only

**Files:**
- Modify: `lib/src/data/repositories/seen_repository.dart` (`isUnread`)
- Test: `test/data/repositories/seen_repository_test.dart`

**Interfaces:**
- Consumes: Task 1's `LastMessage.sentAt`.
- Produces: `isUnread(TicketSummary t, Map<String, String> seen)`. The time to compare against is `seen[t.id]`, else `t.createdAt`. A request is unread when:
  - `lastMessage.senderType` is not `endUser` and its `sentAt` is after that time; or
  - `satisfaction.requestedAt` is after that time and `satisfaction.rating` is null.

- [ ] **Step 1: Failing tests:**
  - `test('a reply from the team, DavoDesk AI or an automation since the customer looked is unread')`.
  - `test('a status change or the customer's own message is not')` (Review Focus 1). `updatedAt` is later, and the last message is the customer's, or older than the marker.
  - `test('a rating request counts until it is answered')`.
  - `test('never opened, it counts from when it was raised')`.

  The existing test "a ticket changed since it was seen is unread…" gets new `lastMessage` fixtures. Its expected list keeps its shape, and the change gets a Ruling.
- [ ] **Step 2: Run** `flutter test test/data/repositories/seen_repository_test.dart` and expect a FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** it and `test/client_test.dart`, and expect PASS. **Commit** `feat: unread counts new replies and rating requests only`

### Task 3: A watched chat counts as read

**Files:**
- Modify:
  - `lib/src/client.dart`: add `Future<void> markSeenAt(String ticketId, DateTime at)`. It moves the marker forward only, then recounts.
  - `lib/src/ui/features/conversation/conversation_view_model.dart`: on every change, while `chat.ticketId` is set and the newest message has a `sentAt`, it calls `markSeenAt(ticketId, newest.sentAt)`.
- Test: `test/ui/conversation_page_test.dart`

**Interfaces:**
- Consumes: Task 2's rule; `ChatMessage.sentAt`.
- Produces: `DavoDeskClient.markSeenAt(String ticketId, DateTime at)`.

- [ ] **Step 1: Failing tests:**
  - `testWidgets('a reply read in the open chat leaves no unread')` (Review Focus 2). The API lists `t1` with a staff `last_message` at T. The chat on `t1` shows that message, sent at T. `client.unread.value` is 0.
  - `testWidgets("the chat marks its request read at the server's time")` (Review Focus 3). The stored marker equals the newest message's `sent_at`, not the device clock.
- [ ] **Step 2: Run** `flutter test test/ui/conversation_page_test.dart --plain-name "read"` and expect a FAIL: the unread count is 1.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the whole page test file and expect PASS. **Commit** `feat: a chat the customer watches counts as read`

### Task 4: While a chat waits for the team, the header says so

**Files:**
- Modify: `lib/src/ui/features/conversation/conversation_view_model.dart` (`subtitle`)
- Test: `test/ui/conversation_page_test.dart`

- [ ] **Step 1: Failing test** `testWidgets('waiting for the team, the header says the team will reply')`. After `handoff` to `6a0000000000009bbc55` with nobody joined, the subtitle reads "The team will reply here · #9BBC55". In `bot` it still reads "The team can also help".
- [ ] **Step 2: Run** it and expect a FAIL.
- [ ] **Step 3: Implement.** For status `awaiting_human` with no person: `'The team will reply here$reference'`.
- [ ] **Step 4: Run** the page tests and expect PASS. **Commit** `feat: the chat's header says the team will reply`

### Task 5: `DavoDesk.refresh()`, and re-reads while support is open

**Files:**
- Modify: `lib/src/davodesk.dart`
  - Add `static Future<void> refresh()`.
  - In `_Support`, add `static const rereadEvery = Duration(seconds: 30)` and a `Timer? _rereads`.
  - The timer starts when the first route opens and is cancelled when the last one closes. A tick does nothing unless `WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed`.
- Test: `test/davodesk_test.dart`

**Interfaces:**
- Produces: `DavoDesk.refresh()`. It completes after the read, and it completes normally when the read fails. The failure reaches `DavoDesk.events` as today.

- [ ] **Step 1: Failing tests:**
  - `testWidgets('refresh reads the requests again and updates unread')`.
  - `testWidgets('while support is open, the requests are read again every 30 seconds, and not after it closes')` (Review Focus 4). `api.ticketReads` grows by one per `tester.pump(Duration(seconds: 30))`, stops growing after `popUntil(first)`, and doesn't grow while the lifecycle is `paused`.
- [ ] **Step 2: Run** `flutter test test/davodesk_test.dart --plain-name "requests"` and expect a FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `test/davodesk_test.dart` and expect PASS: no timer is left pending at the end of a test. **Commit** `feat: DavoDesk.refresh(), and re-reads while support is open`

### Task 6: `DavoDesk.raiseTicket`, with the app's external id

**Files:**
- Modify:
  - `lib/src/client.dart`:
    - `raiseTicket` gains `String? externalId`. It sends `external_id` only when the trimmed value isn't empty.
    - Add a public `class DavoDeskNoRequests implements Exception`.
  - `lib/src/ui/words.dart`: add `String raisedNotice(RaisedTicket raised)`. It returns "Added to your open request #…" or "Sent. We’ll reply here.", moved here from `contact_page.dart`.
  - `lib/src/ui/features/contact/contact_page.dart`: uses `raisedNotice`.
  - `lib/src/davodesk.dart`: add `static Future<RaisedTicket> raiseTicket(BuildContext context, {required String subject, required String message, String? subjectKey, String? externalId})`. It does three things:
    - It throws `DavoDeskNoRequests` when `config.answersOnly`.
    - It raises, then announces on `events` as the contact form does.
    - It opens `TicketPage(id, notice: raisedNotice(raised))` if `context.mounted`.
- Test: `test/client_test.dart`, `test/davodesk_test.dart`

**Interfaces:**
- Produces: `DavoDesk.raiseTicket(...)` → `Future<RaisedTicket>`; `DavoDeskClient.raiseTicket(..., String? externalId)`; `DavoDeskNoRequests`; `raisedNotice(RaisedTicket)`.

- [ ] **Step 1: Failing tests:**
  - In `client_test.dart`, `test('raiseTicket passes the external id on')`. The body has `external_id: 'tx:VP-8291'`, and a blank id sends none.
  - In `davodesk_test.dart`:
    - `testWidgets('raiseTicket raises, opens the request with its banner, and tells events')`. "Sent. We’ll reply here." shows, and then a resumed raise shows "Added to your open request #…". A `DavoDeskTicketRaised` event arrives.
    - `testWidgets('in Assistant only, raiseTicket refuses and opens nothing')`.
    - `testWidgets('a failed raise throws and opens nothing')`: with `api.refuseNextRaise = 422`, the call throws and no request page opens.
    - `testWidgets('a page gone before the raise ends still raises, and opens nothing')` (Review Focus 5).
- [ ] **Step 2: Run** them and expect a FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter test` and `flutter analyze` in `davodesk_flutter`, and expect PASS. **Commit** `feat: DavoDesk.raiseTicket opens the request, with the app's external id`

### Task 7: README and CHANGELOG

- [ ] **README:**
  - A new section, "Raising a request from your app": `DavoDesk.raiseTicket` with `subjectKey` and `externalId` and the join rule, with the Report-issue example.
  - "Show the unread count" gains the unread rule and `DavoDesk.refresh()`.
  - "What the chat does on its own" gains greetings and thanks, and the header while waiting.
- [ ] **CHANGELOG:** a 2026-11-23 entry that says it needs the API from 2026-11-23 for `externalId`. **Commit** `docs: raiseTicket, refresh and the unread rule`

### Task 8: Prove it on the owner's device

- [ ] **On the device the owner connects (never the emulator: the owner's word, 2026-11-23)**, run against a local API with davodesk-apps' plan merged. Check the greeting, the hand-off reply and header, unread after a close (none) and after a reply (one), `raiseTicket` with an external id twice (joined), and `refresh()`. Screenshots go into a fresh `screens-app-feedback-2`.
