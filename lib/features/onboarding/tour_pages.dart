import 'package:flutter/widgets.dart';

/// Where a bubble sits next to the part of the screenshot it is about.
enum BubbleSide { above, below, right }

class TourNote {
  /// The part to point at, in pixels of the full 1080x2400 capture.
  final Rect target;
  final BubbleSide side;
  final String text;
  const TourNote(this.target, this.side, this.text);
}

class TourPage {
  /// `assets/tour/<image>_light.webp` and `_dark.webp`.
  final String image;

  /// How far down the capture the picture starts.
  final double top;
  final String title;
  final String? hint;
  final List<TourNote> notes;

  /// Only works when signed in with an ITFlow login, not just an API key.
  final bool needsLogin;

  const TourPage({
    required this.image,
    this.top = 0,
    required this.title,
    this.hint,
    required this.notes,
    this.needsLogin = false,
  });
}

/// The part of each capture that is shown.
const tourImageSize = Size(1080, 1600);

const _home = TourPage(
  image: 'home',
  title: 'Your ITFlow, in your pocket',
  needsLogin: true,
  notes: [
    TourNote(Rect.fromLTRB(828, 74, 954, 200), BubbleSide.below,
        'Tells you when a ticket is assigned to you'),
    TourNote(Rect.fromLTRB(42, 651, 1038, 893), BubbleSide.below,
        'What needs doing. Tap to open it'),
    TourNote(Rect.fromLTRB(42, 1134, 1038, 1407), BubbleSide.below,
        'Your open tickets'),
  ],
);

/// Stands in for [_home], which looks different with only an API key.
const _tickets = TourPage(
  image: 'tickets',
  title: 'Your ITFlow, in your pocket',
  notes: [
    TourNote(Rect.fromLTRB(42, 228, 891, 354), BubbleSide.below,
        'Search by subject, number or client'),
    TourNote(Rect.fromLTRB(0, 690, 1080, 905), BubbleSide.below,
        'Tap a ticket to open it'),
  ],
);

/// The cards for this sign-in.
List<TourPage> tourPagesFor({required bool hasLogin}) => [
      hasLogin ? _home : _tickets,
      for (final p in _rest)
        if (hasLogin || !p.needsLogin) p,
    ];

const _rest = [
  TourPage(
    image: 'ticket',
    top: 560,
    title: 'Work a ticket',
    notes: [
      TourNote(Rect.fromLTRB(42, 1824, 307, 1950), BubbleSide.above,
          'Answer it, with photos or files'),
      TourNote(Rect.fromLTRB(328, 1824, 690, 1950), BubbleSide.below,
          'Time the job'),
      TourNote(Rect.fromLTRB(711, 1824, 1015, 1950), BubbleSide.above,
          'Finished? Resolve it'),
    ],
  ),
  TourPage(
    image: 'reply',
    top: 540,
    title: 'Choose who sees your reply',
    notes: [
      TourNote(Rect.fromLTRB(0, 1602, 587, 1728), BubbleSide.right,
          'Your team only'),
      TourNote(Rect.fromLTRB(0, 1728, 587, 1854), BubbleSide.right,
          'Client can see it'),
      TourNote(Rect.fromLTRB(0, 1854, 587, 1980), BubbleSide.right,
          'Also emails them'),
    ],
  ),
  TourPage(
    image: 'timer',
    title: 'Log your time',
    notes: [
      TourNote(Rect.fromLTRB(0, 70, 1080, 230), BubbleSide.below,
          'Keeps running on every screen'),
      TourNote(Rect.fromLTRB(556, 872, 986, 998), BubbleSide.below,
          'Adds the time to the ticket, with your note'),
    ],
  ),
  TourPage(
    image: 'trips',
    title: 'Track your trips',
    needsLogin: true,
    notes: [
      TourNote(Rect.fromLTRB(95, 557, 985, 683), BubbleSide.above,
          'GPS works out the distance'),
      TourNote(Rect.fromLTRB(95, 704, 985, 830), BubbleSide.below,
          'Forgot to start it? Type it in'),
    ],
  ),
  TourPage(
    image: 'pay',
    top: 300,
    title: 'Get paid before you leave',
    hint: 'Open an invoice and tap Make Payment.',
    needsLogin: true,
    notes: [
      TourNote(Rect.fromLTRB(42, 640, 1038, 765), BubbleSide.below,
          'Filled in from the invoice'),
      TourNote(Rect.fromLTRB(42, 1333, 1038, 1459), BubbleSide.above,
          'Records the payment in ITFlow'),
      TourNote(Rect.fromLTRB(42, 1491, 1038, 1595), BubbleSide.below,
          'They scan a code and pay by card'),
    ],
  ),
  TourPage(
    image: 'nav',
    title: 'Make it yours',
    hint: 'More > Customize. Replay this tour in Settings.',
    notes: [
      TourNote(Rect.fromLTRB(805, 503, 931, 629), BubbleSide.below,
          'Takes it off the bar'),
      TourNote(Rect.fromLTRB(805, 1123, 931, 1249), BubbleSide.above,
          'Puts it on the bar'),
      TourNote(Rect.fromLTRB(925, 1290, 1045, 1416), BubbleSide.below,
          'Drag to reorder'),
    ],
  ),
];
