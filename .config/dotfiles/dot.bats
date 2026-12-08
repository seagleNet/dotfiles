#!/usr/bin/env bats
# Tests for ~/.local/bin/dot that need no Bitwarden, network or omarchy.
# Run: bats ~/.config/dotfiles/dot.bats

DOT="$BATS_TEST_DIRNAME/../../.local/bin/dot"

setup() {
    export HOME=$BATS_TEST_TMPDIR/home DOT_DIR=$BATS_TEST_TMPDIR/home/.dotfiles
    # the user's git config (signing, hooks, editor) stays out of the tests
    export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_EDITOR=true
    export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
    # never reuse the real, maybe unlocked, cached bw serve
    export XDG_RUNTIME_DIR=$BATS_TEST_TMPDIR/run
    mkdir -p -m 700 "$XDG_RUNTIME_DIR"
    mkdir -p "$HOME/.config/dotfiles" "$HOME/bin"
    # a bug that gets past the checks must never reach the real vault
    printf '#!/bin/sh\necho "bw stub called" >&2\nexit 99\n' >"$HOME/bin/bw"
    printf '#!/bin/sh\ntouch "$HOME/claude-called"\ncat "$HOME/reply"\n' >"$HOME/bin/claude"
    chmod +x "$HOME/bin/bw" "$HOME/bin/claude"
    export PATH="$HOME/bin:$PATH"
    git init -q --bare "$DOT_DIR"
    dotfn write_hook
}

teardown() {
    # fake bw serve processes a failed test left running
    [[ ! -f $HOME/bw-started ]] || xargs kill <"$HOME/bw-started" 2>/dev/null || true
}

g() { git --git-dir="$DOT_DIR" --work-tree="$HOME" "$@"; }

# dotfn <function> [args...]: call one of dot's functions, in a subshell so
# dot's set -euo pipefail stays out of bats. Stubs can be defined in $STUBS.
dotfn() { bash -c 'source "$1" && eval "${STUBS-}" && shift && "$@"' _ "$DOT" "$@"; }

# stage <file> <content>
stage() {
    mkdir -p "$(dirname "$HOME/$1")"
    printf '%s\n' "$2" >"$HOME/$1"
    g add "$HOME/$1"
}

hook() { GIT_DIR=$DOT_DIR GIT_WORK_TREE=$HOME run "$DOT_DIR/hooks/pre-commit"; }

denylist() { printf '%s\n' "$@" >"$HOME/.config/dotfiles/denylist"; }

secrets() { printf '%s\n' "$@" >"$HOME/.config/dotfiles/secrets"; }

# --- denylist hook ---

@test "hook: no denylist, everything passes" {
    stage a 'secret-host.example'
    hook
    [ "$status" -eq 0 ]
}

@test "hook: matching added line is blocked" {
    denylist '# comment' 'secret-host'
    stage a 'ssh Secret-Host.example'
    hook
    [ "$status" -eq 1 ]
    [[ $output == *"commit blocked"*"Secret-Host"* ]]
}

@test "hook: clean line passes" {
    denylist 'secret-host'
    stage a 'nothing to see'
    hook
    [ "$status" -eq 0 ]
}

@test "hook: invalid regex blocks instead of passing" {
    denylist 'foo('
    stage a 'anything'
    hook
    [ "$status" -eq 1 ]
    [[ $output == *"failed"* ]]
}

@test "hook: added line starting with '++ ' is checked" {
    denylist 'secret-host'
    stage a '++ secret-host'
    hook
    [ "$status" -eq 1 ]
}

@test "hook: file name and removed lines don't match" {
    stage secret-host.txt 'old'
    g commit -qm init --no-verify
    denylist 'secret-host' 'old'
    stage secret-host.txt 'new'
    hook
    [ "$status" -eq 0 ]
}

# --- secrets without bitwarden ---

@test "excludes: secret paths and their temp/backup copies are ignored" {
    secrets 'ssh .ssh/config'
    dotfn write_excludes
    g check-ignore -q --no-index "$HOME/.ssh/config"
    g check-ignore -q --no-index "$HOME/.ssh/config.Ab12Cd"
    g check-ignore -q --no-index "$HOME/.ssh/config.dot-bak"
    ! g check-ignore -q --no-index "$HOME/.ssh/known_hosts"
}

@test "fits_note: small text is a note, large, NUL and non-UTF-8 are attachments" {
    printf 'héllo\n' >"$HOME/text"
    head -c 7001 /dev/zero | tr '\0' a >"$HOME/large"
    printf 'a\0b' >"$HOME/nul"
    printf 'a\377b' >"$HOME/latin1"
    dotfn fits_note "$HOME/text"
    ! dotfn fits_note "$HOME/large"
    ! dotfn fits_note "$HOME/nul"
    ! dotfn fits_note "$HOME/latin1"
}

