#!/bin/bash
# Read-only scan of an Omarchy install for drift from current defaults.
# Never uses sudo, never writes outside $TMPDIR. Prints one "## section" per
# area; lines starting with "!" are findings, "ok" means nothing to report,
# "?" means the check couldn't run (usually needs root).
#
# Usage: drift-scan.sh [section...]   (default: all sections)
# Sections: version configs hooks packages boot services etc shell home defaults

set -u
export LC_ALL=C

OP=${OMARCHY_PATH:-/usr/share/omarchy}
INSTALL=$OP/install
STATE=${XDG_STATE_HOME:-$HOME/.local/state}/omarchy
CFG=${XDG_CONFIG_HOME:-$HOME/.config}

say() { printf '%s\n' "$*"; }
find_() { say "! $*"; }
section() { printf '\n## %s\n' "$1"; }

# --- version + migrations ----------------------------------------------------
s_version() {
  section version
  say "omarchy: $(omarchy version 2>/dev/null || echo unknown)"
  local installed
  installed=$(pacman -Qq 2>/dev/null | grep -xE 'omarchy(-dev)?|omarchy-settings(-dev)?' | tr '\n' ' ')
  say "packages: $installed"
  say "install date: $(head -1 /var/log/pacman.log 2>/dev/null | cut -c2-11)"
  local pending=0 f b
  for f in "$OP"/migrations/*.sh; do
    b=${f##*/}
    [[ -e $STATE/migrations/$b || -e $STATE/migrations/skipped/$b ]] && continue
    find_ "pending migration: $b ($(grep -m1 '^echo' "$f" | cut -c6- | tr -d '"'))"
    pending=1
  done
  ((pending)) || say "ok: no pending migrations"
}

# --- ~/.config vs shipped defaults --------------------------------------------
s_configs() {
  section configs
  say "(MISSING = shipped default you don't have; DIFFERS = your copy differs; most DIFFERS are your own customizations)"
  local f u n
  while IFS= read -r f; do
    u=$CFG/$f
    case $f in
      chromium/Default/Preferences | */Preferences) continue ;; # app-rewritten state
    esac
    if [[ ! -e $u ]]; then
      say "MISSING  $f"
    elif ! cmp -s "$OP/config/$f" "$u"; then
      n=$(diff "$OP/config/$f" "$u" 2>/dev/null | grep -c '^[<>]')
      say "DIFFERS  $f ($n lines)"
    fi
  done < <(cd "$OP/config" && find . -type f | sed 's|^\./||' | sort)
  # Files the user has in Omarchy-managed dirs that no default ships
  for d in hypr omarchy; do
    for u in "$CFG/$d"/*; do
      [[ -e $OP/config/$d/${u##*/} ]] && continue
      case ${u##*/} in
        plugins | themes | hooks | extensions | branding | defaults | themed | keyboard-layouts | backgrounds | current | shell.json) continue ;;
      esac
      say "EXTRA    $d/${u##*/}"
    done
  done
}

