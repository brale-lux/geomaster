import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/geomaster_theme.dart';

/// The five v1.4 destinations. Daily Challenge is reached from Home and Compete, not a sixth tab.
const destinations = <({String label, IconData icon, String path})>[
  (label: 'Home', icon: Icons.home_outlined, path: '/home'),
  (label: 'Learn', icon: Icons.menu_book_outlined, path: '/learn'),
  (label: 'Campaigns', icon: Icons.explore_outlined, path: '/campaigns'),
  (label: 'Compete', icon: Icons.emoji_events_outlined, path: '/compete'),
  (label: 'Profile', icon: Icons.person_outline_rounded, path: '/profile'),
];

/// Bottom bar on phones (style guide §5.7 adapted from 4 to 5 tabs), side rail on wide screens.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  void _go(int i) => shell.goBranch(i, initialLocation: i == shell.currentIndex);

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    if (wide) {
      return Scaffold(
        body: Row(children: [
          SafeArea(
            right: false,
            child: NavigationRail(
              backgroundColor: GeoPalette.navyDeep,
              selectedIndex: shell.currentIndex,
              onDestinationSelected: _go,
              labelType: NavigationRailLabelType.all,
              destinations: [
                for (final d in destinations) NavigationRailDestination(icon: Icon(d.icon), label: Text(d.label)),
              ],
            ),
          ),
          const VerticalDivider(width: 2, thickness: 2, color: GeoPalette.gold),
          Expanded(child: shell),
        ]),
      );
    }
    return Scaffold(body: shell, bottomNavigationBar: GeoBottomBar(index: shell.currentIndex, onSelect: _go));
  }
}

class GeoBottomBar extends StatelessWidget {
  const GeoBottomBar({super.key, required this.index, required this.onSelect});
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme.labelSmall!;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: GeoPalette.navyDeep,
        border: Border(top: BorderSide(color: GeoPalette.gold, width: 2)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: GeoSpace.s6),
          child: Row(children: [
            for (var i = 0; i < destinations.length; i++)
              Expanded(
                child: Semantics(
                  selected: i == index,
                  button: true,
                  label: '${destinations[i].label} tab',
                  excludeSemantics: true,
                  child: InkResponse(
                    onTap: () => onSelect(i),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 56),
                      child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                        AnimatedContainer(
                          duration: GeoMotion.of(context, GeoMotion.select),
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i == index ? GeoPalette.gold : Colors.transparent,
                            border: i == index ? Border.all(color: GeoPalette.navyDeep, width: 4) : null,
                          ),
                          child: Icon(destinations[i].icon,
                              size: 24, color: i == index ? GeoPalette.navy : GeoPalette.textOnDark2),
                        ),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(destinations[i].label,
                              maxLines: 1,
                              style: text.copyWith(
                                  letterSpacing: 0.5,
                                  color: i == index ? GeoPalette.gold : GeoPalette.textOnDark2)),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
