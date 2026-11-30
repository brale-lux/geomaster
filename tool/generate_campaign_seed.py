#!/usr/bin/env python3
"""Generate v1.4 Explorer Campaign artefacts from content/campaigns/explorer_campaigns_v1.json.

Outputs (all deterministic, checked in CI with `git diff --exit-code`):
  supabase/migrations/20261130000710_v14_seed_campaigns.sql  idempotent seed
  app/assets/data/campaigns_preview.json                      offline preview data for the Flutter app
  reports/CAMPAIGN_CONTENT_GAP.csv / .md                      content gap report (v1.4 §5)

Usage: python3 -I tool/generate_campaign_seed.py
"""
from __future__ import annotations

import csv
import io
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PLAN = ROOT / "content/campaigns/explorer_campaigns_v1.json"
BANK = ROOT / "content/raw/geomaster-test-2026-11-plus20/GeoMaster_520_Test_Questions.json"
SQL_OUT = ROOT / "supabase/migrations/20261130000710_v14_seed_campaigns.sql"
APP_OUT = ROOT / "app/assets/data/campaigns_preview.json"
CSV_OUT = ROOT / "reports/CAMPAIGN_CONTENT_GAP.csv"
MD_OUT = ROOT / "reports/CAMPAIGN_CONTENT_GAP.md"

CATEGORIES = {
    "geography_nature", "history_civilizations", "economics_trade", "politics_world_affairs",
    "space_astronomy", "explorers_pioneers_discoverers", "connected_world",
}
CERTAINTY = {"documented", "approximate", "disputed"}
BASIS = {"documented", "account_only", "disputed", "later_retelling"}
CAMPAIGN_BADGES = {
    "marco_polo": ("Khanbaliq Envoy", "Completed the Marco Polo campaign from Venice to Khanbaliq and home."),
    "christopher_columbus": ("Atlantic Crossings Historian", "Completed the Columbus campaign, including its consequences for the Caribbean."),
    "ibn_battuta": ("Rihla Companion", "Completed Ibn Battuta's journeys across Afro-Eurasia."),
    "zheng_he": ("Treasure Fleet Navigator", "Completed the voyages of Zheng He's treasure fleets."),
    "ferdinand_magellan": ("Circumnavigation Chronicler", "Completed the Magellan–Elcano expedition around the world."),
    "vasco_da_gama": ("Monsoon Route Navigator", "Completed Vasco da Gama's sea route to India."),
    "james_cook": ("Pacific Voyages Historian", "Completed James Cook's Pacific voyages and their encounters."),
}
DEFAULT_QUESTIONS_PER_LEVEL = 5
# historical_people.display_name for each campaign person (existing Hall rows + plan's new people).
PERSON_NAMES = {
    "marco_polo": "Marco Polo", "ibn_battuta": "Ibn Battuta", "zheng_he": "Zheng He",
    "ferdinand_magellan": "Ferdinand Magellan", "christopher_columbus": "Christopher Columbus",
    "vasco_da_gama": "Vasco da Gama", "james_cook": "James Cook",
}


def q(value) -> str:
    """SQL literal."""
    if value is None:
        return "null"
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return repr(value)
    return "'" + str(value).replace("'", "''") + "'"


def arr(values) -> str:
    return "array[" + ", ".join(q(v) for v in values) + "]::text[]" if values else "'{}'::text[]"


