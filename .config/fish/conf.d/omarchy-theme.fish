# Syntax colors from the current Omarchy theme (rendered from
# ~/.config/omarchy/themed/fish.theme.tpl). The theme-set hook bumps
# __omarchy_theme_generation so running shells recolor too.
status is-interactive; or return

function __omarchy_fish_theme --on-variable __omarchy_theme_generation
    test -r ~/.config/fish/themes/omarchy.theme; and fish_config theme choose omarchy
end
__omarchy_fish_theme
