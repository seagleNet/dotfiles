# Activate mise right after PATH (00-path.fish) and before the conf.d files
# that check for tools mise may provide (bat, fd, eza, nvim, kubectl, ...).
# Neither mise.run's ~/.local/bin/mise nor Arch's package activates itself
# (the package only ships completions), so do it here for whichever is on PATH.
command -q mise; or return

# MISE_SHELL is exported, so it is inherited from a parent shell (e.g. fish
# started from bash) whose hooks this shell does not have. Check for the hook
# function instead, so activation is only skipped if this shell already has it.
functions -q __mise_env_eval; and return

if status is-interactive
    mise activate fish | source
else
    # scripts and `fish -c` get no prompt hooks; shims put tools on PATH
    mise activate fish --shims | source
end
