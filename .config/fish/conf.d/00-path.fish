# PATH comes first: fish sources conf.d/ alphabetically and config.fish only
# after all of it, so anything that looks for a tool (mise activation, abbrs in
# aliases.fish, kube.fish, variables.fish) must find these directories already
# on PATH. Same list as ~/.config/shell/path.sh for sh/bash.

# google-cloud-sdk install in $HOME
if test -f "$HOME/google-cloud-sdk/path.fish.inc"
    source "$HOME/google-cloud-sdk/path.fish.inc"
end

# -g keeps these session-scoped instead of persisting in fish_user_paths;
# missing directories are skipped, so this is safe to share across machines.
# The first one listed ends up first in PATH.
set -l gem_bins $HOME/.local/share/gem/ruby/*/bin
fish_add_path -g \
    $HOME/bin \
    $HOME/.npm/bin \
    $HOME/.krew/bin \
    $HOME/.local/bin \
    $HOME/.cargo/bin \
    $HOME/go/bin \
    $gem_bins \
    /opt/google-cloud-cli/bin
