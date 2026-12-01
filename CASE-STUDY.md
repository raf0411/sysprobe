# Case study: a failed report that reported success

## Summary

When sysprobe couldn't save its report file, it still exited **0 (success)**.
A scheduled run would have looked healthy while the reports quietly stopped
appearing. I traced the cause to how a pipeline's exit status was handled,
fixed it with a new exit status (4), and added a regression test. I proved the
test works by deliberately breaking the fix and watching it fail.

## Why it matters

sysprobe is meant to run unattended, for example nightly from cron. Nobody
watches the screen then, so the **exit status** is the only signal that
something went wrong. A wrong `0` is worse than a crash: a broken run looks
exactly like a healthy one.

## Reproducing it

I pointed the report folder at a directory nobody can write to:

```bash
d=$(mktemp -d) && chmod 555 "$d" && SYSPROBE_REPORT_DIR="$d" bin/sysprobe.sh samples/good.log > /dev/null; echo "status: $?"; ls -la "$d"
```

```text
/tmp/tmp.y9MPSAswcb/sysprobe-2026-11-30_115041.txt: Permission denied (os error 13)
status: 0
total 0
```

There was an error message, but the status was 0 and the folder was empty. In
cron, that message goes nowhere anyone would see it.

## Finding the cause

The end of the script was:

```bash
{
  ...all report sections...
} | tee "$report_file"

exit "${PIPESTATUS[0]}"
```

The pipeline has two stages: the report block, then `tee`, which copies the
report to the screen **and** the file. To find which stage failed, I
reproduced it with the smallest possible pipeline:

```bash
echo hello | tee "$d/x.txt"; echo "status: ${PIPESTATUS[*]}"
```

```text
/tmp/tmp.oojl0SgsZk/x.txt: Permission denied (os error 13)
hello
status: 0 1
```

**Root cause:**

- `tee` (stage 1) failed with status 1, because it couldn't create the file.
- It still printed to the screen, so the run *looked* normal.
- The script exited with `PIPESTATUS[0]`, the report block's status, which was 0.
- `tee`'s failure was thrown away.

## The fix

```bash
statuses=("${PIPESTATUS[@]}")
if [ "${statuses[1]}" -ne 0 ]; then
    printf 'could not save report: %s\n' "$report_file" >&2
    exit 4
fi
exit "${statuses[0]}"
```

- `PIPESTATUS` is overwritten by the very next command, so it is copied first.
- If `tee` failed, sysprobe prints a clear error and exits with a **new status,
  4** ("report not saved"). Statuses 2 and 3 already meant bad input and a
  missing command.

## Proving it

1. **Re-ran the reproduction:** `could not save report: …` and `status: 4`.
2. **Added test case 15:** an unwritable report folder must give status 4.
3. **Mutation test:**
   - Changed `exit 4` to `exit 0` → case 15 FAILED (`expected 4, got 0`), and
     the suite exited 1.
   - Restored → 15/15 PASS, status 0.

   So the test really catches this bug; it doesn't just pass.

## Something the fix revealed

After the fix, three existing tests printed `could not save report`, while
still passing. Those tests pipe sysprobe into `grep -q`, which exits as soon
as it finds a match. `tee` then tries to write to a closed pipe and fails,
most likely before the report file is complete.

This had been happening silently before the fix. Now it is visible, and it's
listed as a limitation in the README.

## A related finding: tests that passed without running anything

Running the test suite from inside `tests/` gave 12 FAIL and **2 PASS**,
although `bin/sysprobe.sh` couldn't even be found (status 127). The two passing
tests check that something is **absent** from the output. With no output at
all, "absent" is trivially true.

A test that passes when the program never ran is lying. The fix was one line
at the top of the runner:

```bash
cd "$(dirname "$0")/.." || exit 1
```

I verified it from three locations: the project root, `tests/`, and `~`. All
tests passed, status 0.

## What I learned

- In a pipeline, the visible result and the exit status can disagree. Check
  **each stage's** status, not just one.
- Reproduce with the smallest possible example to isolate which part failed.
- A test is only proven when you've seen it **fail** for the right reason.
- Relative paths in scripts depend on where you run them from, not where the
  script lives.

