#!/bin/bash
# Read-only: what did the last Omarchy update change, and does it affect this
# machine? Unpacks the omarchy packages from before and after the update out of
# pacman's cache, diffs them, and compares the changes with the user's files.
# Never uses sudo; writes only to the work dir. Asks GitHub for the commit list.
#
# Usage: update-diff.sh WORKDIR   (new or empty directory, e.g. in the scratchpad)
# Lines starting with "!" need a look; "?" means a check couldn't run.

set -u
export LC_ALL=C

LOG=/var/log/pacman.log
CACHE=/var/cache/pacman/pkg
STATE=${XDG_STATE_HOME:-$HOME/.local/state}/omarchy
CFG=${XDG_CONFIG_HOME:-$HOME/.config}

work=${1:?usage: update-diff.sh WORKDIR}
mkdir -p "$work" || exit 1
work=$(cd "$work" && pwd)
[[ -z $(ls -A "$work") ]] || {
  echo "not empty: $work" >&2
  exit 1
}
mkdir "$work/old" "$work/new"

section() { printf '\n## %s\n' "$1"; }

# --- the update: from the last full upgrade that moved omarchy to the log's end
start=$(awk '/starting full system upgrade/{s=NR}
  /\[ALPM\] upgraded omarchy(-dev)? \(/{hit=s} END{print hit}' "$LOG")
[[ -n $start ]] || {
  echo "? no Omarchy update found in $LOG"
  exit 1
}
tail -n "+$start" "$LOG" >"$work/pacman.log"

section update
echo "started: $(head -1 "$work/pacman.log" | cut -c2-20)"
# name old new; a package upgraded twice keeps its first old and last new version
awk '/\[ALPM\] (upgraded|downgraded) /{
  gsub(/[()]/, ""); n=$4; if (!(n in o)) o[n]=$5; v[n]=$7 }
  END{for (n in o) print n, o[n], v[n]}' "$work/pacman.log" | sort >"$work/versions"
echo "packages changed: $(wc -l <"$work/versions")"
grep -E '^omarchy' "$work/versions" | sed 's/^/  /'
echo "first version number changed (read their release notes if the user uses them):"
awk '{a=$2; b=$3; sub(/^[0-9]+:/,"",a); sub(/^[0-9]+:/,"",b)
  split(a,x,/[.-]/); split(b,y,/[.-]/); if (x[1]!=y[1]) print "  " $0}' "$work/versions"
grep -oE '\[ALPM\] (installed|removed) .*' "$work/pacman.log" | sed 's/^\[ALPM\]/ /'
grep -E '\[ALPM\] (warning|error)|\[ALPM-SCRIPTLET\].*([Ee]rror|[Ff]ailed)' "$work/pacman.log" | sed 's/^/! /'

# --- unpack before and after
# shellcheck disable=SC2034 # old and new are read through ${!side}
while read -r name old new; do
  case $name in
    omarchy-themes-*) continue ;; # wallpapers and videos only
    omarchy*) ;;
    *) continue ;;
  esac
  for side in old new; do
    f=$(compgen -G "$CACHE/$name-${!side}-*.pkg.tar.zst" | head -1)
    if [[ -z $f ]]; then
      echo "? $name ${!side} is not in the package cache; its diff below is incomplete"
    else
      bsdtar -xf "$f" -C "$work/$side" --exclude '.MTREE' --exclude '.BUILDINFO' --exclude '.INSTALL' 2>/dev/null
      # keep each package's own metadata, for dependency changes
      mkdir -p "$work/$side/pkginfo"
      grep -E '^(depend|optdepend|conflict|replaces|provides) ' "$work/$side/.PKGINFO" >"$work/$side/pkginfo/$name"
      rm -f "$work/$side/.PKGINFO"
    fi
  done
done <"$work/versions"

cd "$work" || exit 1
git diff --no-index --no-prefix old new >update.diff
git diff --no-index --no-renames --name-status old new | sed -E 's#\t(old|new)/#\t#' >files

section "upstream commits"
# dev versions end in .g<commit>; stable ones are tags
ref() { sed -E 's/-[0-9.]+$//; /\.g[0-9a-f]+$/{s/.*\.g//;q}; s/^/v/' <<<"$1"; }
read -r _ from to < <(grep -E '^omarchy(-dev)? ' versions)
if ! timeout 30 gh api "repos/omacom/omarchy/compare/$(ref "$from")...$(ref "$to")?per_page=100" \
  --jq '"\(.total_commits) commits (first 100 shown)", (.commits[].commit.message | split("\n")[0])' >commits 2>/dev/null; then
  echo "? couldn't list commits $from -> $to; judge from the diff alone"
else
  grep -v '^Update translations' commits
fi

section "changed files"
echo "full diff: $work/update.diff ($(wc -l <files) files); left out here: images, translations, tests, duplicates"
grep -vE '\.(png|webp|ttf)$|/i18n/|/tests?/|locale|etc/skel/\.local/state|usr/share/omarchy/bin/' files

