-- Kitty keyboard protocol: Ctrl+Shift+- arrives as <C-S--> instead of <c-_>,
-- mirror LazyVim's hide_underscore key so it hides any snacks terminal it's pressed in
return {
  "folke/snacks.nvim",
  opts = {
    terminal = {
      win = {
        keys = {
          hide_ctrl_shift_minus = { "<C-S-->", "hide", desc = "which_key_ignore", mode = "t" },
        },
      },
    },
  },
}
