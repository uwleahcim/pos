part of '../hub_keys_screen.dart';

/// **How to set it up**: what a manager does, once, so that Twilio can reach the hub (docs/text-inbox.md,
/// "Instant delivery and pictures"). The steps at Cloudflare and at Twilio are theirs: the POS cannot do them.
class TextsWayHelp extends StatelessWidget {
  const TextsWayHelp({super.key});

  static const steps = [
    (
      'The tunnel',
      'On this page, the card Cloudflare Tunnel (the way in) has to say "Connected to Cloudflare". If it has no '
          'token yet: at Cloudflare, under Networking, Tunnels, create a tunnel, copy the command it shows for '
          'installing it and paste that on the card. It needs a Cloudflare account (free) and a domain name '
          'that Cloudflare looks after.',
    ),
    (
      "The hub's name, at Cloudflare",
      'In the tunnel, under Routes: Add route, then Published application. A subdomain (orders), your domain, '
          'no path, and the Service URL http://door:8090. If a route of yours has the path online/push from '
          'GloriaFood\'s pushes, empty it: the hub\'s door lets in GloriaFood\'s pushes and Twilio\'s calls '
          'and turns everything else away.',
    ),
    (
      'Turn it on, and try it',
      'Here: Turn on, then Try it. It asks for the name from the step before (orders.example.com, your own) '
          'and should say "The whole way in works".',
    ),
    (
      "The address, in Twilio's console",
      'Here: Copy the address. At console.twilio.com: Phone Numbers, Manage, Active numbers, your number, and '
          'under Messaging, "A message comes in": Webhook, paste the address, HTTP POST, Save. If you send from '
          'a Messaging Service, it is on the service instead: Integration, "Send a webhook", the same address.',
    ),
    (
      'Look',
      'Text the restaurant from your own phone: it is on the Texts screen at once, and this card says when '
          'Twilio last called. Then answer with a picture.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AlertDialog(
      key: const ValueKey('texts-way-help'),
      title: const Text('Setting up instant delivery and pictures'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (n, (title, words)) in steps.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 22, child: Text('${n + 1}.', style: theme.textTheme.titleSmall)),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: theme.textTheme.titleSmall),
                            const SizedBox(height: 2),
                            Text(words, style: theme.textTheme.bodyMedium),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              Text(
                'Until it is set up, and whenever the tunnel is down, nothing is lost: the hub asks Twilio for new '
                'texts every few seconds, as before. The address holds a word only this hub and Twilio know: give '
                "it to nobody else. The labels in Cloudflare's and Twilio's pages may read a little differently "
                'from these.',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          key: const ValueKey('texts-way-help-close'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
