# App feedback after the second live test: design

**Date:** 2026-11-23. **Source:** the Davochain app developer's second round, after they built on
`davodesk_flutter` at `aff583c`. **Repos:** `davodesk-apps` (API, DavoDesk, widget) and
`davodesk-flutter-sdk`.

**The owner's decision (2026-11-23):** the proposals were approved as one set:
- greetings and thanks are answered without DavoDesk AI;
- when a chat goes to the team, the bot's reply says so;
- the app's header says the team will reply;
- unread means a new reply or a rating request, in the SDK and the widget;
- `DavoDesk.refresh()`, plus a re-read every 30 seconds while support is open (no live ticket
  events);
- opening a request clears it, and viewing the list doesn't;
- a new `external_id` on raising a request, and a public `DavoDesk.raiseTicket` that opens the
  request;
- the widget also gets the SDK's 20-second "Not sent" rule.

`answers_enabled` and Assistant only get answers, not changes. Details settled while writing this
up are marked *(my call)*.

## Why

The developer's customer said "hi". The bot said it couldn't answer, and offered a ticket it had
already created. Their next "Hi" seemed to go nowhere, because the chat was waiting for the team
and nothing said so. Their badge counted requests the team had only closed. A report about one
transaction landed in an unrelated open chat. Each of these breaks the trust the first round built.

## Goals

1. A message that is only a greeting or thanks gets a friendly reply from the bot, with no ticket
   and no AI call. API.
2. When a chat goes to the team, the bot's reply says it has, in words that never sound like an
   outage. API.
3. While a chat waits for the team, the app's header says "The team will reply here · #8DEE9D".
   SDK.
4. A request counts as unread only for something new since the customer last opened it: a message
   from the team, DavoDesk AI or an automation, or a rating request. A chat the customer is
   watching counts as read. SDK and widget.
5. The count stays current: `DavoDesk.refresh()`, and a re-read every 30 seconds while a support
   screen is open. SDK.
6. A request can carry an **`external_id`**. A raise with one joins only the customer's open request
   with the same id, or starts a new one. The team sees it in DavoDesk. API, DavoDesk.
7. The app can raise a request itself and open it: **`DavoDesk.raiseTicket`**. SDK.
8. The widget gives up on a message after 20 seconds on a live connection, as the SDK does. Widget.

## Non-goals

- Live ticket events over the chat connection.
- Clearing unread when the chats list is viewed.
- A ticket-free AI chat in Assistant only.
- AI-written greetings, or greetings in languages other than English.
- Searching for or editing the external id in DavoDesk.
- Any change to guided intake (it stays structurally AI-free).

## Anti-goals (a failure even if everything else works)

- A real question that starts with a greeting ("hi, my card was declined") skips DavoDesk AI.
- A greeting or thanks creates a ticket.
- A customer-facing reply reveals which part of the platform failed.
- The customer's own message, a status change, an assignment or an internal note makes a request
  unread.
- An `external_id` lets a raise join another customer's request, or a request without that id.

## Before any code: the live AI (the owner)

"I'm unable to answer automatically right now" appears only when DavoDesk AI couldn't run. In
DavoDesk, Settings → Audit, the **Handed to a person** entry for that chat names the reason:

| Reason | What to fix |
|---|---|
| `retrieval_unavailable` | The Gemini key on the Platform console's **DavoDesk AI** page (search runs on it) |
| `ai_unavailable` | The chat model's key on the same page |
| `ai_budget_reached` | The organisation's hourly AI budget |
| `ai_disabled` | DavoDesk AI is switched off for the organisation or the brand |

Once it is fixed, run DavoDesk → Knowledge → "…" → **Index the published articles again**.
Articles published while search couldn't run were never indexed.

## Design

### 1. Greetings and thanks (API)

- **When:** typed text the bot would pass to DavoDesk AI. That covers a chat in status `bot`, and
  the FAQ (status `answers`), before the typed text would pass over it. It applies to signed-in
  customers and website visitors alike.
- **What counts:**
  - **A greeting:** every word is a greeting or a filler. Greetings: hi, hello, hey, hiya,
    greetings, morning, evening, good morning, good afternoon, good evening. Fillers: there, team,
    all, everyone, sir, ma, madam, and the words of the brand's name.
  - **Thanks:** thanks, thank you, thank u, thx, ty, cheers, many thanks, appreciated, alone or with
    "ok", "okay" or a filler.
  - Case, punctuation and emoji are ignored, and a message of more than six words is never small
    talk *(my call)*. Anything else goes on as today.
- **The reply** comes from the bot, is not marked as written by AI (no ✦), and has no sources.
  The wording and the first name are *(my call)*:
  - Greeting: "Hi Ada! What can I help you with today?", with the customer's first name when
    DavoDesk has it, else "Hi!". "Good morning", "Good afternoon" and "Good evening" are echoed.
  - Thanks: "You're welcome! Is there anything else I can help with?"
