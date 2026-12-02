# davodesk_flutter

DavoDesk in-app support for Flutter apps: the customer's conversations, help articles and
live chat with your support team, as ready-made screens. The client under them is also
available on its own, for an app that draws its own screens.

**Status:** not on pub.dev yet; your app takes it from this private GitHub repo. It needs
Flutter 3.47 or later (Dart 3.13).

## Before you start

You need three things:

- **Read access to this repo** (`github.com/davosoftware/davodesk-flutter-sdk`): ask its
  owner to add your GitHub account. `flutter pub get` then fetches the package with your
  own git login.
- **The brand's app channel id** (`ch_…`). In DavoDesk, open **Developer → Connect your
  apps** (`https://app.davodesk.com/settings/developer?tab=connect`), pick the brand, and
  copy the **App** channel's id. An Owner, Admin or Developer of the organisation can open
  that page, or give you the id and a key. No App channel? An Owner or Admin adds it in the
  brand's setup, under **Where customers reach you**.
- **A signing key** for your backend, on the same tab: **Signing keys → New key**. Copy the
  key id and the secret into your backend's settings. The secret never goes into the app.

## Set up

1. **Add the package** to your app's `pubspec.yaml`, which also needs
   `flutter: uses-material-design: true` for the icons:

   ```yaml
   dependencies:
     davodesk_flutter:
       git:
         url: https://github.com/davosoftware/davodesk-flutter-sdk.git
         path: davodesk_flutter
         ref: main
   ```

   `flutter pub get` locks the commit it fetched in `pubspec.lock`; `flutter pub upgrade
   davodesk_flutter` takes the newest. With an SSH key on GitHub, the url
   `git@github.com:davosoftware/davodesk-flutter-sdk.git` works too.
2. **Give your backend an identity endpoint.** A DavoDesk session needs an identity token
   that *your* backend signs for the signed-in user; the app fetches one from your backend
   and never holds the signing secret. The token is a JWT:

   - signed with HS256 and your signing key's secret, with the key id as `kid` in its
     header;
   - `sub`: your own stable id for the user, 1–256 characters, never taken from the device;
   - `exp`: a few minutes ahead (at most an hour);
   - optional `name`, `email` and `phone`, and `email_verified: true` only for an email you
     have verified.

   In Node, behind your app's own sign-in:

   ```js
   import jwt from 'jsonwebtoken';

   app.get('/support/identity', requireSignedIn, (req, res) => {
     const identityToken = jwt.sign(
       { sub: req.user.id, name: req.user.name, email: req.user.email },
       process.env.DAVODESK_SIGNING_SECRET,
       { algorithm: 'HS256', keyid: process.env.DAVODESK_SIGNING_KEY_ID, expiresIn: '5m' },
     );
     res.json({ identity_token: identityToken });
   });
   ```

   `host_api/` in this repo does the same in Dart. The full rules are in the API reference,
   `https://app.davodesk.com/developers/api`, under Authentication.
3. **Initialize once the user signs in:**

   ```dart
   await DavoDesk.initialize(
     channelId: 'ch_…', // your brand's app channel
     identityToken: () => myBackend.fetchDavoDeskIdentityToken(), // null when signed out
     theme: const DavoDeskTheme(accent: Color(0xFF1E5AF0)), // optional
     contactForm: const DavoDeskContactForm( // optional
       intro: 'Questions about a payment? Our team is here to help.',
       note: 'We typically respond within 24 hours.',
       extraField: DavoDeskFormField(label: 'Order ID', hint: 'e.g. #VP-8291'),
     ),
   );
   ```

   The identity function asks your endpoint from step 2 and returns its token, or `null`
   when no one is signed in. With the `http` package:

   ```dart
   Future<String?> fetchDavoDeskIdentityToken() async {
     final response = await http.get(
       Uri.parse('https://api.example.com/support/identity'),
       headers: {'authorization': 'Bearer $yourAppsSessionToken'},
     );
     if (response.statusCode != 200) return null;
     return (jsonDecode(response.body) as Map<String, Object?>)['identity_token']
         as String?;
   }
   ```

   It is called each time a session opens: at first use, a minute before the 30-minute
   session runs out, after a `401`, and when the app comes back to the foreground. Keep it
   cheap and return a fresh token each time.

   `contactForm` holds the contact form's own words: `intro`, its first line ("Have a
   question? Our team is here to help." without one); `note`, a highlighted line such as
   your reply time; and `extraField`, an extra field (an order number, say) whose value goes
   first in the message.

