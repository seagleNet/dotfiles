# Syntax colors from the current Omarchy theme (rendered from
# ~/.config/omarchy/themed/fish.theme.tpl). The theme-set hook bumps
# __omarchy_theme_generation so running shells recolor too. Without
# Omarchy (e.g. on servers) the link dangles, so fall back to rose_pine.
status is-interactive; or return

function __omarchy_fish_theme --on-variable __omarchy_theme_generation
    if test -r ~/.config/fish/themes/omarchy.theme
        fish_config theme choose omarchy
    else
        fish_config theme choose rose_pine
    end
end
__omarchy_fish_theme