# --- hooks ---------------------------------------------------------------------
s_hooks() {
  section hooks
  local dir=$CFG/omarchy/hooks found=0 f rel
  # omarchy-hook runs every file in <name>.d/ except *.sample, so a backup
  # left by `omarchy refresh config` (x.sample.bak.<ts>) becomes a live hook.
  while IFS= read -r f; do
    find_ "would RUN as a hook (not *.sample): ${f#"$HOME"/}"
    found=1
  done < <(find "$dir" -path '*.d/*' -type f ! -name '*.sample' \( -name '*.bak*' -o -name '*~' -o -name '*.orig' \) 2>/dev/null)
  while IFS= read -r f; do
    rel=${f#"$CFG"/}
    [[ -e $OP/config/$rel ]] && ! cmp -s "$f" "$OP/config/$rel" && say "outdated sample: $rel"
  done < <(find "$dir" -name '*.sample' 2>/dev/null)
  say "active hooks: $(find "$dir" -type f ! -name '*.sample' 2>/dev/null | sed "s|$dir/||" | tr '\n' ' ')"
  ((found)) || say "ok: no stray backups in hook dirs"
}

# --- packages: new defaults that never arrived, old defaults left behind -------
s_packages() {
  section packages
  local base missing
  base=$(grep -vhE '^\s*(#|$)' "$INSTALL/omarchy-base.packages" 2>/dev/null | awk '{print $1}' | sort -u)
  [[ $(uname -m) == x86_64 && -f $INSTALL/omarchy-x86_64-only.packages ]] &&
    base+=$'\n'$(grep -vhE '^\s*(#|$)' "$INSTALL/omarchy-x86_64-only.packages" | awk '{print $1}')
  # pacman -T resolves provides (nvim -> neovim)
  missing=$(echo "$base" | xargs pacman -T 2>/dev/null | sort -u)
  if [[ -n $missing ]]; then
    say "base packages a fresh install has but this machine doesn't (new defaults never reach old installs, or removed on purpose):"
    echo "$missing" | sed 's/^/! missing: /'
  else
    say "ok: every base package is installed"
  fi
  # Explicit packages from install day that no Omarchy list names anymore and
  # nothing depends on: likely retired defaults.
  local day lists p
  day=$(head -1 /var/log/pacman.log 2>/dev/null | cut -c2-11)
  lists=$(grep -vhE '^\s*(#|$)' "$INSTALL"/*.packages 2>/dev/null | awk '{print $1}' | sort -u)
  # Core system packages the installer pacstraps outside Omarchy's lists.
  local core='^(base|base-devel|linux.*|.*-ucode|sudo|mkinitcpio.*|omarchy-.*|pipewire.*|wireplumber|btrfs-progs|efibootmgr|networkmanager|iwd|git|grub|limine.*)$'
  say "install-day packages no Omarchy list names anymore and nothing depends on (retired defaults, or picked at install):"
  local any=0
  while read -r p; do
    grep -qx "$p" <<<"$lists" && continue
    [[ $p =~ $core ]] && continue
    pacman -Qi "$p" 2>/dev/null | grep -q '^Required By *: None' || continue
    say "  $p"
    any=1
  done < <(grep "^\[$day" /var/log/pacman.log 2>/dev/null | grep -oP '\] installed \K\S+' | sort -u | while read -r p; do pacman -Qqe "$p" 2>/dev/null; done)
  ((any)) || say "  none"
}

# --- boot chain ------------------------------------------------------------------
s_boot() {
  section boot
  local backend hooks
  backend=$(omarchy-boot-backend 2>/dev/null || echo unknown)
  say "boot loader: $backend ($(bootctl status 2>/dev/null | awk '/Current Boot Loader/{getline; sub(/^ *Product: */,""); print; exit}'))"
  say "secure boot: $(bootctl status 2>/dev/null | awk -F': ' '/Secure Boot/{print $2; exit}')"
  if [[ $backend == limine ]]; then
    omarchy-boot-switch --available </dev/null >/dev/null 2>&1 &&
      find_ "still on Limine; systemd-boot (needed for Secure Boot) is available: omarchy-boot-switch" ||
      say "Limine; switch to systemd-boot not available on this machine"
  else
    say "switch state: $(omarchy-boot-switch status </dev/null 2>/dev/null | tr '\n' ' ')"
  fi
  hooks=$(bash -c 'source <(cat /etc/mkinitcpio.conf /etc/mkinitcpio.conf.d/*.conf 2>/dev/null) 2>/dev/null; echo " ${HOOKS[*]} "')
  say "initramfs HOOKS:$hooks"
  if [[ $hooks == *" plymouth "* && $hooks == *" udev "* ]]; then
    [[ -x /usr/lib/omarchy-splash/omarchy-splashd ]] ||
      find_ "LUKS prompt still uses Plymouth: omarchy-splashd not installed (only fresh installs get it; omacom/omarchy#22127)"
  fi
  pacman -Q omarchy-splashd >/dev/null 2>&1 && say "omarchy-splashd: $(pacman -Q omarchy-splashd | cut -d' ' -f2)"
  # Limine leftovers after a switch
  if [[ $backend != limine ]]; then
    pacman -Qq 2>/dev/null | grep -E '^limine' | sed 's/^/! limine package left: /'
    [[ -e /etc/default/limine ]] && find_ "/etc/default/limine left over (unused on $backend)"
    for f in /etc/limine-entry-tool.d/*.conf; do
      [[ -e $f ]] || continue
      pacman -Qo "$f" >/dev/null 2>&1 || find_ "unowned Limine drop-in: $f (its values belong in /etc/cmdline.d/)"
    done
  fi
  [[ -e /usr/share/plymouth/themes/omarchy-boot ]] && find_ "unowned Plymouth theme /usr/share/plymouth/themes/omarchy-boot"
  say "(ESP contents need root: check *.extra.d add-ons with: pkexec find /boot -path '*.extra.d*')"
}

# --- services ----------------------------------------------------------------------
installer_units() { # system units the installer enables unconditionally
  awk '/systemctl enable \\$/{on=1; next} on{gsub(/\\/,""); for(i=1;i<=NF;i++) print $i; if ($0 !~ /\\$/ && !/^[[:space:]]*[A-Za-z0-9@._-]+[[:space:]]*$/) on=0}' \
    "$INSTALL/config/enable-services.sh" 2>/dev/null | grep -E '\.(service|socket|timer|path)$'
  grep -hoE 'systemctl enable [a-z0-9@._-]+\.(service|socket|timer)' "$INSTALL/config/firewall.sh" "$INSTALL/hardware/bluetooth.sh" "$INSTALL/login/greetd.sh" 2>/dev/null | awk '{print $3}'
  echo snapper-cleanup.timer
}
user_units() {
  awk '/^units=\(/{on=1; next} on&&/\)/{on=0} on{print $1}' "$INSTALL/user/first-run/enable-user-units.sh" 2>/dev/null
}

s_services() {
  section services
  local u st bad=0
  systemctl --failed --no-legend --plain 2>/dev/null | sed 's/^/! failed (system): /'
  systemctl --user --failed --no-legend --plain 2>/dev/null | sed 's/^/! failed (user): /'
  for u in $(installer_units | sort -u); do
    st=$(systemctl is-enabled "$u" 2>/dev/null)
    [[ $st == enabled* || $st == static || $st == alias ]] || { find_ "installer enables $u, here: ${st:-not-found}"; bad=1; }
  done
  for u in NetworkManager-wait-online.service systemd-networkd-wait-online.service; do
    [[ $(systemctl is-enabled $u 2>/dev/null) == masked ]] || { find_ "$u should be masked"; bad=1; }
  done
  for u in snapper-timeline.timer systemd-networkd.service iwd.service sddm.service; do
    [[ $(systemctl is-enabled $u 2>/dev/null) == enabled ]] && { find_ "$u is enabled; the installer disables it"; bad=1; }
  done
  for u in $(user_units); do
    st=$(systemctl --user is-enabled "$u" 2>/dev/null)
    [[ $st == enabled* || $st == static ]] || { find_ "user unit $u: ${st:-not-found} (fine if its package isn't installed)"; bad=1; }
  done
  systemctl list-unit-files --no-legend 2>/dev/null | awk '$2=="bad"{print "! bad unit file (dangling link): "$1}'
  systemctl --user list-unit-files --no-legend 2>/dev/null | awk '$2=="bad"{print "! bad user unit file: "$1}'
  find /etc/systemd "$CFG/systemd" -xtype l 2>/dev/null | sed 's/^/! broken unit link: /'
  # per-user enablement that duplicates the global one
  for f in "$CFG"/systemd/user/*.wants/*; do
    [[ -e $f || -L $f ]] || continue
    ls /etc/systemd/user/*.wants/"${f##*/}" >/dev/null 2>&1 && find_ "user link duplicates global enablement: ${f#"$HOME"/}"
    case ${f##*/} in pipewire-pulse.*) [[ -e /etc/systemd/user/sockets.target.wants/pipewire-pulse.socket ]] && find_ "old per-user pipewire-pulse link: ${f#"$HOME"/}" ;; esac
  done
  ((bad)) || say "ok: installer-managed units match a fresh install"
  say "enabled system units outside vendor presets (review for things you didn't add):"
  systemctl list-unit-files --state=enabled --no-legend 2>/dev/null | awk '$3!="enabled"{print "  "$1}' | grep -vE 'dbus-org|@\.service' | tr '\n' ' '
  echo
}

# --- /etc --------------------------------------------------------------------------
s_etc() {
  section etc
  local f n=0
  while IFS= read -r f; do find_ "unmerged: $f"; n=1; done < <(find /etc \( -name '*.pacnew' -o -name '*.pacsave' -o -name '*.pacorig' \) 2>/dev/null)
  ((n)) || say "ok: no .pacnew/.pacsave files"
  for f in /etc/systemd/system/*.d/*.conf; do
    [[ -e $f ]] || continue
    pacman -Qo "$f" >/dev/null 2>&1 && continue
    local d=${f#/etc/systemd/system/}
    if [[ -e $OP/default/systemd/system/$d ]]; then
      cmp -s "$f" "$OP/default/systemd/system/$d" && say "unowned drop-in matches Omarchy default: $f" || find_ "drop-in differs from Omarchy default: $f"
    else
      find_ "unowned systemd drop-in (yours or a leftover): $f"
    fi
  done
  say "modified package config files (most are expected install edits):"
  pacman -Qii 2>/dev/null | awk '/^Name/{n=$3} /\[modified\]/{printf "  %s:%s", n, $1} END{print ""}'
  [[ -d /etc/sddm.conf.d ]] && ! systemctl is-enabled --quiet sddm.service 2>/dev/null && find_ "SDDM config left in /etc/sddm.conf.d (greetd is the login manager now)"
}

# --- shell / bar ------------------------------------------------------------------------
s_shell() {
  section shell
  local user=$CFG/omarchy/shell.json def=$OP/config/omarchy/shell.json
  command -v jq >/dev/null || { say "? jq missing"; return; }
  local ids_def ids_user dis
  ids_def=$(jq -r '.bar.layout | to_entries[] | .value[]?.id' "$def" 2>/dev/null | sort -u)
  ids_user=$(jq -r '.bar.layout | to_entries[] | .value[]?.id' "$user" 2>/dev/null | sort -u)
  dis=$(jq -r '(.disabledPlugins // [])[]' "$user" 2>/dev/null)
  comm -23 <(echo "$ids_def") <(echo "$ids_user") | while read -r id; do
    grep -qx "$id" <<<"$dis" && continue
    find_ "default bar widget not on your bar: $id"
  done
  say "third-party plugins: $(ls "$CFG/omarchy/plugins" 2>/dev/null | tr '\n' ' ')"
  grep -n 'BEGIN ' "$CFG"/hypr/*.lua 2>/dev/null | sed 's/^/plugin-managed block: /'
  if grep -q 'BEGIN ' "$CFG/hypr/monitors.lua" 2>/dev/null && [[ -e $STATE/monitors/settings ]]; then
    find_ "a plugin manages monitors.lua but Omarchy's monitor-panel settings ($STATE/monitors/settings) exist and override it on reload"
  fi
}

# --- home leftovers ------------------------------------------------------------------------
s_home() {
  section home
  find "$CFG" "$HOME/.local/bin" "$HOME/.local/share/applications" -xtype l 2>/dev/null |
    grep -vE '/(lock|.*-runtime|SingletonLock|SingletonSocket|SingletonCookie)$' | sed "s|$HOME|~|; s/^/! broken link: /"
  local f e
  for f in "$HOME"/.local/share/applications/*.desktop; do
    [[ -e $f ]] || continue
    e=$(grep -m1 '^Exec=' "$f" | sed -E 's/^Exec=//; s/^env( [A-Za-z_]+=[^ ]*)+ //' | awk '{print $1}' | tr -d '"')
    [[ -z $e ]] && continue
    command -v "$e" >/dev/null 2>&1 || [[ -x $e ]] || find_ "launcher for missing program: ${f##*/} -> $e"
  done
  local dirs=("$HOME/.local/share/applications" /usr/share/applications /var/lib/flatpak/exports/share/applications "$HOME/.local/share/flatpak/exports/share/applications")
  grep -hE '^[^#[].*=' "$CFG/mimeapps.list" 2>/dev/null | cut -d= -f2 | tr ';' '\n' | sort -u | while read -r d; do
    [[ -z $d ]] && continue
    for x in "${dirs[@]}"; do [[ -e $x/$d ]] && continue 2; done
    find_ "mimeapps.list names missing handler: $d (types: $(grep -E "=.*$d" "$CFG/mimeapps.list" | cut -d= -f1 | tr '\n' ' '))"
  done
  [[ -d $CFG/omarchy/lock-videos || -e $CFG/omarchy/lock-explorer.json ]] && find_ "lock-explorer plugin leftovers in ~/.config/omarchy"
}

# --- defaults ------------------------------------------------------------------------------
s_defaults() {
  section defaults
  local b
  b=$(omarchy default browser 2>/dev/null)
  say "browser: $b | editor: $(omarchy default editor 2>/dev/null) | terminal: $(omarchy default terminal 2>/dev/null || echo '?')"
  case $b in
    chromium* | chrome* | google-chrome* | brave* | edge* | microsoft-edge* | vivaldi* | helium*) ;;
    *) local cb=""
      for p in google-chrome chromium; do pacman -Q $p >/dev/null 2>&1 && cb+="$p "; done
      say "web apps need a Chromium-based browser when the default isn't one; installed: ${cb:-none}"
      [[ -z $cb ]] && find_ "no Chrome/Chromium installed: Omarchy web apps won't launch" ;;
  esac
}

all=(version configs hooks packages boot services etc shell home defaults)
sections=("$@")
((${#sections[@]})) || sections=("${all[@]}")
for s in "${sections[@]}"; do
  if declare -F "s_$s" >/dev/null; then "s_$s"; else say "? unknown section: $s (have: ${all[*]})"; fi
done
exit 0