def validate(plan: dict, bank_ids: set[str]) -> None:
    errors = []
    slugs = [c["slug"] for c in plan["campaigns"]]
    if len(set(slugs)) != len(slugs):
        errors.append("duplicate campaign slug")
    starters = [c["slug"] for c in plan["campaigns"] if c["is_starter"]]
    if sorted(starters) != sorted(plan["unlock_policy"]["starters"]) or len(starters) != 3:
        errors.append(f"starter mismatch: {starters}")
    for c in plan["campaigns"]:
        numbers = []
        for ch in c["chapters"]:
            for lv in ch["levels"]:
                numbers.append(lv["number"])
                where = f'{c["slug"]}/{lv["slug"]}'
                if lv["node"]["certainty"] not in CERTAINTY:
                    errors.append(f"{where}: certainty")
                if lv["narrative_basis"] not in BASIS:
                    errors.append(f"{where}: narrative_basis")
                if not lv["categories"] or set(lv["categories"]) - CATEGORIES:
                    errors.append(f"{where}: categories {lv['categories']}")
                if not -90 <= lv["node"]["lat"] <= 90 or not -180 <= lv["node"]["lon"] <= 180:
                    errors.append(f"{where}: coordinates")
                if lv["end_year"] < lv["start_year"]:
                    errors.append(f"{where}: years")
                for ext in lv["candidate_questions"]:
                    if ext not in bank_ids:
                        errors.append(f"{where}: unknown question {ext}")
                for word in ("discovered", "discovery of"):
                    if word in lv["story"].lower():
                        errors.append(f"{where}: avoid unqualified '{word}' in story")
        if numbers and numbers != list(range(1, len(numbers) + 1)):
            errors.append(f'{c["slug"]}: level numbers must be 1..N in chapter order, got {numbers}')
        if c["content_status"] == "level_slots_draft" and len(numbers) != c["planned_level_count"]:
            errors.append(f'{c["slug"]}: {len(numbers)} level slots but planned {c["planned_level_count"]}')
    mp = next(c for c in plan["campaigns"] if c["slug"] == "marco_polo")
    if len(mp["chapters"]) != 5 or sum(len(ch["levels"]) for ch in mp["chapters"]) != 25:
        errors.append("Marco Polo must have 5 chapters and 25 level slots (v1.4 §4.1)")
    for rule in plan["unlock_policy"]["rules"]:
        for group in rule["any_of"]:
            for s in group:
                if s not in slugs:
                    errors.append(f"unlock rule references unknown campaign {s}")
    for p in plan["new_historical_people"]:
        if PERSON_NAMES.get(p["slug"]) != p["display_name"]:
            errors.append(f'PERSON_NAMES mismatch for {p["slug"]}')
    if errors:
        sys.exit("plan validation failed:\n  " + "\n  ".join(errors))