- **Nothing else happens:**
  - The chat stays where it was: no ticket, no handoff, no AI call, no search.
  - No visitor AI allowance is spent, and no typing dots show.
  - It works when DavoDesk AI is down or switched off.
  - In the FAQ, the reply carries the choices the FAQ's last reply offered, so the buttons stay
    *(my call)*. A pending "Did this solve it?" stays as it was.

### 2. What the bot says when a chat goes to the team (API)

- **Today:** the bot posts "I'm unable to answer automatically right now. I can create a support
  ticket…", or "I couldn't find an answer…", with the same offer. For a signed-in customer the
  API then hands the chat over at once, so the reply offers what has already happened.
- **New:** the API decides the next step first, then posts the reply.
- **The chat goes to the team at once** (what the ticket gate allows):
  - Nothing matched (no articles, no confident match, or the model found no answer in them): "I
    couldn't find an answer to that in our help articles, so I've passed your message to the team.
    They'll reply here."
  - DavoDesk AI couldn't run (every model failed, the budget is spent, it is switched off, or search
    is down): "I've passed your message to the team. They'll reply here."
- **A visitor who is asked for an email first:** the reply stays as today, because the email
  question follows it. A visitor who may not raise tickets is unchanged too.
- **Unchanged:**
  - The precise reason stays on the audit entry, as today.
  - The bot's other callers keep their wording: the staff test route, evaluation runs and
    Assistant only.

### 3. The app's header while waiting for the team (SDK)

- Status `awaiting_human` with nobody joined yet: the subtitle reads **"The team will reply
  here"**, plus " · #8DEE9D" once there is a request, as the widget's does. The title is unchanged.
- Today it reads "The team can also help".

### 4. What counts as unread (SDK, widget)

- **The rule.** A request is unread when, since the customer last opened it (since it was raised,
  if never opened), either:
  - its last message is from the team, DavoDesk AI or an automation, and was sent after that time;
    or
  - a rating was requested after that time and not given yet.
- **Where it reads.** Everything comes from the customer's list (`GET /v1/tickets/me`):
  - `last_message.sender_type` and `last_message.sent_at`;
  - `satisfaction.requested_at` and `satisfaction.rating`.

  No API change.
- **What never counts:** a status change (closed, solved, reopened), an assignment, an internal
  note, or the customer's own message.
- **Clearing it.**
  - Opening a request marks it read, as today. Viewing the list doesn't.
  - **New *(my call)*:** a request whose chat is on screen counts as read. When the chat screen opens, and as
    each message arrives, the request is marked read at the newest message's `sent_at`. That is the
    server's time, not the phone's. Today a live chat the customer watched still counts as unread
    afterwards, in the SDK and the widget alike.
- **The widget** gets the same rule in `apps/widget/src/frame/unread.ts`.

### 5. Keeping the count current (SDK)

- **`DavoDesk.refresh()`** reads the customer's requests again and updates `DavoDesk.unread`. The
  app calls it when its own requests page opens, or when a push arrives. It completes even when the
  read fails, and the failure is reported on `DavoDesk.events` as today.
- **The 30-second re-read.** While any DavoDesk screen is open and the app is in the foreground,
  the SDK reads the requests again every 30 seconds. It stops when the last screen closes.
- **Already today:** the reads on opening a screen, on coming back to the app, and on the chat's
  handoff, ended and resolved events stay as they are.

### 6. `external_id` on a request (API, DavoDesk)

- **The field.** `POST /v1/tickets/me` takes an optional **`external_id`**: 1–128 printable
  characters after trimming, chosen by the app (for example `tx:VP-8291`), and compared exactly.
- **With it:**
  - The message joins the customer's most recently updated open request in that brand with the same
    `external_id`. Open means open, in progress, pending or escalated.
  - Otherwise a new request is created with that id. A raise with an `external_id` never joins a
    request without it, whatever the subject.
  - `subject_key` still gives a new request its label, group and tags.
- **Without it:** the rule is the one from 2026-11-16, among requests without an `external_id`. A
  request with one is about that one thing, so neither a raise without an id nor a chat handed to
  the team joins it *(ruling while building: otherwise an unrelated message lands in a
  transaction's report)*.
- **Storage.** It is kept on the ticket as `external_id`, null by default. There is no new index:
  the lookup is one customer's open requests.
- **Where it shows:**
  - It is returned on the customer's request list and request page *(my call: so the app can match
    requests to its own records)*, and on the staff ticket's page.
  - DavoDesk shows it on the ticket, labelled **External id** *(my call)*.
- **Docs:** the raise route's description in the public reference, and
  `HOST_APP_INTEGRATION.md`.

### 7. Raising a request from the app (SDK)

