# Contributor contract

Repository: Linux DRM/KMS driver for the Silicon Motion SM750 (module
`sm750hdmidrm`, package `sm750hdmifb`). Host: Fedora 43, running kernel
7.3.5-100.fc43.x86_64; DKMS builds the module for 7.2.15-100, 7.3.3-100,
7.3.4-100 and 7.3.5-100.

## Records

- `docs/LOGBOOK.md` is the chronological record of what actually happened.
  Append an entry to it immediately for every action and change, in the same
  session as the action: UTC timestamp, actor, action, files touched, evidence
  path, outcome. Never rewrite, reorder or delete an entry; a correction is a
  new entry that names the entry it corrects.
- A logbook or history change is not finished until it is published: after
  every edit to `docs/LOGBOOK.md` or to the plan of record, commit it and run
  `git push origin main` in the same session. `origin` carries both push URLs
  (polaris and GitHub); `upstream` push is disabled. Verify with
  `git ls-remote origin refs/heads/main` matching `git rev-parse HEAD`.
- `docs/plan/20261117-sm750-driver-prod/plan.yaml` is the plan of record: task
  scope, acceptance criteria, decisions and assumptions. Do not edit a past
  decision; record the change in the logbook and the plan.
- `docs/evidence/` holds the captured transcripts. A claim in prose that no
  evidence file supports is a gap, not a result.
- Host root actions are recorded in `docs/ROOT-ACTIONS.md` with the exact
  command and the GAP row it closes. Read it before asking for a new privilege;
  the sudoers allowlist and the twelve `sm750*` helpers in `/usr/local/sbin`
  already cover the common needs: `sm750-regs` reads the register file,
  `sm750-lspci` reads PCI config space, `sm750-vbios-dump` saves the VBIOS
  image, and the others cover console and VT control, CRC capture, packaging,
  PM probing and module hang recovery.

## Rules

- Not ours: seat, VT, kwin, plasma. Never activate or switch a VT (`chvt`,
  `VT_ACTIVATE`, anything that changes `/sys/class/tty/tty0/active`), never run
  a compositor or X server on a console the owner may be using, never signal a
  process belonging to another uid, and never touch seat or logind state.
  Console-grabbing helpers (`sm750-headless` x11 mode, `weston`, `cage`) are
  owner-supervised tools, not agent tools: a run needs the owner present, an
  explicit agreement to it, and a stated duration. On 2026-11-27 a run of
  `sm750-headless x11` moved the owner's foreground VT to tty2 and he had to cut
  power; the VT belongs to him, not to this work.
- ASCII only, in every file. No Unicode, no emoji, no typographic dashes.
- Scratch files go under `/mega/tmp/sm750/` only. Never write to `$HOME`, never
  leave scratch files in the project tree; the tree carries committed
  deliverables only.
- No vendor binaries, no firmware blobs, no closed libraries. See
  `docs/PROVENANCE.md`.
- `src/` is the truth for behaviour. Do not document a stack, a file or a
  function that does not exist; cite `file:line` for implementation claims.
- Preserve empirically validated workarounds even where the datasheet disagrees
  (`docs/HARDWARE.md`).
- Do not weaken a check to make a suite pass. A changed check needs a stated
  reason and an evidence path.
- A tool written for this work is a deliverable, not scratch: it lives in the
  repository under `tools/` with a header comment giving its purpose, usage,
  what it needs and its provenance, and it is committed in the same session
  that creates it. A copy under `/mega/tmp/sm750/` is transient and is not the
  record; a tool recovered from scratch is committed with the recovery date and
  the scratch path it came from. If it duplicates a tracked tool, extend that
  tool instead of adding a second one.

## Session and context budget

The window is fixed and the transcript only grows; compression re-sends a sent
view, so input stays flat. Sessions end by rotation, never by compression.

- Report `acp_status` before any task and after every 200 KB of tool output as
  "limit X, stored Y, Z percent": sent is the last request, `Context` is the budget.
