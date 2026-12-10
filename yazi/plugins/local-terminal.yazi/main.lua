local get_cwd = ya.sync(function()
	local current = cx.active.current
	if not current then
		return nil
	end

	local url = current.cwd
	if not url or not url.spec or not url.spec.is_regular then
		return nil, url and tostring(url) or nil
	end

	return tostring(url.path)
end)

local function shell_bin()
	local shell = os.getenv("SHELL")
	if shell and shell ~= "" then
		return shell
	end
	return "zsh"
end

local function notify_warn(msg)
	ya.notify({
		title = "terminal",
		content = msg,
		level = "warn",
		timeout = 4,
	})
end

local function popup_size(pane)
	local args = { "display-message", "-p" }
	if pane and pane ~= "" then
		args[#args + 1] = "-t"
		args[#args + 1] = pane
	end
	args[#args + 1] = "#{pane_width} #{pane_height}"

	local output, err = Command("tmux"):arg(args):output()
	if not output then
		return nil, tostring(err)
	end
	if not output.status.success then
		return nil, (output.stderr or ""):gsub("%s+$", "")
	end

	local width, height = output.stdout:match("^%s*(%d+)%s+(%d+)%s*$")
	width, height = tonumber(width), tonumber(height)
	if not width or not height or width < 3 or height < 3 then
		return nil, "无法获取有效的 Yazi pane 尺寸（至少需要 3×3）"
	end

	return math.max(3, math.floor(width * 0.8)), math.max(3, math.floor(height * 0.8))
end

local function open_popup(cwd, shell)
	local pane = os.getenv("TMUX_PANE")
	local width, height = popup_size(pane)
	if not width then
		return false, height
	end

	local args = {
		"display-popup",
		"-d",
		cwd,
		"-w",
		tostring(width),
		"-h",
		tostring(height),
		"-x",
		"#{e|+:#{popup_pane_left},#{e|/:#{e|-:#{pane_width},#{popup_width}},2}}",
		"-y",
		-- tmux 的 -y 指定下边缘；popup_pane_bottom 已计入状态栏和视口偏移。
		"#{e|-:#{popup_pane_bottom},#{e|/:#{e|-:#{pane_height},#{popup_height}},2}}",
		"-T",
		" " .. cwd .. " ",
		"-E",
		shell,
		"-i",
	}

	if pane and pane ~= "" then
		table.insert(args, 2, "-t")
		table.insert(args, 3, pane)
	end

	local output, err = Command("tmux"):arg(args):output()
	if not output then
		return false, tostring(err)
	end
	if not output.status.success then
		local detail = (output.stderr or ""):gsub("%s+$", "")
		if detail == "" then
			detail = "tmux display-popup exited with status " .. tostring(output.status.code)
		end
		return false, detail
	end
	return true
end

local function open_blocking_shell(cwd, shell)
	local permit = ui.hide and ui.hide() or ya.hide()
	local status, err = Command(shell)
		:arg("-i")
		:cwd(cwd)
		:stdin(Command.INHERIT)
		:stdout(Command.INHERIT)
		:stderr(Command.INHERIT)
		:status()

	if permit then
		permit:drop()
	end

	if not status then
		return false, tostring(err)
	end
	return true
end

local function entry()
	local cwd, raw_url = get_cwd()
	if not cwd then
		if raw_url then
			notify_warn("当前目录不是本地目录，无法打开终端: " .. raw_url)
		else
			notify_warn("无法获取当前目录")
		end
		return
	end

	local shell = shell_bin()
	local tmux = os.getenv("TMUX")
	if tmux and tmux ~= "" then
		local ok, err = open_popup(cwd, shell)
		if not ok then
			notify_warn("打开 tmux 浮动终端失败: " .. tostring(err))
		end
		return
	end

	local ok, err = open_blocking_shell(cwd, shell)
	if not ok then
		notify_warn("打开终端失败: " .. tostring(err))
	end
end

return { entry = entry }
