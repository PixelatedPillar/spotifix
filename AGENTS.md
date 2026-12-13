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

These commands are for CI selection and inspection, not bulk local execution. When shared headers or core files fan out to many harnesses, run only the directly relevant harnesses locally (typically 1–5) and leave the broader matrix to GitHub CI. Check changed-symbol callers in other harnesses statically with `grep` instead of running or editing unrelated simulator harnesses.
