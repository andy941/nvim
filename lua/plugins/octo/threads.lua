-- Show Octo review threads in a float next to the cursor, after a short delay.
--
-- Octo's own thread view replaces the *other* diff window with the thread buffer and runs
-- `diffoff!`, so the diff highlights and folds of the review are lost while a thread is shown.
-- A float leaves both diff windows untouched. The thread buffer itself is still created and
-- configured by Octo (so replying, reactions, etc. keep working).
local M = {}

local win = nil -- the float
local timer = vim.uv.new_timer()

local function float_valid()
	return win ~= nil and vim.api.nvim_win_is_valid(win)
end

function M.close()
	if float_valid() then
		vim.api.nvim_win_close(win, true)
	end
	win = nil
end

---Threads that cover `line` in the diff buffer `bufnr` (same rules as Octo's thread panel).
local function threads_at(review, bufnr, line)
	local utils = require("octo.utils")
	local level = review:get_level()
	local found = {}
	for _, thread in ipairs(vim.tbl_values(review.threads)) do
		if utils.is_thread_placed_in_buffer(thread, bufnr) then
			if level == "PR" then
				if thread.startLine <= line and thread.line >= line then
					table.insert(found, thread)
				end
			elseif level == "COMMIT" and thread.originalLine == line then
				for _, comment in ipairs(thread.comments.nodes) do
					if review.layout.right.commit == comment.originalCommit.oid then
						table.insert(found, thread)
						break
					end
				end
			end
		end
	end
	return found
end

---Show the threads under the cursor in a float (or close it if there are none).
---@param jump boolean move the cursor into the float
function M.show(jump)
	local cur = vim.api.nvim_get_current_win()
	if cur == win then
		return
	end
	local utils = require("octo.utils")
	local bufnr = vim.api.nvim_get_current_buf()
	local split, path = utils.get_split_and_path(bufnr)
	local review = require("octo.reviews").get_current_review()
	local file = split and path and review and review.layout and review.layout:get_current_file()
	if not file then
		M.close()
		return
	end

	local threads = threads_at(review, bufnr, vim.api.nvim_win_get_cursor(cur)[1])
	if #threads == 0 then
		M.close()
		return
	end

	local pr = file.pull_request
	local buffer =
		require("octo.reviews.thread-panel").create_thread_buffer(threads, pr.repo, pr.number, split, file.path)
	if not buffer then
		return
	end

	-- already showing exactly this thread
	if float_valid() and vim.api.nvim_win_get_buf(win) == buffer.bufnr then
		if jump then
			vim.api.nvim_set_current_win(win)
		end
		return
	end
	M.close()

	table.insert(file.associated_bufs, buffer.bufnr)
	win = vim.api.nvim_open_win(buffer.bufnr, false, {
		relative = "cursor",
		row = 1,
		col = 0,
		width = math.min(math.floor(vim.api.nvim_win_get_width(cur) * 0.9), 100),
		height = 5,
		border = "rounded",
		title = " Review thread (q: close) ",
		title_pos = "left",
	})
	buffer:configure() -- Octo's buffer/window setup, now applied to the float
	vim.api.nvim_win_set_height(
		win,
		math.max(3, math.min(vim.api.nvim_win_text_height(win, {}).all, math.floor(vim.o.lines * 0.5)))
	)

	vim.keymap.set("n", "q", function()
		M.close()
		local file_win = file:get_win(split)
		if vim.api.nvim_win_is_valid(file_win) then
			vim.api.nvim_set_current_win(file_win)
		end
	end, { buffer = buffer.bufnr })

	if jump then
		vim.api.nvim_set_current_win(win)
	end
end

---@param delay integer ms the cursor must rest on a line before its threads are shown
function M.setup(delay)
	local thread_panel = require("octo.reviews.thread-panel")
	local orig = thread_panel.show_review_threads
	-- `:Octo review thread` (jump = true): open in the float and enter it.
	-- Octo's "add comment" calls this with false and expects the thread in the other diff window,
	-- so keep Octo's behaviour there (just close our float first).
	thread_panel.show_review_threads = function(jump)
		if jump then
			M.show(true)
		else
			M.close()
			orig(false)
		end
	end

	vim.api.nvim_create_autocmd("CursorMoved", {
		group = vim.api.nvim_create_augroup("octo_threads_float", { clear = true }),
		callback = function()
			if vim.api.nvim_get_current_win() == win then
				return
			end
			-- hide immediately on movement, show again once the cursor rests
			M.close()
			timer:stop()
			if not require("octo.utils").in_diff_window() then
				return
			end
			timer:start(
				delay,
				0,
				vim.schedule_wrap(function()
					M.show(false)
				end)
			)
		end,
	})
end

return M
