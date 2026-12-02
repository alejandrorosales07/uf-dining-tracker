from datetime import date
import unittest
from unittest.mock import patch

from scripts import sync_menus


class SyncMenusTests(unittest.TestCase):
    def setUp(self):
        self.day = date(2026, 11, 30)
        self.location = {"id": "venue"}
        self.checked_at = "2026-11-30T10:17:00+00:00"

    def test_preserves_missing_values_and_vendor_qualifiers(self):
        item = sync_menus.normalize_item({
            "name": " Potato  Salad ",
            "portion": "3 ounce",
            "nutrients": [
                {"name": "Protein (g)", "value": "less than 1 gram", "valueNumeric": "1"},
                {"name": "Total Carbohydrates (g)", "value": "0"},
                {"name": "Total Fat (g)", "value": "–", "valueNumeric": "0"},
            ],
        }, "Sides")
        self.assertEqual(item["name"], "Potato Salad")
        self.assertEqual(item["protein"], 1)
        self.assertEqual(item["qualifiers"]["protein"], "<1")
        self.assertEqual(item["carbs"], 0)
        self.assertIsNone(item["fat"])

    @patch.object(sync_menus, "get_json")
    def test_refuses_a_response_for_the_wrong_date(self, get_json):
        get_json.return_value = {"date": "2026-11-29", "periods": []}
        previous = {"periods": [{"id": "lunch", "name": "Lunch", "items": [{"name": "Rice"}]}]}
        menu, errors = sync_menus.fetch_menu(self.location, self.day, previous, {}, self.checked_at)
        self.assertEqual(menu["status"], "stale")
        self.assertEqual(menu["periods"], previous["periods"])
        self.assertTrue(errors)

    @patch.object(sync_menus, "get_json")
    def test_loads_dynamic_periods_and_preserves_a_failed_period(self, get_json):
        get_json.side_effect = [
            {
                "date": self.day.isoformat(),
                "periods": [{"id": "brunch", "name": "Brunch"}, {"id": "dinner", "name": "Dinner"}],
                "menu": {
                    "date": self.day.isoformat(),
                    "period": {"id": "brunch", "categories": [{"name": "Flat Top", "items": [{"name": "Eggs"}]}]},
                },
            },
            TimeoutError("timeout"),
        ]
        previous = {"periods": [{"id": "dinner", "name": "Dinner", "items": [{"name": "Rice"}]}]}
        menu, errors = sync_menus.fetch_menu(self.location, self.day, previous, {}, self.checked_at)
        self.assertEqual(menu["status"], "partial")
        self.assertEqual(menu["periods"][0]["items"][0]["name"], "Eggs")
        self.assertTrue(menu["periods"][1]["stale"])
        self.assertEqual(len(errors), 1)
        get_json.assert_called_with("/locations/venue/menu", date=self.day.isoformat(), period="dinner")

    @patch.object(sync_menus, "get_json")
    def test_published_closure_overrides_a_recurring_menu(self, get_json):
        rules = [
            {"type": "location", "days": [1], "start": "2026-11-30T05:00:00Z",
             "end": "2026-12-01T04:59:59Z", "startHour": 8, "endHour": 20},
            {"type": "closed", "days": [], "start": "2026-11-30T05:00:00Z",
             "end": "2026-12-01T04:59:59Z"},
        ]
        hours = sync_menus.hours_for_date(rules, self.day)
        menu, _ = sync_menus.fetch_menu(self.location, self.day, {}, hours, self.checked_at)
        self.assertEqual(menu["status"], "closed")
        get_json.assert_not_called()

    @patch.object(sync_menus, "get_json")
    def test_broward_uses_dated_public_feed_with_lunch_nutrition(self, get_json):
        day = self.day.isoformat()
        get_json.side_effect = [
            {
                "status": "success", "closed": False,
                "periods": [{"id": "am", "name": "Breakfast"}, {"id": "pm", "name": "Lunch"}],
                "menu": {"date": day, "periods": {
                    "id": "am", "categories": [{"name": "Grill", "items": [{"name": "Eggs"}]}],
                }},
            },
            {
                "status": "success",
                "menu": {"date": day, "periods": {
                    "id": "pm",
                    "categories": [{"name": "Carved & Crafted", "items": [{
                        "name": "Roast Chicken", "portion": "4 oz", "calories": "210",
                        "nutrients": [{"name": "Protein (g)", "value_numeric": "30"}],
                    }]}],
                }},
            },
        ]
        menu, errors = sync_menus.fetch_menu({"id": sync_menus.BROWARD_ID}, self.day, {}, {}, self.checked_at)
        self.assertEqual(errors, [])
        self.assertEqual(menu["status"], "ready")
        lunch = menu["periods"][1]["items"][0]
        self.assertEqual((lunch["name"], lunch["portion"], lunch["calories"], lunch["protein"]),
                         ("Roast Chicken", "4 oz", 210, 30))
        get_json.assert_called_with(f"/v1/location/{sync_menus.BROWARD_ID}/periods/pm",
                                    base_url=sync_menus.BROWARD_MENU_URL, platform=0, date=day)

    @patch.object(sync_menus, "get_json")
    def test_broward_preserves_valid_same_day_lunch_when_period_id_changes(self, get_json):
        day = self.day.isoformat()
        get_json.side_effect = [
            {
                "status": "success",
                "periods": [{"id": "new-lunch", "name": "Lunch"}],
                "menu": {"date": day, "periods": {}},
            },
            {"status": "success", "menu": {"date": "2026-11-29", "periods": {"id": "new-lunch"}}},
        ]
        previous = {"periods": [{"id": "old-lunch", "name": "Lunch", "items": [{"name": "Rice"}]}]}
        menu, errors = sync_menus.fetch_menu({"id": sync_menus.BROWARD_ID}, self.day, previous, {}, self.checked_at)
        self.assertEqual(menu["status"], "partial")
        self.assertEqual(menu["periods"], [{
            "id": "new-lunch", "name": "Lunch", "items": [{"name": "Rice"}], "stale": True
        }])
        self.assertIn("Expected menu", errors[0])

    @patch.object(sync_menus, "get_json", side_effect=TimeoutError("timeout"))
    def test_broward_does_not_keep_the_repeated_placeholder_snapshot(self, get_json):
        items = [{"name": f"Dish {dish}", "station": f"Station {station}"}
                 for station in range(6) for dish in range(5)]
        previous = {"periods": [{"id": "lunch", "name": "Lunch", "items": items}]}
        menu, errors = sync_menus.fetch_menu({"id": sync_menus.BROWARD_ID}, self.day, previous, {}, self.checked_at)
        self.assertEqual(menu["status"], "unavailable")
        self.assertEqual(menu["periods"], [])
        self.assertEqual(errors, ["timeout"])