4. **Open support:**

   ```dart
   DavoDesk.show(context);                                // Home
   DavoDesk.show(context, page: DavoDeskPage.chats);      // or .help, .contact
   DavoDesk.ask(context, 'Where is my order?');           // a chat, asked
   DavoDesk.openTicket(context, ticketId);                // e.g. from a push notification
   ```

5. **Show the unread count** with `DavoDesk.unread` (a `ValueListenable<int>`), and
   listen to `DavoDesk.events` for opened, closed, unread, a raised ticket, and errors
   (`DavoDeskError('TOKEN_FAILED', …)` when your identity function gives no usable token).
   A request counts when something new came since the customer last opened it: a reply
   from your team, DavoDesk AI or an automation, or a request for a rating. A status
   change, an assignment or the customer's own message isn't news, and a chat the customer
   is watching counts as read. The count is read when support is initialized, when your app
   comes back to the foreground, and every 30 seconds while support is open. To read it
   again yourself, such as when a push notification arrives, call
   `await DavoDesk.refresh()`.

   What the customer has seen is kept on DavoDesk's servers, not on the phone, so the count
   stays right after a sign-out, a reinstall or on a second phone: a request read on one
   phone counts as read on the others. What an older version of the SDK kept on the phone is
   handed over once and then deleted. This needs the DavoDesk API from 2026-12-01.
6. **Log out** with `await DavoDesk.logout()` when the user signs out: it closes support,
   ends the session and forgets the user on the device.

## Raising a request from your app

A screen of your own can raise a request and open it, such as a Report issue button on a
transaction:

```dart
final raised = await DavoDesk.raiseTicket(
  context,
  subject: 'Report an issue',
  message: 'Transfer VP-8291 to Ada failed.',
  subjectKey: 'report_issue', // optional: one of your brand's request subjects
  externalId: 'tx:VP-8291', // optional: your own id for what it is about
);
```

It opens the request with the contact form's banner, "Sent. We'll reply here." or "Added to
your open request #9BBC55", tells `DavoDesk.events` with a `DavoDeskTicketRaised` (once per
request), and returns it. If the page that called it has closed by then, the request is still
raised and nothing opens.

- **`subjectKey`** is the key of one of your brand's request subjects
  (`ChannelConfig.requestSubjects`), sent with its label as `subject`: the request gets that
  subject's label, group and tags.
- **`externalId`** is your app's own id for what the request is about: up to 128 printable
  characters, compared exactly. A second raise with the same id joins the customer's open
  request with that id, so two reports on one transaction land in one request. A request
  with an id is about that one thing: a raise without an id, or a chat handed to the team,
  never joins it. The team sees the id on the request in DavoDesk as **External id**, and
  `TicketSummary.externalId` gives it back to your app. It needs the DavoDesk API from
  2026-11-23; an older one refuses the raise.
- **When it can't:** in Assistant only there are no requests, so it throws
  `DavoDeskNoRequests`. A raise the API refuses throws its `DavoDeskApiError`. Either way
  nothing opens.

## When a brand answers from its articles only

A brand set to **Assistant only** in DavoDesk gives the customer Help and nothing that
reaches your team:

- Home shows Help only, and `DavoDesk.show(context, page: DavoDeskPage.contact)` and
  `DavoDesk.ask` open Help.
- Chats still lists the customer's earlier requests, to read, and the unread count still
  counts news on them. There is no "Start a new chat", no chat button on a request and no
  Reopen. A rating the team asked for can still be given.
- `DavoDesk.raiseTicket` throws `DavoDeskNoRequests`.
- When the brand switches while support is open, the chat is refused with `ASSISTANT_ONLY`:
  it stops reconnecting and says "Chat isn't offered here.", with **Go to Help**. If the
  brand offers chat again, the chat starts again the next time support opens.

Calling the API yourself, a chat connection, raising a request and reopening one are refused
with a `403` and the code `ASSISTANT_ONLY`. This needs the DavoDesk API from 2026-12-01.

## What the chat does on its own

None of this needs code in your app.

