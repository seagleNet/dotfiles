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
3. **Checklist.** Go through every item below for the whole plugin. For each
   hit, write it up as they would: severity, file:lines, the concrete failure
   (inputs/state → wrong outcome), the fix.
4. **Fix and prove.** For each finding, fix it in the shared code, then add a
   test that injects the failure where the project can (bats with stubs in
   `tests/bin`, a directory or symlink in place of a file, `chmod 000`, a
   stalled stub). Tests run as root in CI containers, where permission tricks
   don't fail: prefer failures root also hits (a directory where a file is
   expected, a non-empty directory that `rm -f` can't remove). QML has no test
   runner: list the QML paths that need a live check (`omarchy restart shell`
   with the change copied into the installed plugin, then the log), and ask
   before touching the user's live session.
5. **Report** the findings, what was fixed and tested, and what was only read.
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
- A timed-out wrapper's children are stopped too.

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
- Each state file: regular file, ours, not a symlink, else removed (not
  followed). Created with owner-only permissions where it matters.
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