@test "secrets rm --keep-vault: drops only that line and its exclude" {
    secrets '# mine' 'ssh   .ssh/config' 'aws   .aws/credentials'
    run "$DOT" secrets rm --keep-vault ssh
    [ "$status" -eq 0 ]
    [ "$(cat "$HOME/.config/dotfiles/secrets")" = $'# mine\naws   .aws/credentials' ]
    ! grep -q ssh "$DOT_DIR/info/exclude"
    grep -qx /.aws/credentials "$DOT_DIR/info/exclude"
}

@test "secrets list: columns fit the longest name" {
    secrets 'ssh .ssh/config' 'ssh-key-google_compute_engine .ssh/google_compute_engine'
    run "$DOT" secrets list
    [ "$status" -eq 0 ]
    # FILE starts at the same offset on every line
    [ "$(awk '{ print index($0, $2) }' <<<"$output" | sort -u | wc -l)" -eq 1 ]
}

@test "secrets rm: unknown name changes nothing" {
    secrets 'ssh .ssh/config'
    run "$DOT" secrets rm --keep-vault nope
    [ "$status" -eq 1 ]
    [ "$(cat "$HOME/.config/dotfiles/secrets")" = 'ssh .ssh/config' ]
}

@test "secrets add: bad input is refused before bitwarden, list unchanged" {
    secrets 'ssh .ssh/config'
    mkdir -p "$HOME/.ssh" "$HOME/dir with space" "$BATS_TEST_TMPDIR/out"
    touch "$HOME/.ssh/config" "$HOME/new" "$HOME/dir with space/f" "$BATS_TEST_TMPDIR/out/f"
    stage tracked 'x'
    cp "$HOME/.config/dotfiles/secrets" "$BATS_TEST_TMPDIR/before"

    local args
    for args in 'Bad|new' 'x|missing' "x|$BATS_TEST_TMPDIR/out/f" "x|dir with space/f" \
        'ssh|new' 'x|.ssh/config' 'x|tracked'; do
        (
            cd "$HOME" && run "$DOT" secrets add "${args%%|*}" "${args#*|}"
            [ "$status" -eq 1 ] || {
                echo "accepted: $args: $output"
                false
            }
            [[ $output != *"bw stub called"* ]]
        )
    done
    cmp "$HOME/.config/dotfiles/secrets" "$BATS_TEST_TMPDIR/before"
}

# --- cached bw serve ---

# A fake `bw serve`: an unlocked, empty vault on the unix socket it's given,
# logging its pid to ~/bw-started.
fake_bw() {
    cat >"$HOME/bin/bw" <<'EOF'
#!/bin/bash
[[ $1 == serve ]] || exit 99
echo $$ >>"$HOME/bw-started"
exec python3 -I -c '
import json, os, socketserver, sys
from http.server import BaseHTTPRequestHandler

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args): pass
    def reply(self):
        with open(os.environ["HOME"] + "/bw-requests", "a") as log:
            log.write(self.path + "\n")
        data = {"template": {"status": "unlocked"}} if self.path == "/status" else {"data": []}
        body = json.dumps({"success": True, "data": data}).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    do_GET = do_POST = reply

class Server(socketserver.UnixStreamServer):
    def get_request(self):
        return self.socket.accept()[0], ("local", 0)

Server(sys.argv[1], Handler).serve_forever()
' "${3#unix://}"
EOF
}

bw_dir() { echo "$XDG_RUNTIME_DIR/dot-bw-$UID"; }

@test "bw serve: reused by the next run, stopped once idle, then started again" {
    fake_bw
    export DOT_BW_IDLE=3
    # timeout: a lock leaked to the server would hang the second run
    run timeout 20 "$DOT" secrets status
    [ "$status" -eq 0 ]
    run timeout 20 "$DOT" secrets status
    [ "$status" -eq 0 ]
    [ "$(wc -l <"$HOME/bw-started")" -eq 1 ]
    [ -S "$(bw_dir)/bw.sock" ]

    local i
    for ((i = 0; i < 100; i++)); do
        [[ -S $(bw_dir)/bw.sock ]] || break
        sleep 0.1
    done
    [ ! -S "$(bw_dir)/bw.sock" ]
    ! kill -0 "$(cat "$HOME/bw-started")" 2>/dev/null

    run timeout 20 "$DOT" secrets status
    [ "$status" -eq 0 ]
    [ "$(wc -l <"$HOME/bw-started")" -eq 2 ]
}

