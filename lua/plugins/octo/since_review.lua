-- "Changes since your last review", like on GitHub.
--
-- Octo only knows the full PR and single commits. This opens the current review as a diff from
-- the head commit recorded on your last submitted review to the PR's current head. The changed
-- files come from local git (`git diff old head`), restricted to the files of the PR: GitHub's
-- compare endpoint is useless after a rebase / merge of the base branch (it reports everything
-- from the old merge base, e.g. 125 files for a 40 file PR). Threads are not shown in this view
-- (Octo treats anything but the full PR as "commit level"). `:Octo review commit` or a new review
-- goes back. Outside a review tab (e.g. in the PR buffer) it starts or resumes the review first.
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

local function git(args, cb)
	vim.system(vim.list_extend({ "git" }, args), { text = true }, vim.schedule_wrap(cb))
end

---Make sure `sha` exists locally; fetch `refspec` (does not touch branches or the worktree) if not.
local function ensure_commit(sha, refspec, cb)
	local function have(done)
		git({ "cat-file", "-e", sha .. "^{commit}" }, function(r)
			done(r.code == 0)
		end)
	end
	have(function(ok)
		if ok then
			return cb(true)
		end
		notify(("fetching %s ..."):format(refspec))
		git({ "fetch", "--quiet", "origin", refspec }, function()
			have(cb)
		end)
	end)
end

---Parse `git diff` output into Octo FileEntry objects.
local function parse_diff(stdout, pr)
	local FileEntry = require("octo.reviews.file-entry").FileEntry
	local entries, cur = {}, nil
	local function finish()
		if not cur then
			return
		end
		table.insert(
			entries,
			FileEntry:new({
				path = cur.path,
				previous_path = cur.previous,
				patch = #cur.patch > 0 and table.concat(cur.patch, "\n") or nil,
				pull_request = pr,
				status = cur.status,
				stats = { additions = cur.add, deletions = cur.del, changes = cur.add + cur.del },
			})
		)
	end
	for line in vim.gsplit(stdout, "\n", { plain = true }) do
		local a, b = line:match("^diff %-%-git a/(.-) b/(.+)$")
		if b then
			finish()
			cur = { path = b, previous = a ~= b and a or nil, patch = {}, add = 0, del = 0, status = "M" }
		elseif cur then
			if line:sub(1, 2) == "@@" then
				cur.started = true
			elseif not cur.started then
				if line:match("^new file mode") then
					cur.status = "A"
				elseif line:match("^deleted file mode") then
					cur.status = "D"
				end
			end
			if cur.started and line ~= "" then
				table.insert(cur.patch, line)
				local c = line:sub(1, 1)
				if c == "+" then
					cur.add = cur.add + 1
				elseif c == "-" then
					cur.del = cur.del + 1
				end
			end
		end
	end
	finish()
	return entries
end

local function diff_range(review, base, head)
	local pr = review.pull_request
	local paths = vim.tbl_keys(pr.files or {})
	if #paths == 0 then
		return notify("the PR has no file list to compare", vim.log.levels.WARN)
	end
	ensure_commit(head, ("pull/%s/head"):format(pr.number), function(ok_head)
		ensure_commit(base, base, function(ok_base)
			if not (ok_head and ok_base) then
				return notify(
					("commit %s is not available locally (force-pushed away?)"):format(
						(ok_head and base or head):sub(1, 7)
					),
					vim.log.levels.ERROR
				)
			end
			local args = { "diff", "--no-color", "--no-ext-diff", "--unified=3", base, head, "--" }
			git(vim.list_extend(args, paths), function(r)
				if r.code ~= 0 then
					return notify("git diff failed:\n" .. (r.stderr or ""), vim.log.levels.ERROR)
				end
				local files = parse_diff(r.stdout, pr)
				if #files == 0 then
					return notify("no changes to the PR's files since your last review")
				end
				open_range(review, base, head, files)
				notify(("%d files changed since your last review (%s)"):format(#files, base:sub(1, 7)))
			end)
		end)
	end)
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
							diff_range(review, last.commit_id, head)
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
