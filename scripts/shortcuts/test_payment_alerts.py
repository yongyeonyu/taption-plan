"""금융 앱 확대 시 기존 자동화와 수신 동작을 보존하는지 검증한다."""
import copy
import unittest

import payment_alerts as alerts


def fixture():
    fields = {
        f"{{{pos}, 1}}": {"Type": "TriggerOutput", "TriggerIdentifier": alerts.TRIGGER,
                          "Aggrandizements": [{"PropertyName": name}]}
        for pos, name in [(4, "App"), (7, "Title"), (9, "Body")]
    }
    action = {
        "WFWorkflowActionIdentifier": "com.taption.plan.AddPaymentNotificationIntent",
        "WFWorkflowActionParameters": {
            "AppIntentDescriptor": {"BundleIdentifier": "com.taption.plan",
                                    "AppIntentIdentifier": alerts.INTENT},
            "text": {"Value": {"string": "[앱: \ufffc] \ufffc \ufffc", "attachmentsByRange": fields}},
        },
    }
    trigger = {
        "WFTriggerIdentifier": alerts.TRIGGER,
        "WFTriggerSerializedParameters": {
            "SelectedApps": [{"Name": "원래 이름", "BundleIdentifier": "example.One",
                              "TeamIdentifier": "EXAMPLE001"}],
            "Conditions": {"필터": "예시"},
        },
    }
    return {"WFWorkflowActions": [action], "WFWorkflowTriggers": [trigger]}


class PaymentAlertTests(unittest.TestCase):
    def setUp(self):
        self.original = fixture()
        self.targets = [{"bundle": "example.one", "name": "바뀐 이름"},
                        {"bundle": "example.two", "name": "원래 이름"}]
        self.draft = alerts.extend(self.original, self.targets)

    def test_merge_by_identifier_and_repeat(self):
        self.assertEqual(self.original, fixture())
        self.assertEqual(self.draft, alerts.extend(self.draft, self.targets))
        self.assertEqual(len(alerts.selected(self.draft)), 2)
        self.assertEqual(alerts.inspect(self.original, self.draft, self.targets), 1)
        alerts.selected(self.draft)[1]["TeamIdentifier"] = "EXAMPLE002"
        self.assertEqual(alerts.inspect(self.original, self.draft, self.targets), 0)

    def test_catalog(self):
        targets = alerts.catalog()
        self.assertIn(1469002262, [a["id"] for a in targets])
        candidate = alerts.extend(self.original, targets)
        self.assertEqual(alerts.inspect(self.original, candidate, targets), len(targets))

    def test_display_names_preserve_store_identifiers(self):
        targets = alerts.catalog()
        apps = alerts.selected(alerts.extend(self.original, targets))[1:]
        for app, target in zip(apps, targets):
            self.assertEqual(app["BundleIdentifier"], target["bundle"])
            self.assertTrue(app["Name"].startswith(target["name"]))
            self.assertNotIn("TeamIdentifier", app)
        by_id = {r["id"]: a["Name"] for r, a in zip(targets, apps)}
        self.assertEqual(by_id[373742138], "KB스타뱅킹 (KB국민은행)")
        self.assertEqual(by_id[695436326], "KB Pay (KB국민카드)")

    def test_device_selection_only_adds_listed_apps(self):
        device = copy.deepcopy(self.draft)
        apps = alerts.selected(device)
        apps[-1].update(TeamIdentifier="EXAMPLE002", Name="기기 표시 이름")
        apps.append({"Name": "목록 밖", "BundleIdentifier": "example.other", "TeamIdentifier": "EXAMPLE003"})
        merged = alerts.extend(self.original, self.targets, [device])
        self.assertEqual(alerts.inspect(self.original, merged, self.targets), 0)
        self.assertEqual(alerts.selected(merged)[1]["Name"], "기기 표시 이름")
        conflicting = copy.deepcopy(device)
        alerts.selected(conflicting)[1]["TeamIdentifier"] = "EXAMPLE004"
        with self.assertRaises(ValueError):
            alerts.extend(self.original, self.targets, [device, conflicting])

    def test_modified_selection_is_rejected(self):
        for operation in ("삭제", "교체", "중복", "기존 팀 변경"):
            with self.subTest(operation=operation), self.assertRaises(ValueError):
                draft = copy.deepcopy(self.draft)
                apps = alerts.selected(draft)
                if operation == "삭제":
                    apps.pop()
                elif operation == "교체":
                    apps[-1]["BundleIdentifier"] = "example.other"
                elif operation == "중복":
                    apps.append(apps[0])
                else:
                    apps[0]["TeamIdentifier"] = "EXAMPLE002"
                alerts.inspect(self.original, draft, self.targets)

    def test_filter_and_trigger_must_remain(self):
        trigger = self.draft["WFWorkflowTriggers"][0]
        trigger["WFTriggerSerializedParameters"]["Conditions"] = {}
        with self.assertRaises(ValueError):
            alerts.inspect(self.original, self.draft, self.targets)
        trigger["WFTriggerIdentifier"] = "WFMessageTrigger"
        with self.assertRaises(ValueError):
            alerts.extend(self.draft, self.targets)

    def test_replaced_payload_and_extra_action_are_rejected(self):
        action = self.draft["WFWorkflowActions"][0]
        action["WFWorkflowActionParameters"]["text"]["Value"]["string"] = "바뀐 글"
        with self.assertRaises(ValueError):
            alerts.selected(self.draft)
        other = fixture()
        other["WFWorkflowActions"].append(action)
        with self.assertRaises(ValueError):
            alerts.selected(other)


if __name__ == "__main__":
    unittest.main()