- Compact at 40 percent of the limit: `compress` explicit `mNNNNN-mNNNNN`
  ranges, confirm the `Blocks:` total grew, re-issue a failed call at once.
- Rotate at 60 percent of the stored figure and before any turn above 20
  percent of the limit: rewrite `/mega/tmp/sm750/ROTATION.md` with pids, last
  commit, `git status --short`, next step and files; commit, push, open a fresh
  session reading it first. Never append to it; `docs/LOGBOOK.md` is the record.
- Stop at 75 percent even mid-task: write the artifact, tell the user, start nothing
  new. Rotate after a work arm and after a day when `acp_status` has no limit or `unknown`.
- Delegate one session per task, a fresh one per round; prompt with files,
  criteria and output paths, never a transcript or this summary; reply: verdict
  lines only, under 4 KB, in `/mega/tmp/sm750/<work-item>/`. A child that died on
  a proxy or window error restarts from its files, not in place: no usage report,
  so no limit and no ledger; a dead child shows the parent error and the parent pays.
- Repeat the no-wait ban in every delegation prompt: name the banned shape
  `sleep N; tail <log>`, and require the delegate to kill its own leftover sleeps
  before it ends a turn (`ps -eo pid,etime,args | grep -E "sleep [0-9]+;"`).
- Never wait on a delegated session: no sleep, no poll, no timed status check;
  each poll re-sends the history for one line. Start it, say in one line what
  runs, then do other work or end the turn.
- Handle an error in the turn it lands, never queued: read the exact line, log
  it verbatim, classify it, then fix and re-issue, restart from files or
  escalate now. A proxy or window death is not transient, so `retry shortly`
  is not an action, and an error is never a status line.
- Output over 200 KB: `/mega/tmp/sm750/<work-item>/`, `head -c 4000`, `wc -l` after.
- Never open a `session-*.json` export (59423079 bytes); `jq` counts only.
- Keep one turn of prose under 2 percent of the limit, off the `Text` figure;
  reasoning is stored and re-sent every turn.
- Recover in order, bounded at each step: the artifact, `git log --oneline -5`,
  `tail -40 docs/LOGBOOK.md`, the plan task status, then act.

Fractions, not observations: 40, 60, 75 and 2 percent are of the reported limit.
Replies 1.1K and 1.8K tokens, charged to this window; 4 KB is twice the largest.
Export digest (`session-96e4ec37-37ca-4510-9196-ef387b56fca6.json`, 59423079
bytes, outside this repo): 304093098 input tokens over 8613 requests, 35308
each, 18 percent of a 200000 window. Check `acp_status | grep -E 'Context|Sent|Blocks'`.

## Where things are

| Question | File |
| --- | --- |
| What happened, when, by whom | `docs/LOGBOOK.md` |
| What is planned and why | `docs/plan/20261117-sm750-driver-prod/plan.yaml` |
| What root actions exist on this host | `docs/ROOT-ACTIONS.md` |
| What is blocked and how to unblock it | `docs/evidence/EVIDENCE-GAPS.md` |
| Known defects and dispositions | `docs/AUDIT.md`, `docs/DEFECTS.md` |
| Test suites and recorded results | `docs/TEST-STRATEGY.md` |
| Host, toolchain, privilege state | `docs/ENVIRONMENT.md` |
| Reproduction and deliverables | `docs/DELIVERABLES.md` |
| Registers and modes | `docs/REGISTERS.md`, `docs/MODES.md` |
| Packaging | `docs/PACKAGING-RPM.md`, `packaging/sm750hdmifb.spec` |

## Verification before you commit

```sh
make check
./tests/audit-release.sh
git status --short
```

`make check` needs libdrm headers; the rootless recipe is in
`docs/ENVIRONMENT.md` section 3. Commit only the paths your task owns, and check
the result with `git show --stat`.
