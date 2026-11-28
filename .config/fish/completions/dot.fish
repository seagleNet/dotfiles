# dot wraps git against the bare dotfiles repo: reuse git's completions,
# pointed at that repo, and add dot's own subcommands.

function __dot_git_complete
    set -lx GIT_DIR ~/.dotfiles
    set -lx GIT_WORK_TREE ~
    complete -C (commandline -cp | string replace -r '^\s*\S+' git)
end

function __dot_secret_names
    test -f ~/.config/dotfiles/secrets; or return
    string match -rv '^\s*(#|$)' <~/.config/dotfiles/secrets | string replace -r '\s.*' ''
end

set -l dot_cmds bootstrap setup ai-commit aic secrets secret

complete -c dot -f
complete -c dot -n "not __fish_seen_subcommand_from $dot_cmds" -a '(__dot_git_complete)'
complete -c dot -n __fish_use_subcommand -a bootstrap -d 'Clone dotfiles onto a fresh machine'
complete -c dot -n __fish_use_subcommand -a setup -d 'Install fisher and omarchy plugins, set the font'
complete -c dot -n __fish_use_subcommand -a ai-commit -d 'Commit staged changes with a message by Claude'
complete -c dot -n __fish_use_subcommand -a secrets -d 'Sync private files with Bitwarden'

complete -c dot -n '__fish_seen_subcommand_from secrets secret; and not __fish_seen_subcommand_from add list ls lock pull push rm remove status st' \
    -a 'add list lock pull push rm status'
complete -c dot -n '__fish_seen_subcommand_from secrets secret; and __fish_seen_subcommand_from list ls pull push rm remove status st' \
    -a '(__dot_secret_names)'
complete -c dot -n '__fish_seen_subcommand_from secrets secret; and __fish_seen_subcommand_from rm remove' \
    -l keep-vault -d 'Keep the Bitwarden item'
# dot secrets add <name> <file>: complete the file once a name is given
complete -c dot -n '__fish_seen_subcommand_from secrets secret; and __fish_seen_subcommand_from add; and test (count (commandline -xpc)) -ge 4' -F