def build_sql(plan: dict) -> str:
    out = io.StringIO()
    w = out.write
    w("-- GeoMaster 1.4 / 0710: Explorer Campaign seed. GENERATED by tool/generate_campaign_seed.py from\n")
    w("-- content/campaigns/explorer_campaigns_v1.json. Do not edit by hand. Idempotent; all content is DRAFT.\n\n")

    w("-- Three explorers not yet in the Hall of Legends catalogue (campaign-only people; no rank/guide roles).\n")
    for p in plan["new_historical_people"]:
        w("insert into public.historical_people (slug, display_name, lifespan_label, era_label, historical_region,\n")
        w("  contribution_summary, biography, source_notes) values (\n")
        w(f'  {q(p["slug"])}, {q(p["display_name"])}, {q(p["lifespan_label"])}, {q(p["era_label"])},\n')
        w(f'  {q(p["historical_region"])}, {q(p["contribution_summary"])},\n  {q(p["biography"])},\n')
        w(f'  {q(p["source_notes"])})\non conflict (slug) do nothing;\n')
    w("\n")

    pv = plan["plan_version"]
    for c in plan["campaigns"]:
        cs = c["slug"]
        w(f"-- ---------------------------------------------------------------- {cs}\n")
        w("insert into public.explorer_campaigns (slug, historical_person_id, title, date_label, start_year, end_year,\n")
        w("  overview, route_summary, perspective_note, reference_list, is_starter, sort_order, planned_level_count,\n")
        w("  content_status, plan_version)\n")
        w(f'select {q(cs)}, p.id, {q(c["title"])}, {q(c["date_label"])}, {c["start_year"]}, {c["end_year"]},\n')
        w(f'  {q(c["overview"])},\n  {q(c["route_summary"])},\n  {q(c.get("perspective_note"))},\n')
        w(f'  {arr(c["references"])}, {q(c["is_starter"])}, {c["sort_order"]}, {c["planned_level_count"]},\n')
        w(f'  {q(c["content_status"])}, {q(pv)}\n')
        w(f'from public.historical_people p where p.slug = {q(c["person_slug"])}\non conflict (slug) do nothing;\n')
        for ref in c["references"]:
            w("insert into public.campaign_level_sources (campaign_id, citation, status)\n")
            w(f"select c.id, {q(ref)}, 'unverified_reference' from public.explorer_campaigns c where c.slug = {q(cs)}\n")
            w("  and not exists (select 1 from public.campaign_level_sources s where s.campaign_id = c.id\n")
            w(f"                  and s.citation = {q(ref)});\n")

        for ch in c["chapters"]:
            planned = len(ch["levels"]) or ch.get("planned_levels", 0)
            w("insert into public.campaign_chapters (campaign_id, chapter_number, slug, title, introduction, route_segment,\n")
            w("  recap, planned_level_count)\n")
            w(f'select c.id, {ch["number"]}, {q(ch["slug"])}, {q(ch["title"])}, {q(ch["intro"])}, {q(ch["route_segment"])},\n')
            w(f'  {q(ch["recap"] or None)}, {planned}\n')
            w(f"from public.explorer_campaigns c where c.slug = {q(cs)}\non conflict (campaign_id, chapter_number) do nothing;\n")

            for lv in ch["levels"]:
                n = lv["node"]
                node_slug = f'n{lv["number"]:02d}_{lv["slug"]}'
                desc = (f'{n["label"]}, {n["region"]}. Location {n["certainty"]}. {lv["timeframe"]}.')
                w("insert into public.campaign_map_nodes (campaign_id, slug, label, region_label, lat, lon, certainty,\n")
                w("  accessible_description)\n")
                w(f'select c.id, {q(node_slug)}, {q(n["label"])}, {q(n["region"])}, {n["lat"]}, {n["lon"]}, {q(n["certainty"])},\n')
                w(f"  {q(desc)}\nfrom public.explorer_campaigns c where c.slug = {q(cs)}\n")
                w("on conflict (campaign_id, slug) do nothing;\n")
                w("insert into public.campaign_levels (campaign_id, chapter_id, level_number, slug, title, map_node_id,\n")
                w("  timeframe_label, start_year, end_year, story_passage, learning_objectives, narrative_basis, question_count)\n")
                w(f'select c.id, ch.id, {lv["number"]}, {q(lv["slug"])}, {q(lv["title"])}, n.id,\n')
                w(f'  {q(lv["timeframe"])}, {lv["start_year"]}, {lv["end_year"]},\n  {q(lv["story"])},\n')
                w(f'  {arr(lv["objectives"])}, {q(lv["narrative_basis"])}, {DEFAULT_QUESTIONS_PER_LEVEL}\n')
                w("from public.explorer_campaigns c\n")
                w(f'join public.campaign_chapters ch on ch.campaign_id = c.id and ch.chapter_number = {ch["number"]}\n')
                w(f"join public.campaign_map_nodes n on n.campaign_id = c.id and n.slug = {q(node_slug)}\n")
                w(f"where c.slug = {q(cs)}\non conflict (campaign_id, level_number) do nothing;\n")
                for i, cat in enumerate(lv["categories"]):
                    w("insert into public.campaign_level_categories (level_id, category_slug, is_primary)\n")
                    w(f"select l.id, {q(cat)}, {q(i == 0)} from public.campaign_levels l\n")
                    w(f"join public.explorer_campaigns c on c.id = l.campaign_id where c.slug = {q(cs)} and l.slug = {q(lv['slug'])}\n")
                    w("on conflict do nothing;\n")
                for ext in lv["candidate_questions"]:
                    w("insert into public.content_seed_question_links (link_kind, campaign_slug, level_slug, external_id, plan_version)\n")
                    w(f"values ('campaign_level', {q(cs)}, {q(lv['slug'])}, {q(ext)}, {q(pv)}) on conflict do nothing;\n")
        w("\n")

    # Badges and reward definitions (policy campaign_rewards v1).
    rp = plan["reward_policy"]
    w("-- Campaign collectibles: badge_definitions only (never Hall of Legends trophies).\n")
    for c in plan["campaigns"]:
        name, desc = CAMPAIGN_BADGES[c["slug"]]
        slug = f'cmp_{c["slug"]}_complete'
        w("insert into public.badge_definitions (slug, name, description, criteria, badge_kind, sort_order)\n")
        w(f"values ({q(slug)}, {q(name)}, {q(desc)},\n")
        w(f"  jsonb_build_object('type', 'campaign_complete', 'campaign_slug', {q(c['slug'])}), 'campaign_complete', {c['sort_order'] * 100})\n")
        w("on conflict (slug) do update set name = excluded.name, description = excluded.description;\n")
        for ch in c["chapters"]:
            cslug = f'cmp_{c["slug"]}_ch{ch["number"]}'
            w("insert into public.badge_definitions (slug, name, description, criteria, badge_kind, sort_order)\n")
            w(f'values ({q(cslug)}, {q(ch["title"])}, {q("Chapter " + str(ch["number"]) + " of " + c["title"] + ".")},\n')
            w(f"  jsonb_build_object('type', 'campaign_chapter', 'campaign_slug', {q(c['slug'])}, 'chapter', {ch['number']}),\n")
            w(f"  'campaign_chapter', {c['sort_order'] * 100 + ch['number']})\n")
            w("on conflict (slug) do update set name = excluded.name, description = excluded.description;\n")
            w("insert into public.campaign_reward_definitions (policy_version_id, campaign_id, chapter_id, award_type, badge_slug)\n")
            w(f"select active_policy_id('campaign_rewards'), c.id, ch.id, 'chapter_badge', {q(cslug)}\n")
            w("from public.explorer_campaigns c join public.campaign_chapters ch on ch.campaign_id = c.id\n")
            w(f"where c.slug = {q(c['slug'])} and ch.chapter_number = {ch['number']}\n")
            w("on conflict do nothing;\n")
        w("insert into public.campaign_reward_definitions (policy_version_id, campaign_id, award_type, badge_slug, amount)\n")
        w(f"select active_policy_id('campaign_rewards'), c.id, r.t, r.b, r.a from public.explorer_campaigns c,\n")
        w(f"  (values ('campaign_badge', {q(slug)}, null::int), ('campaign_xp', null, {rp['campaign_xp']}),\n")
        w(f"          ('campaign_geopoints', null, {rp['campaign_geopoints']})) as r(t, b, a)\n")
        w(f"where c.slug = {q(c['slug'])}\non conflict do nothing;\n")
    w("\n")

    w("-- Unlock rules (policy campaign_unlocks v1). Each any_of entry is one rule group.\n")
    for s in plan["unlock_policy"]["starters"]:
        w("insert into public.campaign_unlock_rules (policy_version_id, target_campaign_id, rule_group, rule_type)\n")
        w(f"select active_policy_id('campaign_unlocks'), c.id, 1, 'starter' from public.explorer_campaigns c where c.slug = {q(s)}\n")
        w("on conflict do nothing;\n")
    for rule in plan["unlock_policy"]["rules"]:
        for g, group in enumerate(rule["any_of"], start=1):
            for req in group:
                w("insert into public.campaign_unlock_rules (policy_version_id, target_campaign_id, rule_group, rule_type,\n")
                w("  requires_campaign_id)\n")
                w(f"select active_policy_id('campaign_unlocks'), t.id, {g}, 'campaign_completed', r.id\n")
                w("from public.explorer_campaigns t, public.explorer_campaigns r\n")
                w(f"where t.slug = {q(rule['target'])} and r.slug = {q(req)}\non conflict do nothing;\n")
    return out.getvalue()