- **The call.** `DavoDesk.raiseTicket(BuildContext context, {required String subject, required
  String message, String? subjectKey, String? externalId})` does three things:
  - It raises the request.
  - It opens the request with the banner the contact form uses ("Added to your open request #…",
    or "Sent. We'll reply here.").
  - It returns the `RaisedTicket` and emits the raised-ticket event, as the contact form does.
- **A failed raise** throws, as `DavoDeskClient.raiseTicket` does, and opens nothing.
- **The client.** `DavoDeskClient.raiseTicket` gains `externalId`.
- **Assistant only.** The brand takes no requests there, so the call throws a clear error and opens
  nothing.
- **The models.** They read `external_id`: `TicketSummary.externalId` and
  `CustomerTicket.externalId`.

### 8. The widget gives up (widget)

This is the SDK's rule since 2026-11-16:
- A message that waits 20 seconds on a live connection with no answer from the server shows "Not
  sent" with Retry.
- The clock stops while the widget reconnects, and starts again once it is back.
- A refresh while live doesn't restart it.

### 9. Attachments in a private R2 bucket (API, Platform console), added 2026-11-23

**The owner's decisions (2026-11-23, asked mid-build):**
- Customer and staff attachments move from Cloudinary to **a new private R2 bucket**.
- The API uses **the current R2 key, widened** to that bucket.
- **Links last one hour.**
- **Cloudinary is removed completely.** The live server never had it set up, so there are no
  files to move.

The design:
- **Setup.** One new `.env` line, `S3_FILES_BUCKET` (for example `davodesk-files`), sits beside the
  logo bucket's `S3_*` lines and uses the same endpoint, region and key. The bucket's public access
  stays off. Without it, an upload answers `503` with "Attachments need file storage, which isn't
  set up yet.", and everything else works.
- **Upload.** The file goes to that bucket under `<org>/<brand>/<random>.<ext>`, after the same
  checks as today: the type is read from the bytes, at most 10 MB, at most five per message.
- **Read.** Every time a request, ticket or chat is read by someone allowed to see it, each
  attachment gets a presigned link valid for **one hour**. Nothing is public, and no link is
  stored.
- **Delete.** Erasure and retention delete the object.
- **Health.** `dependencies.files` is `up` when the bucket is set, else `not_configured`;
  `cloudinary` goes.
- **Removed:** the `cloudinary` package, `infra/cloudinary`, `CLOUDINARY_URL`, the Cloudinary
  integration in the API, and its card in the Platform console's Integrations. SMTP stays.
- **Records.** An attachment keeps its stored fields, and `public_id` now holds the object's key
  *(my call: no migration)*.
- **Docs:**
  - `DEPLOY_VPS.md` gains "Once, for private attachments": create the bucket, widen the key, add
    `S3_FILES_BUCKET`, deploy the API.
  - `HOST_APP_INTEGRATION.md` says attachment links last one hour, and that reading the request
    again gives fresh ones.

## Approaches

| Question | Picked | Considered and set aside |
|---|---|---|
| Greetings | A fixed word list checked before DavoDesk AI: free, instant, and it works when the AI is down | Letting the model greet: "hi" matches no article, so the model is never asked, and calling it anyway costs money and fails when the AI is down. Lowering the match threshold: weaker answers everywhere |
| A current count | `DavoDesk.refresh()` and 30-second re-reads while support is open: no server change, nothing running while support is closed, and the push brings news then | Live ticket events over the chat connection: the app would have to stay connected whenever it is open, and the API would need a customer-wide channel |
| A request per transaction | A new `external_id`, kept apart from the routing subjects; a second report on the same transaction joins the first | Any `subject_key` value as a join key: subjects route requests to groups, and a mistyped subject would quietly split requests. An "always new" flag: a second report on the same transaction couldn't join the first |

## Compatibility and order

- Deploy the **API first**, then DavoDesk and the widget, then push the SDK.
- An SDK that sends `external_id` to an API from before this change gets a `400`, because the raise
  route refuses unknown fields. So the API goes first.
- Older SDKs and widgets keep working. The greetings and the hand-off wording live in the API, and
  clients ignore new response fields.

## Docs and answers

- `HOST_APP_INTEGRATION.md`: `external_id` and its rule; greetings and thanks; what the bot says
  when it hands a chat over.
- The SDK's README and CHANGELOG: `DavoDesk.raiseTicket`, `DavoDesk.refresh()`, and the unread rule.
- A reply to the developer that covers:
  - the AI setup finding;
  - `answers_enabled`: the FAQ, set in the brand's FAQ step, which doesn't change the AI's answers;
  - Assistant only: by design, with no team and so no chat, `ask` opens Help and `raiseTicket`
    refuses;
  - the new calls.

## Left to the builder

- The exact word lists, within the rule above, and how the first name is looked up.
- The error type `raiseTicket` throws in Assistant only.
- How the SDK schedules and pauses its re-reads.
- Where `external_id` sits on DavoDesk's ticket page.
- Test names.