- **Greetings and thanks.** "Hi" or "Thanks" on its own gets a friendly reply from the bot,
  with the customer's first name when it is known; it opens no request and costs no AI call.
  A question that starts with a greeting is answered as a question.
- **Sending.** A message shows at once as "Sending…", then as sent. One the server refuses
  shows "Not sent" with Retry.
- **Typing.** Dots show while DavoDesk AI writes an answer, under the bot's name, and while
  someone on the team writes a reply, under their name.
- **Waiting for the team.** When a chat goes to the team, the bot says so, and the header
  reads "The team will reply here · #9BBC55" until someone joins.
- **Keeping up.** The chat asks for anything it missed when it opens, when your app comes
  back to the foreground, and when the customer pulls it down. A message the customer sends
  through the contact form shows in the chat too.
- **The newest line in view.** A long chat stays at its end as lines arrive and when the
  keyboard opens. A new bubble fades in and rises; nothing moves when the phone asks for
  less motion.
- **Send us a message.** A message joins the customer's open request when it has the same
  subject, or none; another subject starts a new request. The request then opens saying
  which: "Added to your open request #8DEE9D" or "Sent. We'll reply here."
- **Times.** A line names each day, "Today", "Yesterday" or "Mon 17 Nov", and a time sits
  under each run of messages from one speaker without a five-minute pause, in 12 or 24 hours
  as the phone is set. The customer's own message shows its time once sent.
- **One open chat.** While the customer has a chat open, Chats and a closed request offer
  "Continue your open chat", which goes on in it, instead of "Start a new chat". This needs
  the DavoDesk API from 2026-12-01; an older one never reports an open chat.
- **Chats.** Each row shows the initial of the team member who answered last, or else your
  brand's logo, and when it last changed: today's time, "Yesterday" or the date.
- **Dictation.** The keyboard's own microphone types into the chat box. There are no voice
  notes.

## The look

The screens run on your app's navigator as full-screen pages. Out of the box they follow
your app's light or dark setting (the phone's, when your app uses the framework's Material
rather than `material_ui`), take the accent colour and the corners set for the channel in
DavoDesk, and use DavoDesk's own greys. They bring their own words and theme, the
attachment sheet and the text toolbar included, so an app on the framework's Material has
nothing to add to its `localizationsDelegates`.

**Set in DavoDesk, with no code.** On the brand's **Chat look** page:

- the **logo**, in the chat's header and over the bot's replies (the brand's initial when
  there is none);
- the **header logo**, the wordmark on Home's coloured header;
- the **bot's name**, over its replies and as the chat's title ("DavoDesk AI" until one is
  set). The bot's replies show the logo and the name once per run, with ✦ on the replies
  DavoDesk AI wrote;
- the app's **colour** and **corners** (they can follow the website's);
- the **tagline** and the **notice** at the top of the chat, and **Home's links**.

A look saved in DavoDesk shows the next time support opens, with no new release of your
app. Support waits up to two seconds for it; on a slower network it opens with the last
look, and the new one shows the time after.

To make the screens match your app, pass a `DavoDeskTheme` to `DavoDesk.initialize`:

```dart
await DavoDesk.initialize(
  channelId: 'ch_…',
  identityToken: () => myBackend.fetchDavoDeskIdentityToken(),
  theme: const DavoDeskTheme(
    accent: Color(0xFF2F6B3F),
    light: DavoDeskColors(
      background: Color(0xFFF6F8F4),
      surface: Color(0xFFE9EEE6),
      text: Color(0xFF14261C),
      border: Color(0xFFD6DECF),
    ),
    dark: DavoDeskColors(
      accent: Color(0xFF6FCF8F),
      background: Color(0xFF0F1A14),
      surface: Color(0xFF0A120E),
      text: Color(0xFFE3EDE6),
      border: Color(0xFF22352A),
    ),
    fontFamily: 'Inter',
    headingFontFamily: 'Poppins',
    corners: DavoDeskCorners.square,
  ),
);
```

