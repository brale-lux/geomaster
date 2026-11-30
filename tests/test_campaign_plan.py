"""v1.4 campaign content plan: structure and editorial guard rails (runs without a database)."""
import importlib.util
import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("gen", ROOT / "tool/generate_campaign_seed.py")
gen = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gen)


class CampaignPlanTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.plan = json.loads(gen.PLAN.read_text(encoding="utf-8"))
        cls.bank = gen.bank_index()

    def test_plan_validates(self):
        gen.validate(self.plan, set(self.bank))  # exits on failure

    def test_catalogue_and_starters(self):
        slugs = [c["slug"] for c in self.plan["campaigns"]]
        self.assertEqual(slugs, ["marco_polo", "christopher_columbus", "ibn_battuta", "zheng_he",
                                 "ferdinand_magellan", "vasco_da_gama", "james_cook"])
        self.assertEqual(self.plan["unlock_policy"]["starters"], ["marco_polo", "christopher_columbus", "ibn_battuta"])
        for target in ("zheng_he", "ferdinand_magellan"):
            rule = next(r for r in self.plan["unlock_policy"]["rules"] if r["target"] == target)
            self.assertEqual(rule["any_of"], [["marco_polo"], ["christopher_columbus"], ["ibn_battuta"]])

    def test_marco_polo_25_ordered_levels(self):
        mp = self.plan["campaigns"][0]
        self.assertEqual([len(ch["levels"]) for ch in mp["chapters"]], [5, 5, 5, 5, 5])
        self.assertEqual([lv["number"] for ch in mp["chapters"] for lv in ch["levels"]], list(range(1, 26)))
        years = [lv["start_year"] for ch in mp["chapters"] for lv in ch["levels"]]
        self.assertLessEqual(years[0], years[-1])

    def test_locked_explorers_are_outlines(self):
        for c in self.plan["campaigns"][3:]:
            self.assertEqual(c["content_status"], "outline_only")
            self.assertTrue(all(not ch["levels"] for ch in c["chapters"]), c["slug"])

    def test_perspective_and_wording(self):
        columbus = self.plan["campaigns"][1]
        self.assertIn("Taíno", columbus["overview"])
        self.assertIn("discovered", columbus["perspective_note"])  # the note forbids the framing
        for c in self.plan["campaigns"]:
            for ch in c["chapters"]:
                for lv in ch["levels"]:
                    self.assertNotIn("discovered", lv["story"].lower(), lv["slug"])

    def test_original_ids_untouched(self):
        ids = sorted(self.bank)
        self.assertEqual(len(ids), 520)
        self.assertEqual(ids[0], "GM-0001")
        self.assertEqual(ids[-1], "GM-0520")
        self.assertTrue(all(q["review_status"] == "draft_unverified" for q in self.bank.values()))


if __name__ == "__main__":
    unittest.main()