@test "secrets lock: locks and stops a running server, never starts one" {
    fake_bw
    run "$DOT" secrets lock
    [ "$status" -eq 0 ]
    [[ $output == *"nothing to lock"* ]]
    [ ! -e "$HOME/bw-started" ]

    run timeout 20 "$DOT" secrets status
    [ "$status" -eq 0 ]
    run "$DOT" secrets lock
    [ "$status" -eq 0 ]
    [[ $output == *"locked the vault and stopped bw serve"* ]]
    grep -qx /lock "$HOME/bw-requests"
    [ ! -S "$(bw_dir)/bw.sock" ]
    ! kill -0 "$(cat "$HOME/bw-started")" 2>/dev/null
}

@test "bw serve: refuses a socket directory that isn't a private one of ours" {
    fake_bw
    mkdir "$BATS_TEST_TMPDIR/elsewhere"
    ln -s "$BATS_TEST_TMPDIR/elsewhere" "$(bw_dir)"
    run timeout 20 "$DOT" secrets status
    [ "$status" -eq 1 ]
    [[ $output == *"isn't a directory of yours"* ]]
    [ ! -e "$HOME/bw-started" ]
}

@test "bw serve: invalid DOT_BW_IDLE is refused" {
    fake_bw
    DOT_BW_IDLE=0 run "$DOT" secrets status
    [ "$status" -eq 1 ]
    [[ $output == *"DOT_BW_IDLE"* ]]
}

# --- bootstrap ---

# src_repo <dir> <file>...: a repo to bootstrap from, tracking the given files
src_repo() {
    local dir=$1 f
    shift
    git init -q "$dir"
    for f in "$@"; do
        mkdir -p "$(dirname "$dir/$f")"
        echo "tracked $f" >"$dir/$f"
    done
    git -C "$dir" add -A
    git -C "$dir" commit -qm init
}

bootstrap() {
    rm -rf "$DOT_DIR"
    STUBS='mise_bootstrap() { :; }; cmd_setup() { :; }' run dotfn cmd_bootstrap "file://$1"
}

@test "bootstrap: refuses a repo that isn't dotfiles, nothing changes" {
    src_repo "$BATS_TEST_TMPDIR/src" .bashrc
    echo mine >"$HOME/.bashrc"
    bootstrap "$BATS_TEST_TMPDIR/src"
    [ "$status" -eq 1 ]
    [[ $output == *"not a dotfiles repo"* ]]
    [ ! -e "$DOT_DIR" ]
    [ "$(cat "$HOME/.bashrc")" = mine ]
    [ ! -e "$HOME/.dotfiles-backup" ]
}

@test "bootstrap: backs up existing files, checks out, no .git in HOME" {
    src_repo "$BATS_TEST_TMPDIR/src" .local/bin/dot .config/fish/config.fish 'odd näme'
    mkdir -p "$HOME/.config/fish"
    echo mine >"$HOME/.config/fish/config.fish"
    echo mine >"$HOME/odd näme"
    bootstrap "$BATS_TEST_TMPDIR/src"
    [ "$status" -eq 0 ]
    [ "$(cat "$HOME/.config/fish/config.fish")" = 'tracked .config/fish/config.fish' ]
    [ "$(cat "$HOME"/.dotfiles-backup/*/.config/fish/config.fish)" = mine ]
    [ "$(cat "$HOME"/.dotfiles-backup/*/'odd näme')" = mine ]
    [ ! -e "$HOME/.git" ]
    [ "$(g config status.showUntrackedFiles)" = no ]
}

# --- starship ---

starship_preset() {
    cat >"$HOME/preset.toml" <<'EOF'
format = "$all"

[git_branch]
symbol = " "
style = "bold purple"

[custom.foo]
command = "echo hi"
when = true

[[battery.display]]
threshold = 10
style = "red"
EOF
    mkdir -p "$HOME/.config/starship"
}

build_starship() {
    STUBS='starship() { cat "$HOME/preset.toml"; }' run dotfn build_starship
}

@test "starship: personal.toml wins, preset tables survive" {
    starship_preset
    cat >"$HOME/.config/starship/personal.toml" <<'EOF'
add_newline = false

[git_branch]
style = "green"
EOF
    build_starship
    [ "$status" -eq 0 ]
    python3 -I -c '
import sys, tomllib
c = tomllib.load(open(sys.argv[1], "rb"))
assert c["add_newline"] is False
assert c["git_branch"] == {"symbol": " ", "style": "green"}, c["git_branch"]
assert c["custom"]["foo"]["when"] is True
assert c["battery"]["display"] == [{"threshold": 10, "style": "red"}]
' "$HOME/.config/starship.toml"
}

