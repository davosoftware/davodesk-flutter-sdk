# App feedback after the third live test: design

**Date:** 2026-12-01. **Source:** the Davochain app developer's third round (2026-11-25), on
`davodesk_flutter` at `0ffe850`, and the Zendesk study,
`docs/research/2026-12-01-zendesk-sdk-and-widget-comparison.md`. **Repos:** `davodesk-apps` (API,
DavoDesk, widget) and `davodesk-flutter-sdk`.

**The owner's decisions (2026-12-01):**
- Perfect what we have before building anything new. This round fixes and finishes; it adds no
  new kind of feature.
- One open chat per customer stays. A customer who has one is offered "Continue your open chat",
  never "Start a new chat" (choice A).
- The unread badge stays. Read receipts ("Seen") wait.

Everything else is marked *(my call)*. The owner approves or corrects it with this document.

## Why

The developer found five things:
- DavoDesk AI never answered.
- Assistant only still let the customer reach the team, though DavoDesk says it can't.
- Messages showed no times.
- "Start a new chat" opened the chat already open.
- A dot stayed on a closed request they had opened twice.

Each makes a label or a signal untrue. An integrator who finds one untrue stops trusting the rest.

## What was found (verified in code)

| # | What the developer saw | Cause | Where it's handled |
|---|---|---|---|
| 1 | DavoDesk AI never answers in the app | The platform has no Gemini key, so article search can't run, and the chat gets the can't-run wording. Classifying and suggested replies don't need search, which is why they kept working | No code: the owner's steps below |
| 2 | Assistant only still opens a chat, and made ticket #799415 | The API never checks the mode when a customer opens a chat or raises a request. The SDK's Home hides both, but the Chats page, the contact form and a request page still lead to them | §1 |
| 3 | No times on messages | Neither the SDK nor the widget shows `sent_at`, though every message carries it | §2 |
| 4 | "Start a new chat" opens the open chat | By design the API keeps one open chat per customer, and "start" reconnects to it. The label is what's wrong | §3 |
| 5 | The dot stuck on closed #8DEE9D | What the customer has seen is kept only on the phone. The SDK's `logout()` wipes it on purpose, a reinstall or a second phone starts empty, and the phone's storage can fail silently. A request whose rating was never answered then lights up again | §4 |

## Goals

1. In Assistant only, nothing a customer does opens a chat or reaches the team. Old requests
   stay readable in the app. API, SDK, DavoDesk.
2. Every message shows when it was sent: a line for each day, and a time under each run of
   messages. List rows show the time or the day. SDK and widget.
3. A customer with an open chat is offered "Continue your open chat", not "Start a new chat". API,
   SDK, widget.
4. What a customer has seen is kept on our servers. A dot clears once and stays cleared across
   sign-outs, reinstalls and phones. API, SDK, widget.

## Non-goals

- An AI-only chat in the app or the widget: DavoDesk AI with no team behind it, as Zendesk
  offers. It is a new feature, so it waits until this round is done.
- An AI answer in Help.
- Read receipts, for the customer or the team.
- More than one open chat per customer.
- Live ticket events over the chat connection.
- A DavoDesk warning when the platform's article search is off. The cause was a one-time platform
  step, and the Platform console already flags it.

## Anti-goals (a failure even if everything else works)

- Any path that opens a chat or makes a ticket for an Assistant only brand: a connection, a raise,
  a reopen, a hand-off or a finished intake.
- A dot that comes back for something the customer has already opened.
- A reply that lands while the customer is reading being counted as seen.
- Reading a request moving it in the list: marking it seen must not change `updated_at`.
- An app on SDK `0ffe850`, or a page running today's widget, breaking against the new API.

## Before any code: the live AI (the owner)

1. Platform console → **DavoDesk AI**: add the Gemini key. The page's "Knowledge-base search is
   unavailable" warning goes away.
2. DavoDesk → Knowledge → "…" → **Index the published articles again**. Articles published while
   search couldn't run were never indexed.
3. The developer switches the brand back to AI triage and asks "How do I withdraw naira to my bank"
   again.

## Design

### 1. Assistant only closes the chat and requests (API, SDK, widget, DavoDesk)

**The rule:** in Assistant only, the customer gets Help and nothing that reaches the team.
DavoDesk already promises this: "there are no tickets and no chat".