def bank_index() -> dict[str, dict]:
    data = json.loads(BANK.read_text(encoding="utf-8"))
    return {x["id"]: x for x in data["questions"]}


def gap_rows(plan: dict, bank: dict[str, dict]) -> list[dict]:
    rows = []
    for c in plan["campaigns"]:
        for ch in c["chapters"]:
            if ch["levels"]:
                for lv in ch["levels"]:
                    cands = lv["candidate_questions"]
                    approved = sum(1 for e in cands if bank[e]["review_status"] == "approved")
                    rows.append({
                        "campaign": c["slug"], "chapter": ch["number"], "level": lv["number"], "level_slug": lv["slug"],
                        "title": lv["title"], "map_node": lv["node"]["label"], "node_certainty": lv["node"]["certainty"],
                        "narrative_basis": lv["narrative_basis"], "timeframe": lv["timeframe"],
                        "questions_required": DEFAULT_QUESTIONS_PER_LEVEL,
                        "existing_draft_candidates": len(cands), "existing_approved": approved,
                        "new_questions_needed": max(DEFAULT_QUESTIONS_PER_LEVEL - approved, 0),
                        "candidate_ids": " ".join(cands),
                        "map_asset": "placeholder: no licensed basemap; coordinates need review",
                        "story_status": "draft_unverified", "sources": "unverified_reference (campaign-level list only)",
                    })
            else:
                rows.append({
                    "campaign": c["slug"], "chapter": ch["number"], "level": "", "level_slug": "(outline only)",
                    "title": ch["title"], "map_node": ch["route_segment"], "node_certainty": "not yet researched",
                    "narrative_basis": "not yet researched", "timeframe": "",
                    "questions_required": ch.get("planned_levels", 0) * DEFAULT_QUESTIONS_PER_LEVEL,
                    "existing_draft_candidates": 0, "existing_approved": 0,
                    "new_questions_needed": ch.get("planned_levels", 0) * DEFAULT_QUESTIONS_PER_LEVEL,
                    "candidate_ids": "", "map_asset": "not started",
                    "story_status": f'outline only: {ch.get("planned_levels", 0)} level slots to design with sources',
                    "sources": "unverified_reference (campaign-level list only)",
                })
    return rows


