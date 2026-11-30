import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geomaster/data/models.dart';
import 'package:geomaster/data/repository.dart';

/// The client mirrors the server's unlock rules only for offline previews; these cases are the same
/// as tests/sql/90_v14_campaigns.sql so the two cannot drift silently.
void main() {
  final catalog = CampaignCatalog.fromJson(
      jsonDecode(File('assets/data/campaigns_preview.json').readAsStringSync()) as Map<String, dynamic>);
  final policy = catalog.policy;

  test('three starters at onboarding', () {
    expect(policy.unlocked({}), {'marco_polo', 'christopher_columbus', 'ibn_battuta'});
  });

  test('any one starter unlocks Zheng He and Magellan, and nothing else', () {
    for (final s in ['marco_polo', 'christopher_columbus', 'ibn_battuta']) {
      expect(policy.unlocked({s}).difference(policy.starters.toSet()), {'zheng_he', 'ferdinand_magellan'}, reason: s);
    }
  });

  test('further explorers follow explicit dependencies', () {
    expect(policy.unlocked({'marco_polo', 'zheng_he'}), contains('vasco_da_gama'));
    expect(policy.unlocked({'marco_polo', 'zheng_he'}), isNot(contains('james_cook')));
    expect(policy.unlocked({'marco_polo', 'ferdinand_magellan'}), containsAll(['vasco_da_gama', 'james_cook']));
  });

  test('requirement texts match the server wording', () {
    expect(PreviewRepository.requirementText(catalog, 'marco_polo'), 'Unlocked from the start');
    expect(PreviewRepository.requirementText(catalog, 'zheng_he'),
        'Complete any one of these campaigns: Marco Polo, Christopher Columbus, Ibn Battuta');
    expect(PreviewRepository.requirementText(catalog, 'james_cook'), 'Complete the Ferdinand Magellan campaign');
  });

  test('Marco Polo: 5 chapters and 25 ordered level slots', () {
    final mp = catalog.bySlug('marco_polo')!;
    expect(mp.chapters, hasLength(5));
    expect([for (final c in mp.chapters) c.levels.length], [5, 5, 5, 5, 5]);
    expect([for (final c in mp.chapters) ...c.levels.map((l) => l.number)], List.generate(25, (i) => i + 1));
  });

  test('locked candidates are outlines only (no invented levels)', () {
    for (final s in ['zheng_he', 'ferdinand_magellan', 'vasco_da_gama', 'james_cook']) {
      expect(catalog.bySlug(s)!.levelSlotCount, 0, reason: s);
      expect(catalog.bySlug(s)!.contentStatus, 'outline_only');
    }
  });
}
