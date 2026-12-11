import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
CONVERTER = ROOT / ".github" / "scripts" / "xccov-to-lcov.py"
COVERAGE_SCRIPT = ROOT / ".github" / "scripts" / "coverage.sh"

spec = importlib.util.spec_from_file_location("xccov_to_lcov", CONVERTER)
xccov_to_lcov = importlib.util.module_from_spec(spec)
spec.loader.exec_module(xccov_to_lcov)


class TestConverterFilters(unittest.TestCase):
    def test_excludes_test_sources_and_preserves_production_records(self):
        test_paths = [
            "/tmp/harness/SplitTests/Service/MySegments/MySegmentsSyncWorkerTest.swift",
            "/tmp/harness/SplitTests/Fake/SplitEventsManagerMock.swift",
            "/tmp/harness/SplitTests/Helpers/IntegrationHelper.swift",
            "Tests/PackageResolution/PackageResolutionTests.swift",
            "SplitTests/DatesTests.swift",
            "Tests/Helpers/IntegrationHelper.swift",
            r"C:\tmp\harness\SplitTests\Helpers\WindowsHelper.swift",
        ]
        text = """\
/tmp/harness/Split/Events/SplitEventsManager.swift:
  10: 1
  11: 0
/tmp/harness/SplitTests/Service/MySegments/MySegmentsSyncWorkerTest.swift:
  20: 1
/tmp/harness/SplitTests/Fake/SplitEventsManagerMock.swift:
  30: 1
/tmp/harness/SplitTests/Helpers/IntegrationHelper.swift:
  40: 1
Tests/PackageResolution/PackageResolutionTests.swift:
  50: 1
SplitTests/DatesTests.swift:
  60: 1
Tests/Helpers/IntegrationHelper.swift:
  90: 1
C:\\tmp\\harness\\SplitTests\\Helpers\\WindowsHelper.swift:
  100: 1
"""

        output = xccov_to_lcov.convert(text)

        self.assertEqual(
            output,
            "SF:/tmp/harness/Split/Events/SplitEventsManager.swift\n"
            "DA:10,1\n"
            "DA:11,0\n"
            "end_of_record\n",
        )
        for path in test_paths:
            self.assertNotIn(path, output)

    def test_preserves_production_dto_with_test_suffix(self):
        text = """\
/tmp/harness/Split/Impressions/ImpressionsTest.swift:
  10: 1
  11: 0
"""

        output = xccov_to_lcov.convert(text)

        self.assertEqual(
            output,
            "SF:/tmp/harness/Split/Impressions/ImpressionsTest.swift\n"
            "DA:10,1\n"
            "DA:11,0\n"
            "end_of_record\n",
        )


class TestConverterCommandLine(unittest.TestCase):
    def run_converter(self, text):
        return subprocess.run(
            [sys.executable, str(CONVERTER)],
            input=text,
            text=True,
            capture_output=True,
            check=False,
        )

    def test_cli_excludes_test_records_and_preserves_production_output(self):
        result = self.run_converter(
            "/tmp/harness/Split/Events/SplitEventsManager.swift:\n"
            "  10: 1\n"
            "  11: 0\n"
            "/tmp/harness/SplitTests/Events/SplitEventsManagerTests.swift:\n"
            "  20: 1\n"
        )

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            result.stdout,
            "SF:/tmp/harness/Split/Events/SplitEventsManager.swift\n"
            "DA:10,1\n"
            "DA:11,0\n"
            "end_of_record\n",
        )

    def test_cli_accepts_empty_input(self):
        result = self.run_converter("")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, "")

    def test_cli_ignores_malformed_lines_and_preserves_valid_output(self):
        result = self.run_converter(
            "malformed line before a record\n"
            "/tmp/harness/Split/Events/SplitEventsManager.swift:\n"
            "not a coverage line\n"
            "  ten: 1\n"
            "  11: not-a-count\n"
            "  10: 1\n"
            "* ignored summary line\n"
        )

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            result.stdout,
            "SF:/tmp/harness/Split/Events/SplitEventsManager.swift\n"
            "DA:10,1\n"
            "end_of_record\n",
        )