| `DavoDeskTheme` | What it sets |
|---|---|
| `accent` | Buttons, the Home header, your customer's chat bubbles, links and icons. It beats the accent set in DavoDesk. |
| `brightness` | Light or dark, whatever the app or the phone says. |
| `light`, `dark` | The screen colours for each, as `DavoDeskColors` (below). |
| `fontFamily` | All the text. Without it, your app's font (an app on `material_ui`) or the platform's. |
| `headingFontFamily` | Page titles, the Home greeting, an article's title and empty states. Without it, `fontFamily`. |
| `corners` | `DavoDeskCorners.rounded` or `DavoDeskCorners.square`, for cards, fields, chat bubbles, labels and buttons. It beats the corners set in DavoDesk; without either, rounded. Avatars stay round. |

| `DavoDeskColors` | What it paints |
|---|---|
| `background` | Pages and cards. |
| `surface` | Text fields, and Home behind its cards: a shade darker than `background`. |
| `text` | The main text. The quieter text (times, hints) and the team's chat bubbles follow it. |
| `border` | Lines and the edges of cards. |
| `accent` | The accent in this mode only; it beats `DavoDeskTheme.accent`. A lighter one usually suits dark. |

A colour you leave out keeps DavoDesk's, so set `background`, `surface` and `border` together.

- **Fonts.** Add the font to your app first (the `fonts:` section of your `pubspec.yaml`),
  then pass its family name. A Google font works too, through the `google_fonts` package:
  `GoogleFonts.inter().fontFamily`.
- **An accent that reads.** Where the accent is text or an icon (links, the Open label, row
  icons, unread dots), the SDK darkens it on light screens or lightens it on dark ones until
  it reads at 4.5:1. Fills (buttons, the Home header, your customer's bubbles) keep your
  colour exactly.
- **What stays DavoDesk's.** The green and amber of the Solved and Reply labels, so a
  ticket's state reads the same in every app. Text size follows the phone's accessibility
  setting.
- **Which wins.** `DavoDeskTheme` in your code, then the accent set in DavoDesk, then
  DavoDesk's blue.

## Platform setup

- **Android:** to open the help links in a browser, add to `AndroidManifest.xml`, inside
  `<manifest>`:

  ```xml
  <queries>
    <intent>
      <action android:name="android.intent.action.VIEW" />
      <data android:scheme="https" />
    </intent>
  </queries>
  ```

  Add `android:enableOnBackInvokedCallback="true"` to `<application>` for predictive back.
- **iOS:** customers attach photos from their library, so add to `Info.plist`:

  ```xml
  <key>NSPhotoLibraryUsageDescription</key>
  <string>Attach a photo to your support request.</string>
  ```

## Check that it works

1. Sign in as a test user and call `DavoDesk.show(context)`: Home opens under your brand's
   header.
2. Start a chat and ask a question: your message shows at once, typing dots follow, and
   the bot answers under the brand's logo and the bot's name.
3. Ask for a person, or send the contact form: the ticket shows in DavoDesk, under that
   brand.
4. Change the bot's name on the Chat look page, close support and open it again: the new
   name shows.

## When something goes wrong

Listen to `DavoDesk.events` and log each `DavoDeskError`:

| Code | What it means |
|---|---|
| `TOKEN_FAILED` | Your identity function returned `null` or threw, or DavoDesk refused the token: a wrong or deleted key, a token not signed with HS256, an `exp` missing or more than an hour ahead, or a verified email that already belongs to another customer of the brand. The SDK keeps retrying and tells you once per run of refusals. |
| `CHANNEL_UNAVAILABLE` | The channel's settings could not be read, so support did not open: a wrong channel id, the channel turned off in DavoDesk, or no connection to `https://api.davodesk.com`. |

- **Help links do nothing on Android:** add the `<queries>` entry under Platform setup.
- **A new look does not show:** close support and open it again; on a slow network it
  shows the time after.

## Drawing your own screens

`DavoDeskClient` is what the screens use: the live conversation (`conversation`), the
tickets, the unread count and the customer's open chat (`openChat`), the contact form's
`raiseTicket`, attachments, the help centre, and `logout`. `markSeen` and `markSeenAt` tell
DavoDesk what the customer saw, which the unread count follows. Create it once the app's binding is ready, call `start()`, and `dispose()` it
when done. An attachment's `url` lasts an hour: read the request or the chat again for fresh
ones, as the SDK's screens do each time they open.

## Calling the API directly

Everything the SDK does goes through the public DavoDesk API, so an app may call it
directly instead. The API reference is at `https://app.davodesk.com/developers/api`.
