import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geomaster/app.dart';
import 'package:geomaster/data/models.dart';
import 'package:geomaster/data/repository.dart';
import 'package:geomaster/ui/campaigns_screen.dart';
import 'package:geomaster/ui/screens.dart';
import 'package:material_ui/material_ui.dart';

Future<void> pumpApp(WidgetTester tester, {String at = '/home', Size size = const Size(400, 860)}) async {
  tester.view.physicalSize = size * tester.view.devicePixelRatio;
  addTearDown(tester.view.reset);
  // Pre-load the bundled preview data: real asset I/O does not complete inside the fake-async test zone.
  final catalog = CampaignCatalog.fromJson(
      jsonDecode(File('assets/data/campaigns_preview.json').readAsStringSync()) as Map<String, dynamic>);
  await tester.pumpWidget(ProviderScope(
    key: ValueKey(at),
    overrides: [repositoryProvider.overrideWithValue(PreviewRepository(preloadedCatalog: catalog))],
    child: GeoMasterApp(initialLocation: at),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('five destinations; Daily Challenge reachable from Home', (tester) async {
    await pumpApp(tester);
    for (final label in ['Home', 'Learn', 'Campaigns', 'Compete', 'Profile']) {
      expect(find.bySemanticsLabel('$label tab'), findsOneWidget, reason: label);
    }
    expect(find.byType(DailyEntryCard), findsOneWidget);
    expect(find.textContaining('MASTER THE WORLD · 0/195'), findsOneWidget);
    await tester.tap(find.byType(DailyEntryCard));
    await tester.pumpAndSettle();
    expect(find.byType(DailyScreen), findsOneWidget);
    expect(find.textContaining('Resets 00:00 UTC'), findsWidgets);
  });

  testWidgets('Daily Challenge reachable from Compete', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.bySemanticsLabel('Compete tab'));
    await tester.pumpAndSettle();
    expect(find.byType(CompeteScreen), findsOneWidget);
    expect(find.byType(DailyEntryCard), findsOneWidget);
  });

  testWidgets('campaign collection: all seven visible, three open, four locked with requirements', (tester) async {
    await pumpApp(tester, at: '/campaigns');
    final cards = tester.widgetList<CampaignCardView>(find.byType(CampaignCardView)).toList();
    expect(cards, hasLength(7));
    expect(cards.where((c) => !c.card.isLocked).map((c) => c.card.campaign.slug),
        ['marco_polo', 'christopher_columbus', 'ibn_battuta']);
    expect(cards.where((c) => c.card.isLocked), hasLength(4));
    final zheng = cards.singleWhere((c) => c.card.campaign.slug == 'zheng_he').card;
    expect(zheng.requirement, 'Complete any one of these campaigns: Marco Polo, Christopher Columbus, Ibn Battuta');
    expect(find.bySemanticsLabel(RegExp(r'^Zheng He campaign, Locked\..*Complete any one.*Double tap to preview')),
        findsOneWidget);
  });

  testWidgets('locked campaign is tappable and previewable', (tester) async {
    await pumpApp(tester, at: '/campaigns');
    final cook = find.bySemanticsLabel(RegExp(r'^James Cook campaign'));
    await tester.ensureVisible(cook);
    await tester.pumpAndSettle();
    await tester.tap(cook);
    await tester.pumpAndSettle();
    expect(find.textContaining('LOCKED · Complete the Ferdinand Magellan campaign'), findsOneWidget);
    expect(find.textContaining('Chapter outline only'), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('Chapter 1: Tahiti and the Transit of Venus'), 300,
        scrollable: find.byType(Scrollable).first);
  });

  testWidgets('Marco Polo detail: 5 chapters, route map, disputed levels labelled', (tester) async {
    await pumpApp(tester, at: '/campaigns/marco_polo');
    expect(find.textContaining('Draft level slots'), findsOneWidget);
    await tester.scrollUntilVisible(find.bySemanticsLabel(RegExp(r'^Route map with 25 stops in order: 1\. Venice')), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.scrollUntilVisible(find.textContaining('Chapter 5: Return and Legacy'), 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Chapter 1: Venice and Origins'), findsOneWidget);
    await tester.tap(find.textContaining('Chapter 3: The Mongol Empire and Kublai Khan'));
    await tester.pumpAndSettle();
    expect(find.text('The Siege of Xiangyang Claim'), findsOneWidget);
    expect(find.text('DISPUTED'), findsWidgets);
  });

  testWidgets('existing deep links resolve', (tester) async {
    for (final (path, type) in [
      ('/daily', DailyScreen),
      ('/compete/daily', DailyScreen),
      ('/profile/collection', CollectionScreen),
      ('/learn/space_astronomy', LearnScreen),
      ('/profile/hall', PendingScreen),
      ('/profile/hall/abc', PendingScreen),
      ('/countries/FR', PendingScreen),
      ('/quiz/123', PendingScreen),
      ('/results/123', PendingScreen),
      ('/compete/battle/1', PendingScreen),
      ('/compete/leagues', PendingScreen),
      ('/settings', PendingScreen),
      ('/premium', PendingScreen),
      ('/onboarding', PendingScreen),
    ]) {
      await pumpApp(tester, at: path);
      expect(find.byType(type), findsOneWidget, reason: path);
    }
  });

  testWidgets('learn map: five tiers, beginner open, later tiers locked with prerequisite', (tester) async {
    await pumpApp(tester, at: '/learn');
    expect(find.text('BEGINNER TIER'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^Geography & Nature: Beginner\. Available')), findsOneWidget);
    await tester.scrollUntilVisible(find.text('FOUNDATION TIER'), 300, scrollable: find.byType(Scrollable).first);
    await tester.scrollUntilVisible(
        find.bySemanticsLabel(RegExp(r'^Geography & Nature: Foundation\. Locked\. Requires Geography & Nature: Beginner')),
        200,
        scrollable: find.byType(Scrollable).first);
  });

  for (final path in ['/home', '/campaigns', '/campaigns/marco_polo', '/learn', '/compete/daily', '/profile']) {
    testWidgets('small phone at 200% text has no layout overflow: $path', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpApp(tester, at: path, size: const Size(320, 568));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('wide layout uses a navigation rail', (tester) async {
    await pumpApp(tester, size: const Size(1200, 800));
    expect(find.byType(NavigationRail), findsOneWidget);
  });
}
