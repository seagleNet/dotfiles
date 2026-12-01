# dotfiles

Config for Arch (incl. WSL), Omarchy and Debian: fish, bash, vim/neovim,
starship, git, ssh, ghostty and Omarchy/Hyprland overrides.

A bare git repo in `~/.dotfiles` with `$HOME` as work tree, driven by the
[`dot`](../.local/bin/dot) wrapper. Files stay where they normally live; edit
in place, then `dot add` / `dot commit` / `dot push`. Untracked files are
hidden from `dot status`.

## New machine

**1. Prerequisites:** git, curl and mise.

```bash
sudo pacman -S --needed git curl mise                     # Arch / WSL (Omarchy: preinstalled)
sudo apt install git curl && curl -fsSL https://mise.run | sh  # Debian
```

**2. Bootstrap**

```bash
curl -fsSL https://raw.githubusercontent.com/seagleNet/dotfiles/master/.local/bin/dot | bash -s -- bootstrap
```

- Clones over HTTPS and checks out. Conflicting files go to
  `~/.dotfiles-backup/<timestamp>/`.
- `mise bootstrap` installs packages and tools from
  `~/.config/mise/conf.d/bootstrap/`. Arch gets them from pacman. Debian's are
  too old, so mise installs them from upstream (the `debian` module).
- `dot setup` adds the pre-commit hook and fisher plugins, plus shell plugins
  and the font on Omarchy.

**3. New shell:** open one so `PATH` picks up `~/.local/bin` and mise. Then:

```bash
chsh -s /usr/bin/fish   # optional
gh auth login           # mise uses the token, otherwise 60 GitHub requests/hour
```

**4. Bitwarden CLI:** use the standalone build (Arch's `bitwarden-cli` conflicts
with `nodejs`).

```bash
omarchy pkg aur add bitwarden-cli-bin   # Omarchy (or: yay -S bitwarden-cli-bin)

# Debian
curl -fsSLo /tmp/bw.zip "https://vault.bitwarden.com/download/?app=cli&platform=linux"
unzip -o /tmp/bw.zip -d ~/.local/bin && chmod +x ~/.local/bin/bw
```

**5. Private config:** `dot secrets pull` (or name only what's needed).

**6. SSH key:** copy one over or create one and add it to GitHub. Pushes go
over SSH.

**7. Per machine:** on Omarchy, edit the untracked `~/.config/hypr/monitors.lua`.
Neovim installs its plugins on first start.

**Updating:** `omarchy update` on Omarchy, `mise run update` elsewhere.

## Daily use

| Command | |
| --- | --- |
| `dot status` | tracked changes only |
| `dot add <file>` | start tracking a file |
| `dot commit -m "..." && dot push` | |
| `dot ai-commit` (`aic`) | Claude writes the message, opened in your editor |
| `dot pull` | on other machines |
| `dot setup` | after changing bootstrap packages, `fish_plugins`, plugin list or font |

`dot ai-commit` sends the staged diff and the last 30 commit messages to
`claude -p` (no tools), after the denylist check. Save to commit, empty to
abort. Extra args go to `git commit`; `--no-edit` skips review. Model:
`DOT_AI_MODEL` (default `sonnet`).

## Private config (Bitwarden)

Nothing private is committed. Public configs include optional, untracked files:
`~/.ssh/config.d/*`, a `~/Work/` gitconfig, `~/.bashrc_work`.

These are listed in [`~/.config/dotfiles/secrets`](../.config/dotfiles/secrets)
(`<name> <path>` per line) and stored as Bitwarden notes named
`dotfiles/<name>`. Files over 7000 bytes or binary become attachments
(Premium).

| Command | |
| --- | --- |
| `dot secrets list` | configured secrets (local, no Bitwarden) |
| `dot secrets status` | in sync / differs / missing |
| `dot secrets pull [name…]` | Bitwarden → files |
| `dot secrets push [name…]` | files → Bitwarden |
| `dot secrets add <name> <path>` | register, exclude from git, push |
| `dot secrets rm <name>` | to Bitwarden trash (30 days); `--keep-vault` to skip |

Aliases: `secret`, `ls`, `st`, `remove`.

- `differs` doesn't say which side changed: push if you edited here, pull if
  another machine did.
- After `add`, commit the secrets list; other machines `dot pull` then
  `dot secrets pull <name>`. After editing the list by hand, run `dot setup`.
- Each run asks for the master password. To unlock once per shell:

  ```bash
  set -gx BW_SESSION (bw unlock --raw)  # fish
  export BW_SESSION=$(bw unlock --raw)  # bash
  ```

## Leak checks

- **pre-commit hook:** blocks added lines matching the private
  `~/.config/dotfiles/denylist` (no-op without it).
- **CI** (`.github/workflows/check.yml`): gitleaks over full history,
  shellcheck, `fish -n`.

## Per-machine differences

Handled at runtime, no templates: shells detect tools (`bat`/`batcat`,
`fd`/`fdfind`) and WSL; `PATH` is shared via `~/.config/shell/path.sh` (fish
mirrors it). Untracked on purpose: `monitors.lua` and Omarchy/fisher-generated
files.
