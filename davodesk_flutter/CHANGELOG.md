## 0.1.0

The first release on pub.dev, under the Apache-2.0 licence. It needs Flutter 3.47 or later
and the DavoDesk API from 2026-12-01. Below, what it holds, in the rounds that shaped it.

### 2026-12-01: App feedback, third round

Needs the DavoDesk API from 2026-12-01.

- Unread is kept on DavoDesk's servers: what the customer saw survives a sign-out, a
  reinstall and a second phone. What this SDK kept on the phone before is handed over once,
  then deleted. `TicketSummary.unread` reads the API's flag, and `DavoDeskClient.markSeen`
  and `markSeenAt` send what the customer saw (a chat on screen at most every 3 seconds).
- Assistant only: Chats lists the customer's earlier requests, to read, with no way to start
  a chat, reopen a request or reach the team; `DavoDesk.show(page: DavoDeskPage.contact)`
  opens Help. A chat refused with `ASSISTANT_ONLY` stops reconnecting and says "Chat isn't
  offered here." with Go to Help, and starts again once the brand offers chat.
- Times: a line for each day ("Today", "Yesterday", "Mon 17 Nov"), a time under each run of
  messages in 12 or 24 hours as the phone is set, and a time or date on each Chats row.
- One open chat: while the customer has one, Chats and a closed request say "Continue your
  open chat" and go on in it. `DavoDeskClient.openChat` gives it, and `TicketList` holds the
  list with it; it is known as soon as the customer writes, before the next list read.
- On a phone shared by several customers, each one's old markers wait for that customer.
- A `DavoDeskError` told before your app first listens to `DavoDesk.events`, such as
  `TOKEN_FAILED` while `initialize` ran, reaches that first listener.

### 2026-11-23: App feedback, second round

- `DavoDesk.raiseTicket(context, subject:, message:, subjectKey:, externalId:)` raises a
  request from a screen of your own, such as Report issue on a transaction, and opens it
  with the contact form's banner. A raise with the same `externalId` joins the customer's
  open request with that id, and a request with an id is joined by nothing else. In
  Assistant only it throws `DavoDeskNoRequests`. `DavoDeskClient.raiseTicket` takes
  `externalId` too.
- Unread counts only something new since the customer last opened a request: a reply from
  the team, DavoDesk AI or an automation, or a rating request. A closed request no longer
  counts, nor does the customer's own message, and a chat the customer is watching counts as
  read.
- `DavoDesk.refresh()` reads the requests and the unread count again; while support is open
  they are read every 30 seconds, in the foreground.
- While a chat waits for the team, its header reads "The team will reply here · #…".
- The models read `LastMessage.sentAt`, and `TicketSummary.externalId` and
  `CustomerTicket.externalId`.
- `externalId` needs the DavoDesk API from 2026-11-23, which an older API refuses with a
  `400`; the rest works on the API from 2026-11-16. That API also answers greetings and
  thanks in the chat itself, and its attachment links last an hour.

### 2026-11-16: App feedback

- A sent message shows at once as "Sending…", then as sent; one the server refuses shows
  "Not sent" with Retry.
- Typing dots while DavoDesk AI writes an answer, or someone on the team a reply, with
  their name.
- The chat asks for what it missed when it opens, when the app comes back to the
  foreground, and on pull-to-refresh; a message sent through the contact form shows in it.
- In a long chat the newest line stays in view, the typing dots included, and when the
  keyboard opens. A new bubble fades in and rises, unless the phone asks for less motion.
- `DavoDeskContactForm.intro` sets the contact form's first line; without it, "Have a
  question? Our team is here to help." (it used to speak of an order). After sending, the
  request opens saying where the message went: "Added to your open request #…" or "Sent.
  We'll reply here."
- A contact-form message joins the open request only when its subject is the same, or
  none; another subject starts a new request.
- The chats list shows the initial of the team member who answered last, or else the
  brand's logo, no longer the customer's own initial.
- Fixed: Start a new chat from Chats while Home was open raised a `setState()` during
  build assertion.
- Fixed: in an app on Flutter's own Material, the attachment sheet and the text toolbar
  raised "No MaterialLocalizations found" (on iOS, "No CupertinoLocalizations found"). An
  app that added `material_ui` localizations to get past it can remove them.
- Works best on the DavoDesk API from 2026-11-16, which sends typing and answers a
  refresh. On an older API the chat still works, without the dots or the refresh.

### 2026-11-13: Chat look

- The bot's replies show the brand's logo and the bot's name, both set in DavoDesk, once
  per run of replies; ✦ marks the replies DavoDesk AI wrote. The "AI Agent" label is gone.
- The corners follow the setting in DavoDesk unless `DavoDeskTheme.corners` sets them.
  `DavoDeskTheme.corners` is now optional; it used to default to `rounded`.
- The look is read again each time support opens, so a change saved in DavoDesk shows
  without a new release of the app. Support waits up to two seconds for it, and on a
  slower network opens with the last look.

### Before that

- The support screens: Home, chats, help articles, the contact form and tickets, with live
  chat and attachments.
- `DavoDeskTheme` for the app's own colours, fonts and corners, and `DavoDeskContactForm`
  for the contact form's note and extra field.
- `DavoDesk.unread`, `DavoDesk.events` and `DavoDesk.logout`, and `DavoDeskClient` for an
  app that draws its own screens.
