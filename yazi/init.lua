-- plugins
-- ~/.config/yazi/init.lua
require("git"):setup()
require("local-git-branch"):setup()

require("yamb"):setup({
	cli = "fzf",
})
