---
name: marketplace-prereview
description: Review an Omarchy shell plugin the way the Omarchy plugin marketplace reviewer (HANCORE-linux) does, before a release is submitted for verification, so their findings are caught and fixed first. Use before merging into master for a release, before submitting a commit through the Plugin verification form, or when asked to pre-review, check for marketplace findings, or "what would the reviewer flag".
---

# Marketplace pre-review

The marketplace reviewer reviews the **whole plugin at the exact target commit**,
not only the diff. Findings come as `Medium at <sha> in <file:lines>: <what
breaks>. <what to do>.` After a fix they confirm it, then look for **the next
instance of the same pattern** ("The marker now uses the checked runtime
directory. A failed read is still treated as…"). So a fix is only done when the
whole pattern is gone, not just the reported line.

## Procedure

1. **Scope.** The plugin at `HEAD` of the branch to be released. Find the last
   verified commit (the newest `[Verify]` issue for the plugin ID in
   `omacom/omarchy-plugin-marketplace`, its "Target commit") and read
   `git diff <verified>..HEAD` first, then the rest of every file it touches and
   everything that reads or writes the same state.
2. **Open findings.** Read the whole thread of the plugin's open `[Verify]`
   issue, the user's replies included:
   `gh search issues --repo omacom/omarchy-plugin-marketplace "<plugin id>"`, then
   `gh api repos/omacom/omarchy-plugin-marketplace/issues/<n>/comments --jq '.[] | "\(.created_at) \(.user.login): \(.body)"'`.
   A finding the user already answered with a fix is not open; check that the
   fix is in `HEAD` and that the pattern is gone everywhere else. Findings
   newer than the user's last reply are open.
3. **Their latest findings first.** Run the query under "Keeping the
   checklist current" every time, not only when updating the checklist, and
   check each pattern in it against this plugin: they apply patterns found in
   one plugin to the next. Fold new ones into the checklist below.
4. **Checklist.** Go through every item below for the whole plugin. For each
   hit, write it up as they would: severity, file:lines, the concrete failure
   (inputs/state → wrong outcome), the fix.
5. **Fix and prove.** For each finding, fix it in the shared code, then add a
   test that injects the failure where the project can (bats with stubs in
   `tests/bin`, a directory or symlink in place of a file, `chmod 000`, a
   stalled stub). Tests run as root in CI containers, where permission tricks
   don't fail: prefer failures root also hits (a directory where a file is
   expected, a non-empty directory that `rm -f` can't remove). QML has no test
   runner: list the QML paths that need a live check (`omarchy restart shell`
   with the change copied into the installed plugin, then the log), and ask
   before touching the user's live session.
   **Then attack the fix** before calling it done: the reviewer's next round
   looks for the next way the same property fails, so do that first. Name the
   property ("every call ends by its deadline", "the checked binary is the one
   run") and test each way around it, not only the reported one. For a
   process wrapper, test every process in the chain (producer, reader, the
   wrapper itself) when it hangs, when it exits but leaves a child holding the
   pipe, when it ignores TERM, and when it is killed from outside.
6. **Report** the findings, what was fixed and tested, and what was only read.
   Say plainly if nothing was found; don't pad.

## Checklist (from their findings, most common first)

**Commands and timing**
- Every spawned command (`Process`, `execDetached`, `bash -c`, `curl`, D-Bus
  calls) has a deadline, and the plugin stays correct if it hangs, exits
  non-zero, or is killed. One-shot controls have a concurrency limit; repeated
  triggers don't pile up processes.
- **Late results**: a result arriving after the state it was for changed
  (setting changed, panel dismissed, source unplugged, other item selected) is
  discarded, not applied. Bind each result to the request (key, generation,
  resolved path) and check it on arrival.
- Races with Omarchy's own services: e.g. Omarchy's battery service runs
  `omarchy-powerprofiles-set` on shell start and on every power-source change,
  undoing a profile change made in the same second.
- A timed-out wrapper's children are stopped too. The deadline wraps the
  process the reader waits on (`timeout ... "$@" | head` leaves `head` waiting
  on a child that kept the pipe), and ends in KILL to the whole group: `-k`
  only escalates while timeout's own child lives, so a grandchild ignoring
  TERM survives. Traps: `timeout -s KILL` kills itself with its group (wrap it
  in a bash that reports the status), `bash -c` execs its last command (add
  `; exit` after it), and GNU `head -c` holds output until N bytes or EOF.

**Failures fail closed**
- A failed read of state is an error, never "unset/default" when the default
  allows an action (switching, deleting, sending, elevating).
- An action that depends on persisted state happens only after the write is
  confirmed; otherwise it repeats on every restart.
- Cleanup on unload/disable/remove still works (the plugin directory may be
  gone, the shell may be restarting) and restores exactly what was there.
- Partial writes: write to a temp file and rename; never leave half a file
  that a later start treats as complete. Read-modify-write of user files
  (bindings, configs) can't drop the user's concurrent edits.

**State on disk**
- Only private locations: `$XDG_RUNTIME_DIR` after checking it is a directory,
  ours (`-O`), not a symlink, no group/other write. Never `/tmp` or a fallback
  to it.
- Each state file: regular file, ours, not a symlink, else an error (not
  followed). Created with owner-only permissions where it matters.
- **Every path component**, not just the last: a symlinked parent (`toggles`,
  `hypr`, a config subdirectory) redirects writes and removals. Enter the
  directory one real component at a time (`cd`, then relative paths) and
  check it is ours and not group/other writable.
- **Check, then open by name is a race**: an open that truncates (`>`,
  `O_TRUNC`) or a reopen of a `mktemp` file by pathname can hit a file swapped
  in after the check. Open without truncation (`>>`), and only reopen inside
  a directory only we can write.
- **Only touch files provably ours**: a file at a shared path (Omarchy's
  toggles, `~/.config`) may be the user's. Mark what we write (a header line)
  and leave anything without the mark alone, for writes and removal alike.
- The path written is the path the consumer reads (`$XDG_STATE_HOME`,
  `$XDG_CONFIG_HOME` before their defaults, as Omarchy resolves them).
- Values read back are validated before use: never into Bash arithmetic,
  `eval`, a command line or a path without a strict regex first.

**Bounded input**
- Every read of a file, process output, clipboard or HTTP body has a byte cap
  (`head -c N`, `read -n`, a size check before reading). `StdioCollector`
  buffers everything: only on output of our own bounded scripts.
- Caches and maps keyed by outside data have size limits.
- Paths handed to Qt/image loaders are checked to be regular files (a FIFO
  blocks forever).

**Commands and quoting**
- No interpolation of data into shell strings (`bash -c "...$x..."`,
  `shell=True`); pass arguments as an array.
- Privileged or sensitive commands (`pkexec`, `sudo`, `hyprctl keyword`) by
  absolute path, never from a user-writable location or `$PATH` that the
  plugin inherits. Nothing executes code from the plugin checkout with
  elevated rights.
- The command checked is the command run: re-resolve, or bind the check to the
  resolved executable and discard it when the setting changes.

**Network and secrets**
- Downloads pinned to an immutable revision with a checksum; never clone a
  mutable branch and run its installer.
- HTTP: total deadline, byte cap, redirects limited, destination checks that
  account for proxy settings.
- Credentials are bound to the endpoint they were entered for: changing the
  server with an empty password field must not send the old secret to the new
  server.

**Docs**
- The README matches behavior, including what the plugin needs (packages,
  setup steps) and what it changes on the system. A documented manual install
  path must not overwrite a marketplace install.

## Keeping the checklist current

Their recent findings across all plugins show new patterns:

```sh
gh api "repos/omacom/omarchy-plugin-marketplace/issues/comments?since=$(date -d '-14 days' +%F)T00:00:00Z&per_page=100" --paginate \
  --jq '.[] | select(.user.login=="HANCORE-linux") | .body | gsub("\n";" ") | .[0:300]'
```

Add a pattern here when it shows up repeatedly or hits one of the user's plugins.
