# Retrine

Retrine is an Objective-C and Logos Theos tweak injected into the decrypted Spotify iOS app.

Layers under `tweak/Sources/`: Core, Headers, Diagnostics, Settings, Shared, Native, Redesigned, App.

From the repository root, run the source, localization and repository checks:

```sh
scripts/check-layers.sh
scripts/check-strings.py
scripts/check-repo-rules.py
```

Build the tweak without installing it on a device:

```sh
THEOS=/Users/oneul/theos env -u MAKELEVEL gmake -C tweak
```

To list the full harness plan, or inspect which harnesses CI selects for changed paths supplied one per line on standard input:

```sh
python3 scripts/harness-plan.py plan --all
python3 scripts/harness-plan.py plan --changed-from -
```

During implementation, use `python3 scripts/harness-plan.py explain <changed-paths...>` and grep `harness/` build and runner scripts (`*build*.sh`, `*.sh`) for edited sources, updating affected link inputs when adding dependencies. Run the fast harnesses that directly compile or exercise the change (typically 1–5) with `python3 scripts/harness-plan.py run --names "Exact harness name"` before finishing, or skip local simulator runs while self-hosted CI is active on the same Mac and report deferred coverage. Report results and any skipped direct checks with reasons. For shared-header or core fan-out, inspect other callers statically and leave the broader matrix to GitHub CI; never run the full plan locally by default.
