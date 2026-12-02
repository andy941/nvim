-- "Changes since your last review", like on GitHub.
--
-- Octo only knows the full PR and single commits. This opens the current review as a diff from
-- the head commit recorded on your last submitted review to the PR's current head, using
-- GitHub's compare endpoint for the file list. Threads are not shown in this view (Octo treats
-- anything but the full PR as "commit level"). `:Octo review commit` or a new review goes back.
-- Outside a review tab (e.g. in the PR buffer) it starts or resumes the review first.
local M = {}

local function notify(msg, level)
	vim.notify("Octo: " .. msg, level or vim.log.levels.INFO)
end

---Open the compare view `base...head` as the current review's layout.
local function open_range(review, base, head, files)
	local Layout = require("octo.reviews.layout").Layout
	local Rev = require("octo.reviews.rev").Rev
	review.layout:close()
	review.layout = Layout:new({ left = Rev:new(base), right = Rev:new(head), files = {} })
	review.layout:open(review)
	review:set_files_and_select_first(files)
end

local function fetch_range(review, base, head)
	local gh = require("octo.gh")
	local utils = require("octo.utils")
	local pr = review.pull_request
	gh.api.get({
		"/repos/{repo}/compare/{base}...{head}",
		format = { repo = pr.repo, base = base, head = head },
		paginate = true,
		slurp = true,
		opts = {
			cb = gh.create_callback({
				failure = function(err)
					notify(
						("cannot compare %s...%s (force-pushed away?)\n%s"):format(base:sub(1, 7), head:sub(1, 7), err),
						vim.log.levels.ERROR
					)
				end,
				success = function(output)
					local FileEntry = require("octo.reviews.file-entry").FileEntry
					local files = {}
					-- --paginate --slurp: one decoded page per entry, each with a slice of `files`
					for _, page in ipairs(vim.json.decode(output)) do
						for _, f in ipairs(page.files or {}) do
							table.insert(
								files,
								FileEntry:new({
									path = f.filename,
									previous_path = f.previous_filename,
									patch = f.patch,
									pull_request = pr,
									status = utils.file_status_map[f.status] or "M",
									stats = { additions = f.additions, deletions = f.deletions, changes = f.changes },
								})
							)
						end
					end
					vim.schedule(function()
						if #files == 0 then
							return notify("no file changes since your last review")
						end
						open_range(review, base, head, files)
						notify(("%d files changed since your last review (%s)"):format(#files, base:sub(1, 7)))
					end)
				end,
			}),
		},
	})
end

local starting = false

---Not in a review tab (e.g. in the PR buffer): start or resume the review like `:Octo review`
---does, wait until its file list is loaded, then continue.
local function start_review_then_open()
	if starting then
		return
	end
	starting = true
	notify("starting review ...")
	require("octo.reviews").start_or_resume_review()
	local tries, timer = 0, vim.uv.new_timer()
	timer:start(
		250,
		250,
		vim.schedule_wrap(function()
			tries = tries + 1
			local review = require("octo.reviews").get_current_review()
			local ready = review and review.layout and #review.layout.files > 0
			if ready or tries > 80 then -- 20 s
				timer:stop()
				timer:close()
				starting = false
				if ready then
					M.open()
				else
					notify("review did not start (run it from a PR buffer or a PR branch)", vim.log.levels.WARN)
				end
			end
		end)
	)
end

function M.open()
	local review = require("octo.reviews").get_current_review()
	if not (review and review.layout) then
		return start_review_then_open()
	end
	local gh = require("octo.gh")
	local pr = review.pull_request
	local head = pr.right.commit

	gh.api.get({
		"/repos/{repo}/pulls/{number}/reviews",
		format = { repo = pr.repo, number = pr.number },
		paginate = true,
		slurp = true,
		opts = {
			cb = gh.create_callback({
				success = function(output)
					local me, last = vim.g.octo_viewer, nil
					-- reviews come in chronological order; keep the latest submitted one of mine
					for _, page in ipairs(vim.json.decode(output)) do
						for _, r in ipairs(page) do
							if r.user and r.user.login == me and r.state ~= "PENDING" and r.commit_id then
								last = r
							end
						end
					end
					vim.schedule(function()
						if not last then
							notify("you have no submitted review on this PR yet", vim.log.levels.WARN)
						elseif last.commit_id == head then
							notify("no new commits since your last review")
						else
							fetch_range(review, last.commit_id, head)
						end
					end)
				end,
			}),
		},
	})
end

function M.setup()
	vim.api.nvim_create_user_command("OctoSinceReview", M.open, { desc = "Octo: changes since my last review" })
	vim.keymap.set("n", "<leader>cs", M.open, { desc = "Octo: changes since my last review" })
end

return M
