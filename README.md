# sysprobe

![Project Screenshot](Screenshot 2026-12-01 at 16.23.02.png)

A read-only Bash tool that answers the first questions on a Linux support call:
*Is the machine healthy, is the service up, and what do the logs say?* It puts
system, log, service, and network evidence on one screen and saves a
timestamped copy for later.

## The problem

<!-- EDIT ME: rewrite in your own words. 2–4 sentences. -->
When a ticket says "the server feels slow" or "users can't log in", a junior
on-call engineer normally runs ten separate commands and scrolls through the
results. sysprobe runs those checks in one go, without root, and saves a
timestamped report. That gives you a quick first picture, and you can compare
it later with tonight's or last week's report.

## Usage

```text
bin/sysprobe.sh LOGFILE [SERVICE]
```

| Example | What it does |
| --- | --- |
| `bin/sysprobe.sh samples/good.log` | System, log and network report; service says `not requested` |
| `bin/sysprobe.sh samples/good.log ssh` | Same, plus the `ssh` unit's state and its last 3 journal lines |
| `SYSPROBE_REPORT_DIR=/tmp/r bin/sysprobe.sh samples/good.log` | Saves the report in `/tmp/r` instead of `reports/` |

Output goes to the terminal **and** to `reports/sysprobe-YYYY-MM-DD_HHMMSS.txt`.

## What the report contains

| Section | Lines | Source |
| --- | --- | --- |
| System | Host, Load, Disk /, Memory, Top processes (CPU) | `hostname`, `uptime`, `df -h /`, `free -h`, `ps` |
| Log summary | ERROR lines; failed logins counted per user | `grep`, `awk`, `sort`, `uniq -c` |
| Service | state, or `not requested` / `not found` / `unavailable`; recent journal | `systemctl is-active`, `journalctl -u` |
| Network | Gateway (the route the kernel actually uses), Address, Listening (TCP) | `ip route get`, `ip -brief -4 address`, `ss -Htln` |

### Sample output (test VM, `samples/auth-mixed.log`)

```text
== System ==
Host: ubuntu-desktop
Load: 0.10, 0.04, 0.01
Disk /: 8.3G of 29G (31%)
Memory: 1.0Gi available of 3.3Gi
Top processes (CPU):
    PID COMMAND         %CPU
   5806 ptyxis           1.6
   3703 gnome-shell      0.6
  11249 gjs              0.1
OK: analyzing samples/auth-mixed.log
== Log summary ==
ERROR lines: 5
Failed logins:
      2 alice
      1 bob
== Service ==
Service: not requested
== Network ==
Gateway: 10.0.2.2 via enp0s8
Address: 10.0.2.15/24
Listening: 0.0.0.0:22 127.0.0.53%lo:53 127.0.0.54:53 127.0.0.1:631 [::]:22 [::1]:631
```

## Exit statuses

| Status | Meaning |
| --- | --- |
| 0 | Report printed and saved |
| 2 | Bad input: no LOGFILE argument, or it isn't a readable file |
| 3 | A required command (`grep`, `awk`, `sort`, `uniq`) is missing |
| 4 | Report printed, but the report file could not be saved |

Non-zero statuses are what cron and monitoring tools act on. If a scheduled run
can't save its report, it must not exit 0: the job would look healthy while
the reports quietly stop appearing.

## Safety boundaries

sysprobe only **reads** system state. Don't take that on trust: each claim can
be checked by reading the script, not just by running it.

| sysprobe never… | How to check |
| --- | --- |
| needs root | `grep -n sudo bin/sysprobe.sh` finds nothing; every test runs as a normal user |
| writes outside its report folder | The only writing commands are `mkdir -p` (the report folder) and `tee` (the report file): `grep -nE 'tee\|mkdir\|rm \|>' bin/sysprobe.sh` |
| stops, restarts or kills anything | `grep -nE 'kill\|systemctl' bin/sysprobe.sh`: the only `systemctl` call is `is-active`, a read-only query |

Running a tool can only show what it did **that time**. To claim it **never**
does something, you have to read the code.

## Design decisions

<!-- EDIT ME: these are your worksheet answers, tidied. Check they say what you mean. -->

- **The service is an optional argument, not hardcoded.** Different machines run
  different services (the test VM has no Docker; the homelab does). With a
  hardcoded name, you'd have to edit the script for every host.
- **Required vs optional commands.** Without `grep awk sort uniq` there's no
  log summary at all, so sysprobe stops with status 3. Other tools (`ss`,
  `ip`, `free`, …) only feed one line each. If one is missing, that line says
  `unavailable` and the rest of the report still works.
- **Explicit exit status after `| tee`.** A pipeline's status is its *last*
  command's status, and that's `tee`. sysprobe copies `PIPESTATUS` straight
  after the pipeline. If `tee` failed, it exits 4. Otherwise it exits with the
  report block's status, so a failure is never hidden behind `tee`'s success.
- **`SYSPROBE_REPORT_DIR`.** The test suite points this at a temporary folder,
  so test runs don't mix their reports in with real ones in `reports/`.

## Testing

```bash
tests/run-tests.sh; echo "status: $?"
```

16 automated cases cover:

- exit statuses 0, 2, 3 and 4;
- every report section;
- that the saved report matches what was printed on screen;
- an unwritable report folder;
- a filled-in Address line, which caught a real bug on a host with two default routes.

Each case was **mutation-tested**: the code it protects was deliberately broken,
and the test was checked to FAIL before the code was restored. The runner
`cd`s into the project root, so it works from any directory.

## Limitations

<!-- EDIT ME: keep, cut or reword. These are specific on purpose. -->

1. **The log parser only knows the sample format.** It counts lines containing
   `ERROR` and looks for the phrase `login failed for user NAME`. Real
   `/var/log/auth.log` lines from sshd (`Failed password for …`) aren't counted yet.
2. **`reports/` is relative to where you run it.** Running from `~` creates
   `~/reports`. Use `SYSPROBE_REPORT_DIR` to choose a fixed location.
3. **Two runs in the same second share a filename,** so the second report
   overwrites the first.
4. **Piping the output into a command that exits early** (`| head`,
   `| grep -q`) can stop `tee` before the report file is complete. sysprobe then
   exits 4.
5. **`%CPU` comes from `ps`.** It averages over each process's lifetime, so it
   isn't a live reading like `top` gives.
6. **The journal may be empty or refused** for users outside the `adm` /
   `systemd-journal` groups.
7. **The test suite must run as a normal user.** Root can write into the
   read-only folder used by case 15, so that case would fail.
8. **IPv4 only** for the Address line; Listening shows TCP sockets only.
9. **One service per run.** Only the first service argument is checked; any
   extra arguments are ignored.

## Troubleshooting case study

See [CASE-STUDY.md](CASE-STUDY.md): a failed report that reported success.

