---
name: omarchy-drift-check
description: Audit an existing Omarchy install for drift from current Omarchy defaults — stale or leftover configs, new defaults that only reach fresh installs (packages like omarchy-splashd, Plain, Chrome; systemd-boot), retired defaults still installed (SDDM, Limine, old apps), services that differ from what the installer sets up, hook-dir hazards, dead links, launchers and MIME handlers for missing apps. Use whenever the user asks whether their Omarchy setup relies on old defaults, is out of date, differs from a fresh install, has leftovers after an update or boot-loader switch, or wants a "health check", "drift check", "audit" or "what changed since I installed" on their Omarchy machine — even if they only name one area (configs, services, boot, packages).
---

# Omarchy drift check

Older Omarchy installs keep their install-day setup: updates run migrations,
but a new default often lands only in the package list a _fresh_ install gets,
and retired pieces are disabled rather than removed. This skill finds where
this machine differs from a current fresh install, explains each difference,
and fixes only what the user approves.

Read the `omarchy` skill's safety rules too: never edit `/usr/share/omarchy`,
use `omarchy …` commands where they exist.

## 1. Gather

Run the read-only scan (no sudo, ~20 s):

```bash
scan=~/.claude/skills/omarchy-drift-check/scripts/drift-scan.sh
$scan                 # everything
$scan boot services   # only some sections
```

Sections: `version configs hooks packages boot services etc shell home defaults`.
Lines starting with `!` are findings; `ok:` means clean; `?` means it couldn't
check (usually root needed).

Before judging anything, check memory for decisions the user already made
(kept a plugin, kept a package, declined a change). A recorded choice is not
a finding; at most mention it under "your choices".

## 2. Interpret

The scan over-reports on purpose. For each finding, work out which of these it is
by reading the relevant file under `$OMARCHY_PATH` (`/usr/share/omarchy`):
the migration, install script, or default it diverges from.

- **Customization** (most `DIFFERS` in configs): fonts, gaps, layouts, a
  dotfiles-generated file. Don't report it as a problem; say it's yours.
- **Stale stock copy**: the user's file equals an _older_ default and has no
  own edits (hook samples, comments-only diffs). Safe to refresh.
- **Gap**: a new default that never arrived (missing base package, still on
  Limine/Plymouth). Explain what the user would gain and what changes.
- **Leftover**: something a migration replaced but didn't remove (SDDM, Limine
  files after a switch, plugin symlinks after removing the plugin).
- **Breakage**: failed units, launchers or handlers for missing programs,
  dangling links that something still uses.

Known-benign noise — say so briefly, don't dwell:

- `MISSING` configs for apps that aren't installed (alacritty, kitty,
  chrome-flags when Chrome is absent).
- `btop.conf` differs because btop rewrites it; `hyprland-portals.conf` only
  in line order.
- `pacman -Qkk` "altered files" that are only Permission-denied sudoers files.
- Modified `/etc` files listed under `etc` are mostly normal install edits
  (fstab, passwd, ufw rules, locale.gen).
- A `mimeapps.list` handler that is missing while another installed app
  registers the same type: the system falls back to that app. The entry may be
  right on the user's other machines if the file is in dotfiles.
- Install-day packages that are just the user's picks (firefox,
  obs-studio…): ask, don't assume.

Things that look removable but aren't:

- **chromium** when the default browser isn't Chromium-based and Chrome isn't
  installed: Omarchy web apps run only in Chrome/Chromium.
- **mpv** while `owe` (wallpaper engine) is installed.
- **plymouth**: still draws the shutdown screen after the switch to omarchy-splashd.
- Package-owned files in `/etc/limine-entry-tool.d/` (`omarchy-defaults.conf`,
  `omarchy-uki.conf`) — `omarchy-settings` reinstalls them.
- `sway`, `seatd`, `wlroots*`: the greetd login screen still uses them.

Verify before you claim. If a finding rests on how a script behaves, read the
script (e.g. `omarchy-hook` only skips `*.sample`; `omarchy-boot-cmdline`
branches on `omarchy-boot-backend`). When you were wrong earlier in the
session or in memory, say so and correct the memory.

## 3. Report

Lead with the answer (is it current? what matters?), then group:

1. **Worth doing** — gaps and leftovers with a real effect, each with the
   concrete change and its risk.
2. **Harmless / tidy-up** — stale samples, dead links, unused files.
3. **Your choices** — customizations and recorded decisions, one line each.
4. **Already current** — a short list of what checked clean.

Use exact paths. Offer fixes; don't apply them in the same turn as the report.

## 4. Fix (only what the user approves)

- Look at a target before deleting it; prefer literal paths over variables in `rm`.
- Privileged work from an agent: `pkexec` with a reason set via
  `omarchy-shell -q omarchy.polkit expect "${cmd[*]}" "<why>"` right before it
  (see the `omarchy` skill). For packages: `pkexec omarchy-pkg-drop …` /
  `pkexec omarchy-pkg-add …`.
- Commands the user must run themselves (interactive, password, boot changes):
  give them fish-compatible, and say what each step does.
- Verify after every fix (re-run the relevant scan section or check the state)
  and report what actually happened.

Hard-won specifics:

- **`omarchy refresh config` on anything in `hooks/`** leaves
  `<file>.sample.bak.<ts>`, which `omarchy-hook` executes. Delete those backups
  immediately (or copy the default over instead of refreshing).
- **Boot-chain changes** (splash, initramfs, boot loader): state concrete
  failure modes and the recovery path first. Suggest one change per reboot so a
  failure is attributable (install omarchy-splashd → reboot → then switch).
- **Limine → systemd-boot**: run `omarchy-boot-switch` (the `omarchy boot
switch` route with no arguments only prints help). Never `install` — that's
  for fresh roots and skips the trial boot. It takes two reboots to reach
  `active`; `revert` works only before that. Snapshots from before the switch
  are deleted when it finishes — have the user check them first, and confirm a
  fresh snapshot afterwards (`sudo snapper -c root list`). After `active`,
  remove unowned Limine leftovers (`/etc/default/limine`, unowned
  `limine-entry-tool.d/*.conf` once their values are in `/etc/cmdline.d/`,
  dangling `limine-snapper-*` links, then `systemctl daemon-reload`).
- **Monitor plugins**: if a plugin owns `monitors.lua`, Omarchy's `SUPER + -`
  scaling key (bound by keycode, so it survives a plugin's unbind on non-US
  layouts) writes `~/.local/state/omarchy/monitors/settings`, which overrides
  the plugin on reload. Deleting that file + `hyprctl reload` hands control back.
- New bar widgets that are hidden on this hardware (e.g. `omarchy.camera`
  without a matching tuning) are harmless to add; `disabledPlugins` in
  `shell.json` keeps future migrations from placing a widget.

## 5. Upstream

When a gap is Omarchy's own (a migration that never delivers a new default, a
leftover a migration should remove), search existing issues first and offer to
draft a report with the `omarchy-contribute` skill. Known reports:

- omacom/omarchy#22127: omarchy-splashd never reaches older installs.
- omacom/omarchy#22101: the splash-hold 20 s timeout message.

Save what you learned — user decisions, upstream issue numbers, corrections —
to memory so the next check starts from it.
