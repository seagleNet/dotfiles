-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
-- Add any additional keymaps here

-- Windows Terminal now sends Ctrl+Shift+- as <C-S--> instead of <C-_>
vim.keymap.set({ "n", "t" }, "<C-S-->", function()
  Snacks.terminal.focus(nil, { cwd = LazyVim.root() })
end, { desc = "which_key_ignore" })

-- Swiss layout: Ctrl+ü used to act as Ctrl+[ (Escape); with the kitty keyboard protocol it arrives as <C-ü>
vim.keymap.set({ "i", "x", "s", "c", "o", "t" }, "<C-ü>", "<Esc>", { desc = "which_key_ignore" })
