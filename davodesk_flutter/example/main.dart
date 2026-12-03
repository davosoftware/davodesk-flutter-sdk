// A small app with DavoDesk support: a Help button that opens support, with the unread
// count on it. The README's Set up explains each step.
import 'package:davodesk_flutter/davodesk_flutter.dart';
import 'package:flutter/material.dart';

Future<void> main() async {
  // Once the app's user has signed in.
  await DavoDesk.initialize(
    channelId: 'ch_your_app_channel', // your brand's app channel, from DavoDesk
    identityToken: fetchIdentityToken,
    theme: const DavoDeskTheme(accent: Color(0xFF1E5AF0)), // optional
  );
  runApp(const MaterialApp(home: HomePage()));
}

/// Asks your own backend for a DavoDesk identity token for the signed-in user, which your
/// backend signs with its signing key; null when nobody is signed in.
Future<String?> fetchIdentityToken() async {
  // For example: GET https://api.example.com/support/identity, and return its
  // `identity_token`.
  return null;
}

/// The app's home, with Help, its unread count, and a way to sign out.
class HomePage extends StatelessWidget {
  /// Creates the home page.
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('My app')),
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          ValueListenableBuilder<int>(
            valueListenable: DavoDesk.unread,
            builder: (context, unread, _) => FilledButton.icon(
              onPressed: () => DavoDesk.show(context),
              icon: Badge(
                isLabelVisible: unread > 0,
                label: Text('$unread'),
                child: const Icon(Icons.support_agent),
              ),
              label: const Text('Help'),
            ),
          ),
          OutlinedButton(
            onPressed: () => DavoDesk.ask(context, 'Where is my order?'),
            child: const Text('Ask about my order'),
          ),
          TextButton(
            // When the user signs out: forgets them on this device.
            onPressed: DavoDesk.logout,
            child: const Text('Sign out'),
          ),
        ],
      ),
    ),
  );
}
