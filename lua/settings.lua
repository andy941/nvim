-- change cursor shape in insert/normal mode
vim.cmd([[
let &t_SI = "\<Esc>[6 q" " INSERT - solid line
let &t_SR = "\<Esc>[4 q" " REPLACE - solid underscore
let &t_EI = "\<Esc>[2 q" " NORMAL(else) - solid square
]])

vim.cmd("filetype plugin indent on")
vim.cmd("syntax enable")

vim.cmd([[
set ssop-=options    " do not store global and local values in a session
set ssop-=folds      " do not store folds
set ssop+=globals    " required by Bufferline
]])

-- choose a leader key
vim.cmd([[let mapleader=" "]])

vim.opt.termguicolors = true
vim.opt.tabstop = 2
vim.opt.softtabstop = 2
vim.opt.shiftwidth = 2
vim.opt.expandtab = true
vim.opt.smartindent = true
vim.opt.autoindent = true
vim.opt.swapfile = false
vim.opt.encoding = "utf-8"
vim.opt.splitright = true
vim.opt.splitbelow = true
vim.opt.hidden = true
vim.opt.autowriteall = true
vim.opt.updatetime = 20
vim.opt.shortmess = "acsFW"
vim.opt.hlsearch = true
vim.opt.incsearch = true
vim.opt.inccommand = "nosplit"
vim.opt.wildmenu = true
vim.opt.wildignore = "*.o"
vim.opt.wildmode = "full"
vim.opt.equalalways = false
vim.opt.laststatus = 3 -- Global statusline
vim.opt.cmdheight = 1
vim.opt.scrolloff = 6
vim.opt.cursorline = true
vim.opt.cursorlineopt = "number"
vim.opt.number = true
vim.opt.signcolumn = "yes:2"
vim.opt.relativenumber = false
vim.opt.wrap = false
vim.opt.winborder = "rounded"

-- diff enhancements
-- Filler lines (where the other side has extra lines) are drawn as diagonal hatching, like
-- VSCode, in a dim colour taken from the colorscheme (DiffFiller -> NonText).
-- vim.opt.fillchars:append({ diff = "╱" })
vim.opt.fillchars:append({ diff = "╱" })
local function link_diff_filler()
	vim.api.nvim_set_hl(0, "DiffFiller", { link = "NonText" })
end
link_diff_filler()
vim.api.nvim_create_autocmd("ColorScheme", { callback = link_diff_filler })
-- histogram reads better than the default myers on code; word-level inline highlighting
-- (replaces the default inline:char). Applies to vimdiff, diffview and Octo alike.
vim.opt.diffopt:append("algorithm:histogram")
vim.opt.diffopt:remove("inline:char")
vim.opt.diffopt:append("inline:word")

-- Diff filler lines get the hatching on the window background (colorscheme agnostic).
-- Done per diff window instead of redefining DiffDelete globally, because plugins like
-- diffview read DiffDelete's colours for their own deletion highlights. Windows that already
-- remap DiffDelete (diffview) are left alone.
local function blank_diff_filler(win)
	if not vim.api.nvim_win_is_valid(win) or not vim.wo[win].diff then
		return
	end
	local winhl = vim.wo[win].winhighlight
	if winhl:find("DiffDelete:", 1, true) then
		return
	end
	vim.wo[win].winhighlight = (winhl == "" and "" or winhl .. ",") .. "DiffDelete:DiffFiller"
end
-- OptionSet doesn't fire for 'diff', but DiffUpdated fires after :diffthis (also inside
-- nvim_buf_call, as Octo does it).
vim.api.nvim_create_autocmd("DiffUpdated", {
	callback = function()
		for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
			blank_diff_filler(win)
		end
	end,
})

-- Folding on, but everything open by default (so treesitter folds don't close code), while
-- plugins that create closed folds (e.g. Octo's resolved threads) still show them closed.
vim.opt.foldenable = true
vim.opt.foldlevel = 99
vim.opt.foldlevelstart = 99
vim.wo[0][0].foldexpr = "v:lua.vim.treesitter.foldexpr()"
vim.wo[0][0].foldmethod = "expr"

vim.bo.indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"

-- Highlight on yank
vim.cmd("au TextYankPost * lua vim.highlight.on_yank {on_visual = false}")

-- No numbers in terminal
vim.cmd("autocmd TermOpen * setlocal nonumber norelativenumber")

-- Open terminal in insert mode
vim.api.nvim_create_autocmd({ "TermOpen", "BufEnter" }, {
	pattern = { "*" },
	callback = function()
		if vim.opt.buftype:get() == "terminal" then
			vim.cmd(":startinsert")
		end
	end,
})
