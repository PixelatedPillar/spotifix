"""Check workflow triggers, action pins and IPA artifact retention."""
from pathlib import Path
import unittest

import yaml


GITHUB = Path(__file__).resolve().parents[1] / ".github"
WORKFLOWS = GITHUB / "workflows"


class WorkflowTests(unittest.TestCase):
    def test_manual_or_reusable_workflows_only(self):
        paths = sorted(WORKFLOWS.glob("*.y*ml"))
        self.assertTrue(paths)
        for path in paths:
            with self.subTest(workflow=path.name):
                workflow = yaml.safe_load(path.read_text(encoding="utf-8"))
                # PyYAML also reads the YAML 1.1 spelling of "on" as True.
                triggers = workflow.get("on", workflow.get(True))
                self.assertIsInstance(triggers, dict)
                self.assertTrue(triggers)
                self.assertLessEqual(set(triggers), {"workflow_dispatch", "workflow_call"})

    def test_ipa_retention_applies_to_upload_and_retry(self):
        workflow = yaml.safe_load((WORKFLOWS / "build-ipa.yml").read_text(encoding="utf-8"))
        triggers = workflow.get("on", workflow.get(True))
        retention = triggers["workflow_dispatch"]["inputs"]["retention_days"]
        self.assertEqual(retention["type"], "choice")
        self.assertEqual(retention["default"], "1")
        self.assertIn("1", retention["options"])
        self.assertIn("90", retention["options"])
        steps = workflow["jobs"]["build"]["steps"]
        uploads = [s for s in steps if s.get("uses", "").startswith("actions/upload-artifact@")]
        self.assertEqual(len(uploads), 2)
        for upload in uploads:
            self.assertEqual(upload["with"]["retention-days"], "${{ inputs.retention_days }}")

    def test_build_and_release_pin_external_actions(self):
        for name in ("build-ipa.yml", "release.yml"):
            with self.subTest(workflow=name):
                workflow = yaml.safe_load((WORKFLOWS / name).read_text(encoding="utf-8"))
                self.assertTrue(workflow["jobs"])
                for job_id, job in workflow["jobs"].items():
                    for action in [job, *job.get("steps", [])]:
                        uses = action.get("uses")
                        if uses and not uses.startswith("./"):
                            self.assertRegex(uses, r"^[^@]+@[0-9a-f]{40}$", job_id)

    def test_local_actions_pin_external_actions(self):
        for path in sorted(GITHUB.glob("actions/*/action.yml")):
            with self.subTest(action=path.parent.name):
                for step in yaml.safe_load(path.read_text(encoding="utf-8"))["runs"]["steps"]:
                    uses = step.get("uses")
                    if uses and not uses.startswith("./"):
                        self.assertRegex(uses, r"^[^@]+@[0-9a-f]{40}$")