def build_csv(rows: list[dict]) -> str:
    out = io.StringIO()
    wr = csv.DictWriter(out, fieldnames=list(rows[0].keys()), lineterminator="\n")
    wr.writeheader()
    wr.writerows(rows)
    return out.getvalue()


def build_md(plan: dict, rows: list[dict]) -> str:
    lines = ["# Explorer Campaign content gap report (v1.4 §5)", "",
             f"Generated by `tool/generate_campaign_seed.py` from `{PLAN.relative_to(ROOT)}` "
             f"(plan `{plan['plan_version']}`). Per-level detail: `reports/CAMPAIGN_CONTENT_GAP.csv`.", "",
             "**Summary.** The 520-question draft bank cannot populate historically sequenced campaign levels: only a handful "
             "of questions touch these explorers' routes, and all 520 are `draft_unverified`, so **0 approved questions** "
             "exist for any level. No campaign level is reward-bearing until new questions are written, sourced and approved. "
             "Draft candidates are linked as `candidate` so testers can play levels in sandbox mode.", "",
             "| Campaign | Chapters | Level slots | Planned levels | Draft candidate links | Approved | New questions needed | Disputed/approximate nodes |",
             "|---|---:|---:|---:|---:|---:|---:|---:|"]
    for c in plan["campaigns"]:
        rs = [r for r in rows if r["campaign"] == c["slug"]]
        slots = sum(len(ch["levels"]) for ch in c["chapters"])
        lines.append("| {} | {} | {} | {} | {} | {} | {} | {} |".format(
            c["title"], len(c["chapters"]), slots, c["planned_level_count"],
            sum(r["existing_draft_candidates"] for r in rs), sum(r["existing_approved"] for r in rs),
            sum(r["new_questions_needed"] for r in rs),
            sum(1 for r in rs if r["node_certainty"] in ("approximate", "disputed"))))
    total_needed = sum(r["new_questions_needed"] for r in rows)
    lines += ["", f"**Total new questions needed for the full catalogue at {DEFAULT_QUESTIONS_PER_LEVEL} per level: {total_needed}.**", "",
              "## What each level still needs", "",
              "1. 5–10 new route-specific questions with new stable IDs (never overwrite GM-0001–GM-0520), each with a primary category, explanation, time frame and verified citation.",
              "2. Editor check of the story passage, dates and `narrative_basis` (documented / account only / disputed).",
              "3. Coordinate review against historical route scholarship (`campaign_map_nodes.coordinate_review`).",
              "4. Licensed basemap and illustrated route segment per chapter (currently clearly marked placeholders).",
              "5. Per-level source citations (`campaign_level_sources`), replacing the campaign-level suggested references.",
              "6. Editor confirmation of each question link (`link_status = confirmed`) and approval of level and campaign.", "",
              "## Narratives flagged as disputed", ""]
    for r in rows:
        if r["narrative_basis"] == "disputed":
            lines.append(f'- {r["campaign"]} L{r["level"]} {r["title"]} ({r["timeframe"]})')
    lines += ["", "## Review queue", "",
              "All 69 level slots (Marco Polo 25, Columbus 20, Ibn Battuta 24) start as `draft_unverified`; "
              "Zheng He, Magellan, Vasco da Gama and Cook are chapter outlines only, by design (v1.4 §4.1).", ""]
    return "\n".join(lines)


