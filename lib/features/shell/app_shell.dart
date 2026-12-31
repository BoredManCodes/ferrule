import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/settings/ui_prefs.dart';
import '../feedback/feedback.dart';
import '../timer/timer_banner.dart';

const _more = NavDest('/more', Icons.apps_outlined, Icons.apps, 'More');

/// On every page. Opens a form rather than a page of its own.
const _feedback = NavDest(
    '/feedback', Icons.feedback_outlined, Icons.feedback, 'Feedback');

class AppShell extends ConsumerWidget {
  final Widget child;
  const AppShell({super.key, required this.child});

  /// The bar item the location belongs to, or More for anything reached
  /// from there (sub-pages, settings, items not on the bar).
  int _indexFor(String location, List<NavDest> dests) {
    for (var i = 0; i < dests.length - 1; i++) {
      final p = dests[i].path;
      if (p == '/' ? location == '/' : (location == p || location.startsWith('$p/'))) {
        return i;
      }
    }
    return dests.length - 1;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => RepaintBoundary(
        key: feedbackBoundary,
        child: _scaffold(context, ref),
      );

  void _open(BuildContext context, NavDest d) =>
      d == _feedback ? openFeedback(context) : context.go(d.path);

  Widget _scaffold(BuildContext context, WidgetRef ref) {
    final feedback = ref.watch(feedbackUrlProvider).isNotEmpty;
    final prefs = ref.watch(uiPrefsProvider).value ?? const UiPrefs();
    final location = GoRouterState.of(context).uri.path;
    final isWide = MediaQuery.of(context).size.width >= 720;

    if (isWide) {
      return Scaffold(
        body: Row(
          children: [
            LayoutBuilder(
              builder: (context, box) =>
                  _rail(context, box.maxHeight, prefs, location, feedback),
            ),
            // Starts below the status bar, or it cuts through the date on iPad.
            Padding(
              padding:
                  EdgeInsets.only(top: MediaQuery.of(context).padding.top),
              child: const VerticalDivider(width: 1),
            ),
            Expanded(
              child: Column(
                children: [
                  const TimerBanner(),
                  Expanded(child: child),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final dests = [...prefs.barDests, _more];
    final shown = [...dests, if (feedback) _feedback];
    final media = MediaQuery.of(context);
    // The bar is tall already, and the room iPhones keep for the home line
    // made it look half empty. The line itself is in the last 13.
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    final inset = media.padding.bottom;
    final gap = ios && inset > 18 ? 18.0 : inset;
    return Scaffold(
      body: Column(
        children: [
          const TimerBanner(),
          Expanded(child: child),
        ],
      ),
      bottomNavigationBar: MediaQuery(
        // A little at the sides too, or the outer labels touch the edge.
        data: media.copyWith(
          padding: EdgeInsets.fromLTRB(
              media.padding.left + 6, 0, media.padding.right + 6, gap),
        ),
        child: NavigationBar(
          height: ios ? 60 : null,
          // Six labels share a phone's width.
          labelTextStyle: WidgetStateProperty.resolveWith(
            (states) => Theme.of(context).textTheme.labelMedium?.copyWith(
                  fontSize: 11,
                  letterSpacing: 0,
                  color: states.contains(WidgetState.selected)
                      ? Theme.of(context).colorScheme.onSurface
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          selectedIndex: _indexFor(location, dests),
          onDestinationSelected: (i) => _open(context, shown[i]),
          destinations: [
            for (final d in shown)
              NavigationDestination(
                icon: Icon(d.icon),
                selectedIcon: Icon(d.selectedIcon),
                label: _short(d.label),
              ),
          ],
        ),
      ),
    );
  }

  /// The side bar on tablets. It has room to spare, so items from More fill
  /// it up. A short window scrolls instead.
  Widget _rail(BuildContext context, double height, UiPrefs prefs,
      String location, bool feedback) {
    final media = MediaQuery.of(context);
    // Icon, label and gaps, as NavigationRail lays them out.
    final itemHeight = 48 + media.textScaler.scale(16);
    final room = height - media.padding.vertical - 16;
    final extra = (room / itemHeight).floor() -
        prefs.barDests.length -
        (feedback ? 2 : 1);
    final dests = [
      ...prefs.barDests,
      ...prefs.moreDests.take(extra < 0 ? 0 : extra),
      _more,
    ];
    final shown = [...dests, if (feedback) _feedback];
    return SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: height),
        child: IntrinsicHeight(
          child: NavigationRail(
            selectedIndex: _indexFor(location, dests),
            onDestinationSelected: (i) => _open(context, shown[i]),
            labelType: NavigationRailLabelType.all,
            destinations: [
              for (final d in shown)
                NavigationRailDestination(
                  icon: Icon(d.icon),
                  selectedIcon: Icon(d.selectedIcon),
                  label: Text(_short(d.label)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // Bar labels have little room.
  static String _short(String label) => switch (label) {
        'Labour Timer' => 'Timer',
        'Agent Banners' => 'Banners',
        'Certificates' => 'Certs',
        _ => label,
      };
}