@test "starship: unsupported value or a misread key leaves the old file" {
    starship_preset
    echo old >"$HOME/.config/starship.toml"
    # a date the writer can't emit, then a dotted key it would write as nested tables
    for personal in 'x = 1979-05-27' $'["a.b"]\nx = 1'; do
        printf '%s\n' "$personal" >"$HOME/.config/starship/personal.toml"
        build_starship
        [[ $output == *"left unchanged"* ]]
        [ "$(cat "$HOME/.config/starship.toml")" = old ]
    done
    [ -z "$(find "$HOME/.config" -name 'starship.toml.*')" ]
}

# --- git hooks: rebuild generated files ---

# A remote at $UP with one commit, checked out into $HOME. The hooks run
# ~/.local/bin/dot, and an omarchy-theme-refresh stub counts its runs.
remote_setup() {
    UP=$BATS_TEST_TMPDIR/up
    git init -q -b master "$UP"
    up_commit a base
    mkdir -p "$HOME/.local/bin"
    ln -s "$(realpath "$DOT")" "$HOME/.local/bin/dot"
    printf '#!/bin/sh\necho run >>"$HOME/refreshed"\n' >"$HOME/bin/omarchy-theme-refresh"
    chmod +x "$HOME/bin/omarchy-theme-refresh"
    g remote add origin "$UP"
    g fetch -q origin
    g reset -q --hard origin/master
    g branch -q --set-upstream-to=origin/master
}

# up_commit <file> <content>: commit a change on the remote
up_commit() {
    mkdir -p "$(dirname "$UP/$1")"
    printf '%s\n' "$2" >"$UP/$1"
    git -C "$UP" add "$1"
    git -C "$UP" commit -qm "$1"
}

refreshes() { if [[ -f $HOME/refreshed ]]; then wc -l <"$HOME/refreshed"; else echo 0; fi; }

TPL=.config/omarchy/themed/fish.theme.tpl

@test "git hooks: fast-forward pull of a template refreshes the theme once" {
    remote_setup
    up_commit "$TPL" one
    g pull -q --rebase
    [ "$(refreshes)" -eq 1 ]
}

@test "git hooks: pull rebasing local commits refreshes the theme once" {
    remote_setup
    stage b local
    g commit -qm local
    up_commit "$TPL" one
    g pull -q --rebase
    [ "$(g log --format=%s -1)" = local ]
    [ "$(refreshes)" -eq 1 ]
}

@test "git hooks: unrelated pull, amend and file checkout run nothing" {
    remote_setup
    up_commit a changed
    g pull -q --rebase
    stage b local
    g commit -qm local
    stage b amended
    g commit -q --amend --no-edit
    g checkout -q HEAD~1 -- a
    [ "$(refreshes)" -eq 0 ]
}

@test "git hooks: switching to a branch with another template refreshes" {
    remote_setup
    up_commit "$TPL" one
    g fetch -q origin
    g checkout -q -b other origin/master
    [ "$(refreshes)" -eq 1 ]
}

@test "git hooks: a missing command is skipped and the pull succeeds" {
    remote_setup
    rm "$HOME/bin/omarchy-theme-refresh"
    up_commit "$TPL" one
    run g pull -q --rebase
    [ "$status" -eq 0 ]
    [ -f "$HOME/$TPL" ]
}

# --- ai-commit ---

@test "ai-commit: denylisted staged line never reaches claude" {
    denylist 'secret-host'
    stage a 'secret-host'
    run "$DOT" ai-commit
    [ "$status" -eq 1 ]
    [ ! -e "$HOME/claude-called" ]
}

@test "ai-commit: drops code fences, wraps the body, keeps the subject whole" {
    local subject='dot: a subject line that is deliberately longer than seventy-two characters'
    printf '```\n%s\n\n%s\n```\n' "$subject" \
        "$(printf 'word %.0s' {1..40})" >"$HOME/reply"
    stage a 'fine'
    run "$DOT" ai-commit
    [ "$status" -eq 0 ]
    [ -e "$HOME/claude-called" ]
    [[ $output == *"over 72"* ]]
    local msg
    msg=$(g log -1 --format=%B)
    [ "$(head -n1 <<<"$msg")" = "$subject" ]
    [[ $msg != *'```'* ]]
    ! sed 1d <<<"$msg" | grep -qE '.{73}'
    [ "$(sed 1d <<<"$msg" | grep -c word)" -gt 1 ]
}