**API.** Every path that opens a chat or makes or reopens a ticket refuses for a brand in
Assistant only. It reads the brand's mode now, not the mode a chat was opened with:
- a customer's chat connection, before any chat is opened or resumed. A chat left open from
  before the switch isn't resumed;
- raising a request, `POST /v1/tickets/me`, including one that would join an open request;
- reopening a request DavoDesk AI resolved, `POST /v1/tickets/me/:ticketId/reopen`;
- the two chat paths that make a ticket, a hand-off (`createFromChatHandoff`) and a finished intake
  (`createFromIntake`), for a chat that was live during the switch. With the raise, these are
  all three of the places tickets are created.

The refusal is a `403` with the code **`ASSISTANT_ONLY`**, as the assistant endpoint's own refusal
is a `403` with `ASSISTANT_NOT_ENABLED`. On the chat it arrives through the connection's existing
refusal path, with the same code.

*(my call)* Switching a brand to Assistant only also cuts its customers' live chats, through the
brand room that suspension already uses. They reconnect and are refused.

Still allowed: reading the customer's requests, reading one request, and answering a rating
request.

**SDK.**
- It reads the customer's requests in Assistant only too (today it stops). Old requests stay
  readable, and the badge still counts news on them.
- No path offers a chat or a request:
  - the Chats page has no "Start a new chat";
  - `DavoDesk.show(page: DavoDeskPage.contact)` opens Help, as `DavoDesk.ask` already does;
  - a request page has no chat button and no Reopen;
  - `DavoDesk.raiseTicket` already throws `DavoDeskNoRequests`.
- A chat refused with `ASSISTANT_ONLY` (the brand switched while support was open) stops
  retrying. It shows "Chat isn't offered here." with a **Go to Help** button.
- Home is unchanged: in Assistant only it already shows Help only.

**Widget.** What it shows is unchanged: in Assistant only it already shows Home and Help and never
connects the chat. A refusal with `ASSISTANT_ONLY` (the brand switched while the widget was open)
stops its retries and shows "Chat isn't offered here."

**DavoDesk.** The Assistant only summary adds: "Requests already open stay with your team.
Customers can't reply to them."

### 2. Times on messages (SDK, widget)

Where: a chat and a request's messages in the SDK; the conversation and request views in the
widget; the rows of both lists.

- **A line for each day**, above that day's first message: "Today", "Yesterday", or the date as
  "Mon 17 Nov". The year is added when it isn't this year: "Mon 17 Nov 2025".
- **A time under each run.** A run ends when the speaker changes, or when more than 5 minutes pass
  before the next message *(my call)*. The time sits under the run's last message, small and
  muted. Under the customer's own message it shares the line with the status: "Sending…" and "Not
  sent" stay as they are, and a sent message shows its time.
- **12 or 24 hours, as the device is set.** The SDK follows the phone's setting
  (`MediaQuery.alwaysUse24HourFormatOf`, formatted with `MaterialLocalizations.formatTimeOfDay`).
  The widget follows the browser's locale.
- **List rows:** a message from today shows its time, one from yesterday "Yesterday", an older one
  "17 Nov", or "17 Nov 2025" in another year.
- Times are the server's `sent_at`, shown in the device's time zone. A message still on its way
  has no time yet.
- No new dependency: the SDK has no `intl` package and doesn't need one.

### 3. "Continue your open chat" (API, SDK, widget)

