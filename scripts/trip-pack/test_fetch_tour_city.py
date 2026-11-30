import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import fetch_tour_city as f


def raw(**changes):
    """TourAPI `areaBasedList2` 응답 한 건의 모양(가짜 값, 시험용)."""
    row = {
        "contentid": "123456", "title": "예시 장소", "mapx": "10.5", "mapy": "20.5",
        "lclsSystm1": "NA", "lclsSystm2": "NA01", "lDongSignguCd": "13",
        "addr1": "가상시 가상구 예시로 1", "addr2": "", "tel": "00-000-0000",
        "cpyrhtDivCd": "Type1",
    }
    row.update(changes)
    return row


LEVEL1 = {"NA": "분류1", "FD": "분류5", "SH": "분류4", "AC": "분류6"}
LEVEL2 = {"NA01": "하위1", "FD05": "하위5", "SH01": "하위4A", "SH04": "하위4B"}
DISTRICTS = {"13": "가상구"}


class ToItemTests(unittest.TestCase):
    def item(self, row, spec=None):
        return f.to_item(row, spec or {"category": "sight"}, DISTRICTS, LEVEL1, LEVEL2, "2026-11-30")

    def test_maps_fields_and_provenance(self):
        item = self.item(raw())
        self.assertEqual(item["id"], "tour-123456")
        self.assertEqual(item["nameKo"], "예시 장소")
        self.assertEqual(item["area"], "가상구")
        self.assertEqual(item["lat"], 20.5)
        self.assertEqual(item["source"], "tour_api")
        self.assertEqual(item["checkedBy"], "tour-api")
        self.assertEqual(item["checkedAt"], "2026-11-30")
        self.assertTrue(item["sourceURL"].startswith("https://"))
        self.assertEqual(item["tags"], ["분류1", "하위1"])
        self.assertNotIn("photo", item, "firstimage는 http라 넣지 않는다")

    def test_missing_or_zero_coordinates_are_dropped(self):
        self.assertIsNone(self.item(raw(mapy="")))
        self.assertIsNone(self.item(raw(mapx="0", mapy="0")))
        self.assertIsNone(self.item(raw(title="")))

    def test_copyright_types_other_than_public_use_are_dropped(self):
        self.assertIsNone(self.item(raw(cpyrhtDivCd="Type2")))
        self.assertIsNotNone(self.item(raw(cpyrhtDivCd="Type1")))
        self.assertIsNotNone(self.item(raw(cpyrhtDivCd="")))

    def test_cafe_and_shop_are_split_by_subcategory(self):
        cafe = self.item(raw(lclsSystm1="FD", lclsSystm2="FD05"), {"category": "restaurant", "cafe": "FD05"})
        self.assertEqual(cafe["category"], "cafe")
        meal = self.item(raw(lclsSystm1="FD", lclsSystm2="FD01"), {"category": "restaurant", "cafe": "FD05"})
        self.assertEqual(meal["category"], "restaurant")
        spec = {"category": "shop", "only": {"SH01"}}
        self.assertIsNotNone(self.item(raw(lclsSystm1="SH", lclsSystm2="SH01"), spec))
        self.assertIsNone(self.item(raw(lclsSystm1="SH", lclsSystm2="SH04"), spec))

    def test_area_falls_back_to_address_and_phone_shape_is_checked(self):
        item = self.item(raw(lDongSignguCd="999"))
        self.assertEqual(item["area"], "가상구")
        self.assertNotIn("phone", self.item(raw(tel="문의")))

    def test_extra_address_is_merged_once(self):
        item = self.item(raw(addr1="가상시 가상구 예시로 1", addr2="2층"))
        self.assertEqual(item["address"], "가상시 가상구 예시로 1 2층")
        item = self.item(raw(addr1="가상시 가상구 예시로 1", addr2="(예시동)"))
        self.assertEqual(item["address"], "가상시 가상구 예시로 1 (예시동)")


if __name__ == "__main__":
    unittest.main()