section "new or changed migrations"
updated_from=$(date -d "$(head -1 pacman.log | cut -c2-25)" +%s)
while read -r st f; do
  b=${f##*/}
  marker=$STATE/migrations/$b
  if [[ $st == D ]]; then
    state="deleted upstream"
  elif [[ -e $STATE/migrations/skipped/$b ]]; then
    state="! SKIPPED"
  elif [[ ! -e $marker ]]; then
    state="! PENDING"
  elif (($(stat -c %Y "$marker") >= updated_from)); then
    state="ran in this update"
  else
    # a migration runs once, so a later change to it never reaches this machine
    state="! CHANGED after it ran here on $(date -r "$marker" +%F)"
  fi
  echo "$state: $b  $(grep -m1 '^echo' "new/$f" 2>/dev/null | cut -c6- | tr -d '"')"
  # the conditions that decide whether it did anything on this machine
  grep -hoE '\bomarchy-(hw|pkg|battery|cmd)-[a-z0-9-]+( [A-Za-z0-9_.,+-]+)*' "new/$f" 2>/dev/null |
    sort -u | sed 's/^/    checks: /'
done < <(grep -E 'usr/share/omarchy/migrations/' files)

section "new options (opt-in: nothing turns these on for the user)"
menu=usr/share/omarchy/default/omarchy/omarchy-menu.jsonc
ids() { grep -oE '^ *"[a-z0-9.-]+": *\{.*"label": *"[^"]*"' "$1" 2>/dev/null | sed -E 's/^ *"([^"]+)".*"label": *"([^"]*)"/\1 (\2)/' | sort; }
comm -13 <(ids "old/$menu") <(ids "new/$menu") | sed 's/^/menu added or renamed: /'
comm -23 <(ids "old/$menu") <(ids "new/$menu") | sed 's/^/menu gone or renamed: /'
for f in $(awk '$1=="A" && $2 ~ /^usr\/bin\//{print $2}' files); do
  echo "command: ${f##*/}  $(sed -n 's/^# omarchy:summary=//p' "new/$f")"
done
shelljson=usr/share/omarchy/config/omarchy/shell.json
keys() { jq -r 'paths(scalars) | map(tostring) | join(".")' "$1" 2>/dev/null | sort; }
comm -13 <(keys "old/$shelljson") <(keys "new/$shelljson") | sed 's/^/shell.json key: /'
diff <(cat old/usr/share/omarchy/default/hypr/bindings/*.lua 2>/dev/null) \
  <(cat new/usr/share/omarchy/default/hypr/bindings/*.lua 2>/dev/null) | grep '^[<>]' | sed 's/^/binding: /'

section "package lists"
for f in $(grep -E 'install/.*\.packages$' files | cut -f2); do
  diff "old/$f" "new/$f" 2>/dev/null | grep '^[<>]' | sed "s|^|${f##*/}: |"
done
comm -13 <(grep -vhE '^\s*(#|$)' old/usr/share/omarchy/install/omarchy-base.packages 2>/dev/null | sort) \
  <(grep -vhE '^\s*(#|$)' new/usr/share/omarchy/install/omarchy-base.packages 2>/dev/null | sort) |
  xargs -r pacman -T | sed 's/^/! new default, not installed here: /'

section "config defaults vs yours"
n=0
for f in $(grep -E 'usr/share/omarchy/config/' files | cut -f2); do
  n=1
  rel=${f#usr/share/omarchy/config/}
  if [[ ! -e new/$f ]]; then
    [[ -e $CFG/$rel ]] && echo "! default deleted upstream, you still have: $rel"
  elif [[ ! -e $CFG/$rel ]]; then
    echo "! you don't have: $rel"
  elif cmp -s "new/$f" "$CFG/$rel"; then
    echo "current: $rel"
  elif cmp -s "old/$f" "$CFG/$rel"; then
    echo "! yours is the unedited old default: $rel"
  else echo "! default changed and yours is customized: $rel"; fi
done
((n)) || echo "ok: no shipped config changed"

section "your references to removed commands"
n=0
for c in $(awk '$1=="D" && $2 ~ /^usr\/bin\//{sub(/.*\//,"",$2); print $2}' files); do
  hits=$(grep -rlIw --exclude-dir=.git -- "$c" "$CFG"/{hypr,omarchy,fish,systemd} "$HOME/.local/bin" 2>/dev/null)
  [[ -n $hits ]] && {
    echo "! $c, used in: $hits"
    n=1
  }
done
((n)) || echo "ok: none"

section "state now"
n=0
while read -r u; do [[ -n $u ]] && {
  echo "! failed unit: $u"
  n=1
}; done < <(
  systemctl --failed --no-legend --plain 2>/dev/null
  systemctl --user --failed --no-legend --plain 2>/dev/null
)
((n)) || echo "ok: no failed units"
[[ -d /usr/lib/modules/$(uname -r) ]] && echo "ok: running kernel $(uname -r) is installed" ||
  echo "! running kernel $(uname -r) is gone from disk: reboot"
updated=$(date -d "$(tail -1 "$work/pacman.log" | cut -c2-25)" +%s)
booted=$(awk '/^btime/{print $2}' /proc/stat)
((booted > updated)) && echo "ok: rebooted since the update" || echo "not rebooted since the update"
[[ $(omarchy version) == "$(awk '/^omarchy(-dev)? /{print $3}' versions)" ]] || echo "! omarchy version doesn't match the update"
find /etc \( -name '*.pacnew' -o -name '*.pacsave' \) -newermt "@$(date -d "$(head -1 pacman.log | cut -c2-25)" +%s)" 2>/dev/null | sed 's/^/! new since the update: /'