- **The rule (the owner's choice A).** A customer has at most one open chat. While they have one,
  no button offers "Start a new chat". It says **"Continue your open chat"** and opens that chat.
  The widget says **"Continue your open conversation"**.
- **Where:** the Chats list's pinned button, and the button on a closed request. The chat page's own
  "Start a new chat", shown when that chat ends, is already true: the next chat is a new one.
- **An open chat** is the customer's chat that hasn't ended and in which they have sent at least one
  message *(my call)*. A tapped option counts: the API stores it as the customer's message. A chat
  opened and never used isn't one (Home connects one). "Start a new chat" lands in it, and to the
  customer it is new.
- **How the app knows.** The customer's list, `GET /v1/tickets/me`, gains **`open_chat`** beside
  `tickets`: `null`, or `{ ticket_id, last_activity_at }`. `ticket_id` is `null` while the chat
  hasn't reached the team. The SDK and the widget read it with the list: on opening, every 30
  seconds while support is open, and on `DavoDesk.refresh()`.

### 4. Unread kept on our servers (API, SDK, widget)

- **The rule doesn't change** (round 2, §4). A request has news when, since the customer last looked
  at it (since it was raised, if never opened), either:
  - a message from the team, DavoDesk AI or an automation arrived; or
  - a rating was asked and not given yet.
- **What changes:** "last looked" is kept on the request, on our servers. It survives a sign-out, a
  reinstall and a second phone. The SDK and the widget stop keeping it themselves.

**API.**
- A request keeps **`end_user_seen_at`**, with no schema default: absent means never opened. Writing
  it never changes `updated_at`. Reading isn't an update, and the app's list is sorted by
  `updated_at`.
- Each request in the customer's list carries **`unread: true | false`** by the rule, and so does a
  request read on its own.
- **`POST /v1/tickets/me/seen`** takes `{ seen: [{ ticket_id, up_to }] }`, 1 to 100 items, and
  answers `204`:
  - each item moves that request's mark forward to `up_to`, never back, and never past the
    server's current time;
  - a request that isn't the customer's is skipped without an error, so the route reveals nothing
    about other people's requests.
- `up_to` is how far the customer saw:
  - the `updated_at` the app read when the customer opened the request; or
  - while a chat is on screen, its newest message's `sent_at`.

  A reply that lands between the read and the mark therefore stays news.

**SDK and widget.**
- Dots and the count come from `unread`. `DavoDesk.unread` and its event don't change for the app.
- Opening a request sends `seen`. A merged request marks itself and the request it went into, as
  today. A chat on screen sends `seen` as its newest message changes, no more than every few seconds
  *(my call)*.
- They stop storing markers. On the first run of the new version, the markers already stored are
  sent in one `seen` call, then deleted *(my call)*.
- Accepted, once *(my call)*: a customer with no stored markers (they signed out, or changed phones)
  sees a dot on old requests that ended with the team's message or an unanswered rating. Opening
  each clears it for good.

## Approaches

| Question | Picked | Considered and set aside |
|---|---|---|
| Assistant only | Close the chat and requests everywhere, so the mode does what DavoDesk says | An AI-only chat in the app, like Zendesk's AI agent with no hand-off: a new feature, after this round |
| One customer, two chats | One open chat and an honest button (the owner's A) | A new chat while one waits: one person's case splits across two queues |
| Where "seen" lives | On our servers, beside the request | On the phone, with its gaps closed. Keeping it through a sign-out still leaves reinstalls, second phones and silent storage failures. Zendesk keeps read state on its servers too |
| Times | A line per day and a time per run, as Zendesk's SDKs do | A time on every message: noisy in a long run. Times on a long press: hidden, and the developer asked to see them |

## Compatibility and order

- Everything in the API is additive: the new fields `unread`, `open_chat` and `end_user_seen_at`,
  one route, and refusals that only an Assistant only brand meets. SDK `0ffe850` and today's widget
  ignore the new fields and keep their own markers until they update.
- An Assistant only brand on SDK `0ffe850`: its chat paths now meet the refusal, and the old SDK
  shows its couldn't-connect state. That is the intended outcome, with less polish.
- Deploy the **API first**, then the widget and DavoDesk, then release the SDK. It needs the new
  fields and route.
- The SDK runs on the owner's phone before it is pushed, unless the owner skips that again.

## Docs and answers

- `HOST_APP_INTEGRATION.md`: Assistant only's refusals and `ASSISTANT_ONLY`; `unread`, `open_chat`
  and `POST /v1/tickets/me/seen`; the §0 recent-changes entry.
- The SDK's README and CHANGELOG: times, the button, Assistant only, and unread kept on the server.
- A reply to the developer that covers:
  - point 1: the cause, the platform fix, and a retest in AI triage;
  - point 2: in Assistant only, DavoDesk AI answers through the app's backend, by
    `POST /v1/assistant/ask` with an org API key scoped `assistant:ask`, in the app's own screen.
    The SDK gives Help and the customer's old requests. For AI answers inside the SDK with the
    team behind them, use AI triage. The chat and request paths close in the next release;
  - points 3 to 5: what is coming, and point 5's cause. Ask whether they signed out between the two
    openings; if they didn't, tell us.

## Left to the builder

- The socket refusal's event, and how each client reads it.
- How `seen` is throttled while a chat is on screen.
- The exact look of the day line and the time, within the rules above.
- How the SDK and the widget find the markers they stored, for the hand-over.
- Test names.
