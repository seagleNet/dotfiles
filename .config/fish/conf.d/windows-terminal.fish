# Tell Windows Terminal the current directory (OSC 9;9) so that
# "Duplicate tab" / "Split pane" open in the same directory.
if test -n "$WT_SESSION"
    function __wt_report_cwd --on-event fish_prompt
        printf "\e]9;9;%s\e\\" (wslpath -w "$PWD")
    end
end