class TestCoverageScript(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp_dir.cleanup)
        temp_path = Path(self.temp_dir.name)
        self.log = temp_path / "hcli.log"
        self.empty_path = temp_path / "empty-path"
        self.empty_path.mkdir()
        self.lcov = temp_path / "lcov.info"
        self.lcov.write_text("SF:Split/Events/SplitEventsManager.swift\n")
        hcli = temp_path / "hcli"
        hcli.write_text(
            """#!/usr/bin/env python3
import json
import os
import sys

with open(os.environ["HCLI_LOG"], "a") as log:
    log.write(json.dumps(sys.argv[1:]) + "\\n")
if os.environ.get("CI_ENABLE_HCLI_FOR_TESTS") != "true":
    sys.exit(91)
args = sys.argv[1:]
if args[:2] == ["cov", "upload"]:
    print("Cell coverage: " + os.environ.get("FAKE_CELL_PERCENTAGE", ""))
    sys.exit(int(os.environ.get("FAKE_UPLOAD_STATUS", "0")))
if args[:2] == ["cov", "wait-until"]:
    print(os.environ.get(
        "FAKE_GATE_OUTPUT",
        "Aggregate coverage: " + os.environ.get("FAKE_AGGREGATE_PERCENTAGE", ""),
    ))
    sys.exit(int(os.environ.get("FAKE_GATE_STATUS", "0")))
sys.exit(92)
"""
        )
        hcli.chmod(0o755)
        self.env = os.environ.copy()
        self.env["PATH"] = str(temp_path) + os.pathsep + self.env["PATH"]
        self.env["HCLI_LOG"] = str(self.log)
        self.env["FAKE_CELL_PERCENTAGE"] = "35.34%"
        self.env["FAKE_AGGREGATE_PERCENTAGE"] = "80.45%"
        self.env.pop("CI_ENABLE_HCLI_FOR_TESTS", None)

    def run_coverage(self, *args):
        return subprocess.run(
            ["/bin/bash", str(COVERAGE_SCRIPT), *args],
            cwd=ROOT,
            env=self.env,
            text=True,
            capture_output=True,
            check=False,
        )

    def calls(self):
        if not self.log.exists():
            return []
        return [json.loads(line) for line in self.log.read_text().splitlines()]

    def test_upload_excludes_test_sources_without_gating(self):
        result = self.run_coverage("upload", str(self.lcov))

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("35.34%", result.stdout)
        self.assertEqual(
            self.calls(),
            [[
                "cov",
                "upload",
                "--verbose=true",
                "--file=" + str(self.lcov),
                "--exclude=**/.build/**",
                "--exclude=**/Tests/**",
                "--exclude=**/SplitTests/**",
                "--exclude=**/*.generated.swift",
            ]],
        )
        self.assertFalse(
            any(call[:2] == ["cov", "wait-until"] for call in self.calls())
        )

    def test_upload_propagates_failure(self):
        self.env["FAKE_UPLOAD_STATUS"] = "1"

        result = self.run_coverage("upload", str(self.lcov))

        self.assertEqual(result.returncode, 1)
        self.assertEqual(len(self.calls()), 1)

    def test_gate_uses_aggregate_threshold(self):
        result = self.run_coverage("gate")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("80.45%", result.stdout)
        self.assertEqual(
            self.calls(),
            [["cov", "wait-until", "--patch-gt=80", "--timeout=1m"]],
        )

    def test_gate_propagates_aggregate_failure(self):
        self.env["FAKE_AGGREGATE_PERCENTAGE"] = "72.40%"
        self.env["FAKE_GATE_STATUS"] = "1"

        result = self.run_coverage("gate")

        self.assertEqual(result.returncode, 1)
        self.assertIn("72.40%", result.stdout)
        self.assertEqual(
            self.calls(),
            [["cov", "wait-until", "--patch-gt=80", "--timeout=1m"]],
        )

    def test_gate_skips_when_there_are_no_coverable_lines(self):
        self.env["FAKE_GATE_OUTPUT"] = "Patch Lines: 0/0 covered"
        self.env["FAKE_GATE_STATUS"] = "1"

        result = self.run_coverage("gate")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("no coverable lines", result.stdout.lower())
        self.assertEqual(
            self.calls(),
            [["cov", "wait-until", "--patch-gt=80", "--timeout=1m"]],
        )

    def test_gate_propagates_unrelated_timeout(self):
        self.env["FAKE_GATE_OUTPUT"] = "timeout waiting for coverage"
        self.env["FAKE_GATE_STATUS"] = "1"

        result = self.run_coverage("gate")

        self.assertEqual(result.returncode, 1)
        self.assertIn("timeout waiting for coverage", result.stdout)
        self.assertEqual(
            self.calls(),
            [["cov", "wait-until", "--patch-gt=80", "--timeout=1m"]],
        )

    def test_upload_and_gate_require_hcli(self):
        self.env["PATH"] = str(self.empty_path)

        for args in [("upload", str(self.lcov)), ("gate",)]:
            with self.subTest(args=args):
                result = self.run_coverage(*args)
                self.assertEqual(result.returncode, 127)
                self.assertIn("Harness CI", result.stderr)
                self.assertIn("hcli", result.stderr)
        self.assertEqual(self.calls(), [])

    def test_invalid_usage_is_rejected_without_calling_hcli(self):
        for args in [(), ("unknown",), ("upload",), ("gate", "extra")]:
            with self.subTest(args=args):
                result = self.run_coverage(*args)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("Usage:", result.stderr)
        self.assertEqual(self.calls(), [])

        self.env["PATH"] = str(self.empty_path)
        result = self.run_coverage("gate", "extra")
        self.assertEqual(result.returncode, 2)
        self.assertIn("Usage:", result.stderr)
        self.assertNotIn("Harness CI", result.stderr)


if __name__ == "__main__":
    unittest.main()
