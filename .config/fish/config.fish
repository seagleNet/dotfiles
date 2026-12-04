# PATH and mise are set up in conf.d/00-path.fish and conf.d/01-mise.fish,
# which fish sources before this file and before the other conf.d files.

if status is-interactive
    set fish_greeting
    set -g fish_key_bindings fish_vi_key_bindings
    # --print-full-init avoids a second starship spawn via psub
    type -q starship; and starship init fish --print-full-init | source
end
