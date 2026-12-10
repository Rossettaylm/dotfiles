local script = arg[0]:match("^(.*[/])") or "./"
local real_getenv = os.getenv
local passed = 0

local function equal(actual, expected)
	assert(actual == expected, string.format("expected %s, got %s", tostring(expected), tostring(actual)))
end

local function make_url(path, opts)
	opts = opts or {}
	local scheme = opts.scheme or "file"
	local is_regular = opts.is_regular
	if is_regular == nil then
		is_regular = true
	end
	local url = {
		path = path,
		spec = {
			scheme = scheme,
			is_regular = is_regular,
		},
	}
	return setmetatable(url, {
		__tostring = function()
			return opts.raw or path
		end,
	})
end

local function context(opts)
	opts = opts or {}
	local ctx = {
		env = opts.env or { SHELL = "/bin/zsh", TMUX = "/tmp/tmux-1000/default,1,0", TMUX_PANE = "%42" },
		calls = {},
		notifications = {},
		hides = 0,
		drops = 0,
		next_output = opts.next_output,
		next_status = opts.next_status,
	}

	os.getenv = function(name)
		return ctx.env[name]
	end

	ya = {
		sync = function(fn)
			return fn
		end,
		notify = function(payload)
			ctx.notifications[#ctx.notifications + 1] = payload
		end,
	}

	ui = {
		hide = function()
			ctx.hides = ctx.hides + 1
			return {
				drop = function()
					ctx.drops = ctx.drops + 1
				end,
			}
		end,
	}

	cx = {
		active = {
			current = opts.current == false and nil or {
				cwd = opts.cwd ~= nil and opts.cwd or make_url("/tmp/project dir"),
			},
		},
	}

	Command = setmetatable({
		INHERIT = "INHERIT",
		PIPED = "PIPED",
		NULL = "NULL",
	}, {
		__call = function(_, program)
			local cmd = { program = program, args = {}, streams = {} }
			function cmd:arg(value)
				if type(value) == "table" then
					for _, item in ipairs(value) do
						self.args[#self.args + 1] = item
					end
				else
					self.args[#self.args + 1] = value
				end
				return self
			end
			function cmd:cwd(dir)
				self.workdir = dir
				return self
			end
			function cmd:stdin(mode)
				self.streams.stdin = mode
				return self
			end
			function cmd:stdout(mode)
				self.streams.stdout = mode
				return self
			end
			function cmd:stderr(mode)
				self.streams.stderr = mode
				return self
			end
			function cmd:output()
				ctx.calls[#ctx.calls + 1] = self
				if self.args[1] == "display-message" then
					if opts.geometry_output then
						return opts.geometry_output[1], opts.geometry_output[2]
					end
					return { status = { success = true, code = 0 }, stdout = opts.geometry or "100 40", stderr = "" }
				end
				if ctx.next_output then
					return ctx.next_output[1], ctx.next_output[2]
				end
				return { status = { success = true, code = 0 }, stdout = "", stderr = "" }
			end
			function cmd:status()
				ctx.calls[#ctx.calls + 1] = self
				if ctx.next_status then
					return ctx.next_status[1], ctx.next_status[2]
				end
				return { success = true, code = 0 }
			end
			return cmd
		end,
	})

	ctx.plugin = dofile(script .. "main.lua")
	return ctx
end

local function test(name, opts, fn)
	local ctx = context(opts)
	fn(ctx)
	passed = passed + 1
	print("ok - " .. name)
end

local centre_x = "#{e|+:#{popup_pane_left},#{e|/:#{e|-:#{pane_width},#{popup_width}},2}}"
local centre_y = "#{e|-:#{popup_pane_bottom},#{e|/:#{e|-:#{pane_height},#{popup_height}},2}}"

local function argument(call, flag)
	for index, value in ipairs(call.args) do
		if value == flag then
			return call.args[index + 1]
		end
	end
end

test("opens popup sized and centred on the Yazi pane", {}, function(ctx)
	ctx.plugin.entry()
	equal(#ctx.notifications, 0)
	equal(ctx.hides, 0)
	equal(#ctx.calls, 2)
	equal(table.concat(ctx.calls[1].args, "|"), "display-message|-p|-t|%42|#{pane_width} #{pane_height}")

	local call = ctx.calls[2]
	equal(call.program, "tmux")
	equal(call.args[1], "display-popup")
	equal(argument(call, "-t"), "%42")
	equal(argument(call, "-d"), "/tmp/project dir")
	equal(argument(call, "-w"), "80")
	equal(argument(call, "-h"), "32")
	equal(argument(call, "-x"), centre_x)
	equal(argument(call, "-y"), centre_y)
	equal(argument(call, "-T"), " /tmp/project dir ")
	equal(argument(call, "-E"), "/bin/zsh")
	equal(call.args[#call.args], "-i")
end)

test("omits -t for both commands when TMUX_PANE is absent", {
	env = { SHELL = "/bin/zsh", TMUX = "/tmp/tmux-1000/default,1,0" },
}, function(ctx)
	ctx.plugin.entry()
	equal(#ctx.calls, 2)
	equal(argument(ctx.calls[1], "-t"), nil)
	equal(argument(ctx.calls[2], "-t"), nil)
	equal(argument(ctx.calls[2], "-x"), centre_x)
	equal(argument(ctx.calls[2], "-y"), centre_y)
end)

test("rounds down dimensions of a narrow split pane", { geometry = "61 19" }, function(ctx)
	ctx.plugin.entry()
	equal(argument(ctx.calls[2], "-w"), "48")
	equal(argument(ctx.calls[2], "-h"), "15")
end)

test("keeps popup borders inside the smallest usable pane", { geometry = "3 4" }, function(ctx)
	ctx.plugin.entry()
	equal(argument(ctx.calls[2], "-w"), "3")
	equal(argument(ctx.calls[2], "-h"), "3")
end)

test("rejects invalid geometry without opening a client-centred popup", { geometry = "unknown" }, function(ctx)
	ctx.plugin.entry()
	equal(#ctx.calls, 1)
	equal(#ctx.notifications, 1)
end)

test("rejects panes too small for a border", { geometry = "20 2" }, function(ctx)
	ctx.plugin.entry()
	equal(#ctx.calls, 1)
	equal(#ctx.notifications, 1)
end)

test("reports geometry query failures without opening a popup", {
	geometry_output = { { status = { success = false, code = 1 }, stdout = "", stderr = "can't find pane" } },
}, function(ctx)
	ctx.plugin.entry()
	equal(#ctx.calls, 1)
	equal(ctx.notifications[1].content, "打开 tmux 浮动终端失败: can't find pane")
end)

test("reports missing tmux while reading geometry", {
	geometry_output = { nil, "tmux unavailable" },
}, function(ctx)
	ctx.plugin.entry()
	equal(#ctx.calls, 1)
	equal(ctx.notifications[1].content, "打开 tmux 浮动终端失败: tmux unavailable")
end)

test("falls back to blocking interactive shell outside tmux", {
	env = { SHELL = "/bin/zsh" },
}, function(ctx)
	ctx.plugin.entry()
	equal(ctx.hides, 1)
	equal(ctx.drops, 1)
	equal(#ctx.calls, 1)

	local call = ctx.calls[1]
	equal(call.program, "/bin/zsh")
	equal(call.workdir, "/tmp/project dir")
	equal(table.concat(call.args, "|"), "-i")
	equal(call.streams.stdin, "INHERIT")
	equal(call.streams.stdout, "INHERIT")
	equal(call.streams.stderr, "INHERIT")
	equal(#ctx.notifications, 0)
end)

test("rejects virtual or remote directory", {
	cwd = make_url("/remote/path", { scheme = "sftp", is_regular = false, raw = "sftp://box//remote/path" }),
}, function(ctx)
	ctx.plugin.entry()
	equal(#ctx.calls, 0)
	equal(#ctx.notifications, 1)
	equal(ctx.notifications[1].level, "warn")
	assert(ctx.notifications[1].content:find("sftp://box//remote/path", 1, true) ~= nil)
end)

test("notifies when tmux popup fails", {
	next_output = { { status = { success = false, code = 1 }, stdout = "", stderr = "no current client" .. string.char(10) } },
}, function(ctx)
	ctx.plugin.entry()
	equal(#ctx.notifications, 1)
	equal(ctx.notifications[1].level, "warn")
	equal(ctx.notifications[1].content, "打开 tmux 浮动终端失败: no current client")
end)

test("releases terminal permit even if blocking shell fails to spawn", {
	env = {},
	next_status = { nil, "No such file or directory" },
}, function(ctx)
	ctx.plugin.entry()
	equal(ctx.hides, 1)
	equal(ctx.drops, 1)
	equal(ctx.calls[1].program, "zsh")
	equal(#ctx.notifications, 1)
	assert(ctx.notifications[1].content:find("No such file or directory", 1, true) ~= nil)
end)

os.getenv = real_getenv
print(string.format("%d tests passed", passed))