def build_app(plan: dict) -> dict:
    return {
        "plan_version": plan["plan_version"],
        "notice": "Offline preview data generated from the draft content plan. Not production content.",
        "unlock_policy": plan["unlock_policy"],
        "reward_policy": {k: v for k, v in plan["reward_policy"].items() if k != "note"},
        "campaigns": [{
            "slug": c["slug"], "title": c["title"], "person_name": PERSON_NAMES[c["person_slug"]],
            "date_label": c["date_label"], "is_starter": c["is_starter"],
            "overview": c["overview"], "route_summary": c["route_summary"], "perspective_note": c.get("perspective_note"),
            "planned_level_count": c["planned_level_count"], "content_status": c["content_status"],
            "badge_name": CAMPAIGN_BADGES[c["slug"]][0],
            "chapters": [{
                "number": ch["number"], "title": ch["title"], "route_segment": ch["route_segment"],
                "planned_levels": len(ch["levels"]) or ch.get("planned_levels", 0),
                "levels": [{"number": lv["number"], "title": lv["title"], "timeframe": lv["timeframe"],
                            "node": lv["node"], "narrative_basis": lv["narrative_basis"], "story": lv["story"]}
                           for lv in ch["levels"]],
            } for ch in c["chapters"]],
        } for c in plan["campaigns"]],
    }


def main() -> None:
    plan = json.loads(PLAN.read_text(encoding="utf-8"))
    bank = bank_index()
    validate(plan, set(bank))
    SQL_OUT.write_text(build_sql(plan), encoding="utf-8")
    APP_OUT.parent.mkdir(parents=True, exist_ok=True)
    APP_OUT.write_text(json.dumps(build_app(plan), ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    rows = gap_rows(plan, bank)
    CSV_OUT.write_text(build_csv(rows), encoding="utf-8")
    MD_OUT.write_text(build_md(plan, rows), encoding="utf-8")
    print(f"wrote {SQL_OUT.relative_to(ROOT)}, {APP_OUT.relative_to(ROOT)}, {CSV_OUT.relative_to(ROOT)}, {MD_OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
