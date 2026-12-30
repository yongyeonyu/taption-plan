"""실제 계정이나 Xcode 없이 배포 상태와 산출물 검증을 시험한다."""
import contextlib
import importlib.util
import io
import plistlib
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from zipfile import ZipFile

import asc

SPEC = importlib.util.spec_from_file_location("check_products", Path(__file__).with_name("check-products.py"))
products = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(products)


BYOA_SPEC = importlib.util.spec_from_file_location("check_plan_byoa", Path(__file__).with_name("check-plan-byoa.py"))
byoa = importlib.util.module_from_spec(BYOA_SPEC)
BYOA_SPEC.loader.exec_module(byoa)


class AppAttestTests(unittest.TestCase):
    def check_release(self, signed, allowed):
        info = {"CFBundleIdentifier": "com.taption.plan", "PlanBYOADeviceEnabled": True,
                "PlanBYOADeviceHost": "example.invalid"}
        identity = {"application-identifier": "TEST.com.taption.plan"}
        return all(byoa.check(info, {**identity, byoa.ATTEST: signed},
                              {**identity, byoa.ATTEST: allowed}).values())

    def test_profile_may_allow_both_environments(self):
        for allowed in ("production", ["production"], ["development", "production"]):
            self.assertTrue(self.check_release("production", allowed))

    def test_profile_must_explicitly_allow_production(self):
        for allowed in (None, [], ["development"], "not-production", {"production": True}):
            self.assertFalse(self.check_release("production", allowed))

    def test_signature_is_not_a_list(self):
        for signed in (None, "development", ["production"]):
            self.assertFalse(self.check_release(signed, ["development", "production"]))


class WaitTests(unittest.TestCase):
    def run_wait(self, replies, timeout=3):
        config = {"testflight": {"pollIntervalSeconds": 1}}
        now = [0]
        output = io.StringIO()
        with patch.object(asc, "find_build", side_effect=replies) as lookup, \
             patch.object(asc.time, "monotonic", side_effect=lambda: now[0]), \
             patch.object(asc.time, "sleep", side_effect=lambda seconds: now.__setitem__(0, now[0] + seconds)), \
             contextlib.redirect_stdout(output), contextlib.redirect_stderr(output):
            result = asc.cmd_wait(config, 101, timeout)
        self.assertTrue(all(call.kwargs == {"timeout": 0} for call in lookup.call_args_list))
        return result, output.getvalue(), now[0]

    def test_listing_delay_then_processing_then_valid(self):
        result, log, elapsed = self.run_wait([None, {"processingState": "PROCESSING"}, None, {"processingState": "VALID"}])
        self.assertEqual((result, elapsed), (0, 3))
        self.assertIn("NOT_VISIBLE_YET", log)
        self.assertIn("직전 조회: PROCESSING", log)
        self.assertIn("VALID", log)
        self.assertNotIn("NOT_UPLOADED", log)

    def test_missing_at_timeout_never_claims_upload_failed(self):
        result, log, elapsed = self.run_wait([None, None, None], timeout=2)
        self.assertEqual((result, elapsed), (1, 2))
        self.assertIn("VALID를 확인하지 못했습니다", log)
        self.assertNotIn("NOT_UPLOADED", log)

    def test_explicit_failure_stops_waiting(self):
        for state in ("FAILED", "INVALID"):
            result, log, elapsed = self.run_wait([{"processingState": state}])
            self.assertEqual((result, elapsed), (1, 0))
            self.assertIn("처리가 실패했습니다", log)


class ProductTests(unittest.TestCase):
    paths = {
        "example.plan": "Plan.app/Info.plist",
        "example.plan.widget": "Plan.app/PlugIns/Widget.appex/Info.plist",
        "example.plan.share": "Plan.app/PlugIns/Share.appex/Info.plist",
        "example.plan.watch": "Plan.app/Watch/Watch.app/Info.plist",
        "example.plan.watch.widget": "Plan.app/Watch/Watch.app/PlugIns/Widget.appex/Info.plist",
    }
    config = {"app": {"bundleId": "example.plan", "products": [
        {"bundleId": bundle_id, "name": bundle_id} for bundle_id in paths
    ]}}

    def check(self, source):
        with contextlib.redirect_stdout(io.StringIO()):
            return products.check_products(self.config, "101", source, "시험")

    @patch.object(products.subprocess, "run", return_value=subprocess.CompletedProcess([], 0))
    def test_archive_and_ipa_verify_all_five_products(self, run):
        with tempfile.TemporaryDirectory() as root:
            archive = Path(root) / "Plan.xcarchive"
            ipa = Path(root) / "Plan.ipa"
            with ZipFile(ipa, "w") as exported:
                for bundle_id, name in self.paths.items():
                    info = {"CFBundleIdentifier": bundle_id, "CFBundleVersion": "101",
                            "CFBundleExecutable": "Example"}
                    path = archive / "Products" / "Applications" / name
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_XML))
                    path.with_name("Example").write_bytes(b"example")
                    exported.writestr("Payload/" + str(Path(name).with_name("Example")), b"example")
                    exported.writestr("Payload/" + name, plistlib.dumps(info, fmt=plistlib.FMT_BINARY))
            self.assertTrue(self.check(products.archive_products(archive)))
            self.assertTrue(self.check(products.ipa_products(ipa)))
            self.assertEqual(run.call_count, 10)
            self.assertTrue(all(c.args[0][:3] == ["xcrun", "dyld_info", "-validate_only"]
                                for c in run.call_args_list))

    def test_invalid_watch_slice_stops_upload(self):
        error = subprocess.CompletedProcess([], 1, "arm64_32: chained fixups", "")
        with patch.object(products.subprocess, "run", return_value=error):
            with self.assertRaisesRegex(ValueError, "Watch.app.*arm64_32"):
                products.validate_binary("Example", "IPA Watch.app")

    def test_framework_is_checked_but_not_counted_as_an_app(self):
        with tempfile.TemporaryDirectory() as root:
            ipa = Path(root) / "Plan.ipa"
            prefix = "Payload/Plan.app/Frameworks/Kit.framework/"
            with ZipFile(ipa, "w") as exported:
                exported.writestr(prefix + "Info.plist", plistlib.dumps({"CFBundleExecutable": "Kit"}))
                exported.writestr(prefix + "Kit", b"example")
            with patch.object(products, "validate_binary") as validate:
                self.assertEqual(list(products.ipa_products(ipa)), [])
                validate.assert_called_once()

    def test_missing_duplicate_and_mismatched_ipa_are_rejected(self):
        plist = [{"CFBundleIdentifier": bundle_id, "CFBundleVersion": "101"} for bundle_id in self.paths]
        self.assertFalse(self.check(plist[:-1]))
        self.assertFalse(self.check([*plist, plist[-1]]))
        self.assertFalse(self.check([*plist[:-1], {**plist[-1], "CFBundleVersion": "100"}]))


if __name__ == "__main__":
    unittest.main()
