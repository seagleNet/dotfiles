---
name: omarchy-drift-check
description:
  Check what the last Omarchy update changed and whether this machine picked it
  up. Diffs the Omarchy packages from before the update against the installed
  ones (new defaults, migrations, package lists, commands, keybindings, removed
  features), compares each change with the user's own configs, plugins and
  scripts, explains what each migration did here, and suggests new options worth
  turning on. Use whenever the user asks for a "drift check", "health check",
  "audit", "what changed in the last update", "what did the migrations do", "any
  new defaults I should use", "did the update break or reset anything", or
  whether their Omarchy setup is current — even if they only name one area
  (configs, services, boot, packages).
---

# Omarchy drift check

Compare the state **before the last update** with the state **now**, and find
where the two leave this machine behind or broken. The diff decides what to look
at. Don't work from a fixed list of known issues: such lists go stale with every
update.

Read the `omarchy` skill's safety rules too: never edit `/usr/share/omarchy`,
use `omarchy …` commands where they exist.

## 1. Gather

Pass a new, empty directory in the scratchpad:

```bash
~/.claude/skills/omarchy-drift-check/scripts/update-diff.sh <scratchpad>/drift
```

It is read-only and needs no sudo. It finds the last update that moved Omarchy
in `/var/log/pacman.log`, unpacks the old and new packages from pacman's cache,
and leaves in the work directory:

- `old/`, `new/`: the Omarchy packages before and after
- `update.diff`: the full diff; `files`: the changed paths
- `versions`: every package the update changed; `commits`: upstream commits

`!` marks something to look at, `?` a check that couldn't run. If an old package
is no longer cached, say the diff is incomplete. Don't guess at the rest.

Check memory for decisions the user already made. A recorded choice is not a
finding.

## 2. Interpret

Read the diff itself for every change that could reach this machine; a file name
or commit title is not enough. For each, ask:

1. **Does it apply here?** Skip other hardware (many migrations and install
   scripts are for one laptop model) and apps that aren't installed.
2. **Did it arrive?** A changed install script or package list only reaches
   fresh installs unless a migration carries it over. Check the actual state.
3. **Does it collide with something of the user's?** Look in `~/.config`
   (Hyprland Lua, menu extension, hooks, `shell.json`), their plugins and
   `~/.local/bin` for settings, commands, menu ids or values that changed or
   went away.
4. **Did it break anything?** Failed units, new errors in
   `journalctl --user -b` from `omarchy-shell`, a running kernel that is gone.

### Migrations

Read every migration the script lists, all of it, and say what it did **here**:

- Test its own conditions (hardware, installed packages, files). "Ran" only
  means it was marked done; it may have exited at the first check.
- If the conditions hold, check the result: the setting, link, package or unit
  it was meant to change. Report before and after where that can be told.
- `CHANGED after it ran here`: compare the two versions. If the new one would do
  something different, the user is missing that change.

### New options worth offering

Defaults and features the update added but left off or optional: the script's
"new options", changed default values the user overrides, and new settings in the
diff (style tokens, command flags). Pick the few that fit this user, judged by
their hardware, installed apps, theme, bindings and recorded preferences. For
each, say what they would gain, what it costs or replaces, and the exact command
or menu path. Check that it works here first (for example with the feature's
own status or doctor command). Name the obvious misses in one line.

### Beyond the Omarchy packages

- For packages whose first version number changed and that the user uses, check
  that the command that runs is the new version. A copy in the user's home can
  shadow the package (`type -a`, or `functions --details` in fish).
- For each new `.pacnew`, find out who owns the live file's content. When it is
  an Omarchy override, the `.pacnew` is only the upstream file and can go.

Verify before you claim. Leave out problems that were there before the update,
unless the update made them matter; at most one line for those.

## 3. Report

Lead with the answer: versions before and after, and whether anything needs
doing. Then group, leaving out empty groups:

1. **Needs attention**: each with the concrete change and its risk.
2. **Tidy-up**: harmless leftovers from this update.
3. **Migrations**: what each one that applies here changed; the rest in one
   line.
4. **Worth trying**: new options that fit this setup, with how to turn them on.
5. **What's different now**: other changes the user will notice, one line each.
6. **Doesn't apply here**: one line in total.

Use exact paths. Offer fixes; don't apply them in the same turn as the report.

## 4. Fix (only what the user approves)

- Look at a target before deleting it; prefer literal paths over variables in
  `rm`.
- Privileged work from an agent: `pkexec` with a reason set via
  `omarchy-shell -q omarchy.polkit expect "${cmd[*]}" "<why>"` right before it
  (see the `omarchy` skill).
- Commands the user must run themselves: fish-compatible, and say what each
  step does.
- Boot-chain changes: state the concrete failure modes and the recovery path
  first, and make one change per reboot.
- Verify after every fix and report what actually happened.

When a gap is Omarchy's own, search existing issues first and offer to draft a
report with the `omarchy-contribute` skill. Save lasting facts (user decisions,
upstream issue numbers, corrections) to memory, not to this file.

## Full audit (only when asked)

`scripts/drift-scan.sh [section...]` compares the whole install with a fresh one
instead of with the previous version. Run it only when the user asks for that
comparison. It over-reports, and parts of it may be outdated: check each finding
against the current files in `/usr/share/omarchy`.
