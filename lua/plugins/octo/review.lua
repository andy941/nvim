-- Octo review workflow tweaks: feedback, plain added files, diff toggle, thread keymap.
local M = {}

function M.setup()
	-- `gh pr checkout` runs async and Octo only reports on completion; announce the start.
	local octo_utils = require("octo.utils")
	local orig_checkout_pr = octo_utils.checkout_pr
	octo_utils.checkout_pr = function(pr_number, ...)
		vim.notify(("Octo: checking out PR #%s ..."):format(tostring(pr_number)), vim.log.levels.INFO)
		return orig_checkout_pr(pr_number, ...)
	end

	-- Added files: show them as plain files (no all-green diff). The right side is the
	-- real buffer (use_local_fs), so threads/signs still work.
	local FileEntry = require("octo.reviews.file-entry").FileEntry
	local orig_show_diff = FileEntry.show_diff
	FileEntry.show_diff = function(self)
		orig_show_diff(self)
		if self.status ~= "A" then
			return
		end
		for _, bufid in ipairs({ self.left_bufid, self.right_bufid }) do
			local win = vim.fn.bufwinid(bufid)
			if win ~= -1 then
				vim.api.nvim_win_call(win, function()
					vim.cmd("diffoff")
					vim.wo.foldmethod = "manual"
				end)
			end
		end
	end

	-- Toggle diff highlighting for the current file in a review
	vim.keymap.set("n", "<leader>cd", function()
		local review = require("octo.reviews").get_current_review()
		if not review or not review.layout then
			return
		end
		local wins = { review.layout.left_winid, review.layout.right_winid }
		local enable = not vim.wo[wins[2]].diff
		for _, win in ipairs(wins) do
			if vim.api.nvim_win_is_valid(win) then
				vim.api.nvim_win_call(win, function()
					vim.cmd(enable and "diffthis" or "diffoff")
					vim.wo.foldmethod = enable and "diff" or "manual"
				end)
			end
		end
	end, { desc = "Octo: toggle review diff" })

	-- Show the thread under the cursor in the float and jump into it
	vim.keymap.set("n", "<localleader>ct", "<cmd>Octo review thread<cr>", { desc = "Octo: open thread under cursor" })
end

return M
