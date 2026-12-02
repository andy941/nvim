return {
	"pwntester/octo.nvim",
	-- Until github enterprise gets updated to >= 3.14!
	commit = "f09ff9413652e3c06a6817ba6284591c00121fe0",
	pin = true,
	cmd = "Octo",
	keys = {
		{
			"<leader>PR",
			"<cmd>Octo search is:pr is:open review-requested:@me<cr>",
			desc = "Octo: PRs awaiting my review",
		},
	},
	dependencies = {
		"nvim-lua/plenary.nvim",
		"nvim-telescope/telescope.nvim",
		"nvim-tree/nvim-web-devicons",
	},
	config = function()
		require("octo").setup({
			use_local_fs = true, -- use local files on right side of reviews
			enable_builtin = true, -- shows a list of builtin actions when no action is provided
			ui = {
				use_signcolumn = true, -- show "modified" marks on the sign column
				use_signstatus = false, -- show "modified" marks on the status column
			},
			reviews = {
				auto_show_threads = false, -- replaced by the delayed float in lua/plugins/octo/threads.lua
			},

			suppress_missing_scope = { projects_v2 = true },
		})

		-- threads in a float after the cursor rests for 400 ms (keeps diff colours and folds)
		require("plugins.octo.threads").setup(400)
		require("plugins.octo.review").setup()
		require("plugins.octo.highlights").setup()
		require("plugins.octo.since_review").setup()
	end,
}
