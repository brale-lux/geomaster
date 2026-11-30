import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'core/theme/geomaster_theme.dart';
import 'ui/campaigns_screen.dart';
import 'ui/screens.dart';
import 'ui/shell.dart';

/// Routes: the v1.3 A7 list (kept so deep links keep working) plus the v1.4 Campaigns branch.
/// Before/after: 4 tabs (Home/Learn/Compete/Profile) -> 5 tabs (Home/Learn/Campaigns/Compete/Profile).
GoRouter buildRouter({String initialLocation = '/home'}) => GoRouter(
      initialLocation: initialLocation,
      redirect: (context, state) => switch (state.uri.path) {
        '/' || '' => '/home',
        // Convenience aliases redirect to the canonical v1.3/v1.4 paths.
        '/daily' => '/compete/daily',
        '/hall' => '/profile/hall',
        '/collection' => '/profile/collection',
        _ => null,
      },
      errorBuilder: (context, state) =>
          PendingScreen(title: 'Not found', note: 'No page at ${state.uri.path}. Use the tabs to continue.'),
      routes: [
        GoRoute(
            path: '/onboarding',
            builder: (_, _) => const PendingScreen(title: 'Welcome', note: 'Onboarding is not built yet.')),
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => AppShell(shell: shell),
          branches: [
            StatefulShellBranch(routes: [GoRoute(path: '/home', builder: (_, _) => const HomeScreen())]),
            StatefulShellBranch(routes: [
              GoRoute(path: '/learn', builder: (_, _) => const LearnScreen(), routes: [
                GoRoute(path: ':category', builder: (_, s) => LearnScreen(category: s.pathParameters['category'])),
              ]),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(path: '/campaigns', builder: (_, _) => const CampaignsScreen(), routes: [
                GoRoute(path: ':slug', builder: (_, s) => CampaignDetailScreen(slug: s.pathParameters['slug']!)),
              ]),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(path: '/compete', builder: (_, _) => const CompeteScreen(), routes: [
                GoRoute(path: 'daily', builder: (_, _) => const DailyScreen()),
                GoRoute(
                    path: 'leagues',
                    builder: (_, _) => const PendingScreen(
                        title: 'Leagues', note: 'League standings screen is not built yet. Season logic exists on the server.')),
                GoRoute(
                    path: 'battle/:id',
                    builder: (_, _) => const PendingScreen(
                        title: 'Battle', note: 'Ranked battles are disabled until enough content is reviewed.')),
              ]),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(path: '/profile', builder: (_, _) => const ProfileScreen(), routes: [
                GoRoute(path: 'collection', builder: (_, _) => const CollectionScreen()),
                GoRoute(
                    path: 'hall',
                    builder: (_, _) =>
                        const PendingScreen(title: 'Hall of Legends', note: 'Hall of Legends screens are not built yet.'),
                    routes: [
                      GoRoute(
                          path: ':roleId',
                          builder: (_, _) =>
                              const PendingScreen(title: 'Legend', note: 'Legend detail screen is not built yet.')),
                    ]),
                GoRoute(
                    path: 'mastery',
                    builder: (_, _) => const PendingScreen(title: 'Mastery', note: 'Mastery dashboard is not built yet.')),
              ]),
            ]),
          ],
        ),
        GoRoute(
            path: '/quiz/:sessionId',
            builder: (_, _) => const PendingScreen(title: 'Quiz', note: 'The question player is not built yet.')),
        GoRoute(
            path: '/results/:sessionId',
            builder: (_, _) => const PendingScreen(title: 'Results', note: 'The results screen is not built yet.')),
        GoRoute(
            path: '/countries/:iso2',
            builder: (_, s) => PendingScreen(
                title: 'Country', note: 'Country detail for ${s.pathParameters['iso2']} is not built yet.')),
        GoRoute(
            path: '/settings',
            builder: (_, _) => const PendingScreen(title: 'Settings', note: 'Settings screen is not built yet.')),
        GoRoute(
            path: '/premium',
            builder: (_, _) => const PendingScreen(title: 'Premium', note: 'Premium is not built yet.')),
      ],
    );

class GeoMasterApp extends StatefulWidget {
  const GeoMasterApp({super.key, this.initialLocation = '/home'});
  final String initialLocation;

  @override
  State<GeoMasterApp> createState() => _GeoMasterAppState();
}

class _GeoMasterAppState extends State<GeoMasterApp> {
  late final GoRouter _router = buildRouter(initialLocation: widget.initialLocation);

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
        title: 'GeoMaster',
        debugShowCheckedModeBanner: false,
        // Game show (dark) is the default (style guide §0). Playful (light) is wired for user_settings.theme.
        theme: GeoTheme.light(),
        darkTheme: GeoTheme.dark(),
        themeMode: ThemeMode.dark,
        routerConfig: _router,
      );
}
