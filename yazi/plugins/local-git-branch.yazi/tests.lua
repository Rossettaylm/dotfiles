local script = arg[0]:match("^(.*[/\\])") or "./"
local real_time = os.time
local passed = 0

local function equal(actual, expected)
	assert(actual == expected, string.format("expected %s, got %s", tostring(expected), tostring(actual)))
end

local function context()
	local ctx = { state = {}, queue = {}, replies = {}, calls = {}, now = 100, renders = 0 }
	os.time = function() return ctx.now end

	local span = {}
	span.__index = span
	span.__tostring = function(self) return self.text end
	function span:fg() return self end

	local line = {}
	line.__index = line
	line.__tostring = span.__tostring
	function line:width() return #self.text end

	ui = {
		Span = function(text) return setmetatable({ text = text }, span) end,
		Line = function(parts)
			local text = {}
			for _, part in ipairs(parts) do
				if type(part) == "table" then
					assert(not part.consumed, "UI userdata cannot be consumed twice")
					part.consumed = true
				end
				text[#text + 1] = tostring(part)
			end
			return setmetatable({ text = table.concat(text) }, line)
		end,
		truncate = function(text, opts)
			if #text <= opts.max then return text end
			if opts.rtl then return text:sub(-opts.max) end
			return text:sub(1, opts.max - 1) .. "~"
		end,
		render = function() ctx.renders = ctx.renders + 1 end,
	}

	ya = {
		sync = function(fn)
			return function(...) return fn(ctx.state, ...) end
		end,
		emit = function(action, args)
			equal(action, "plugin")
			equal(args[1], "local-git-branch")
			equal(type(args[2]), "string")
			assert(args[2]:match("^%d+$"), "query generation must be a positional argument")
			ctx.queue[#ctx.queue + 1] = { args = { args[2] } }
		end,
	}

	ctx.events = {}
	ps = { sub = function(event, fn) ctx.events[event] = fn end }
	cx = { active = { current = { cwd = "/repo" } } }
	Header = {
		cwd = function(self)
			return ui.Span(ui.truncate(tostring(self._current.cwd) .. (self.flags or ""), {
				max = self._area.w - self._right_width,
				rtl = true,
			}))
		end,
	}

	Command = function(executable)
		equal(executable, "git")
		local command = {}
		function command:cwd(cwd) self.directory = cwd; return self end
		function command:arg(args) self.arguments = args; return self end
		function command:output()
			ctx.calls[#ctx.calls + 1] = { cwd = self.directory, args = self.arguments }
			local reply = table.remove(ctx.replies, 1)
			assert(reply, "unexpected Git query")
			if ctx.on_output then ctx.on_output() end
			if reply.missing then return nil, "git unavailable" end
			return { stdout = reply.stdout, status = { success = reply.success } }
		end
		return command
	end

	ctx.plugin = dofile(script .. "main.lua")
	ctx.plugin.setup(ctx.state)

	function ctx:reply(stdout, success)
		self.replies[#self.replies + 1] = { stdout = stdout, success = success ~= false }
	end
	function ctx:finish()
		local job = table.remove(self.queue, 1)
		assert(job, "no scheduled query")
		self.plugin.entry(nil, job)
	end
	function ctx:draw(cwd, width, right_width, flags)
		cx.active.current.cwd = cwd
		local header = setmetatable({
			_current = cx.active.current,
			_area = { w = width or 80 },
			_right_width = right_width or 0,
			flags = flags,
		}, { __index = Header })
		local line = tostring(header:cwd())
		equal(header._right_width, right_width or 0)
		return line
	end
	return ctx
end

local function test(name, fn)
	fn(context())
	passed = passed + 1
	print("ok - " .. name)
end

test("async branch query, cache and original flags", function(ctx)
	equal(ctx:draw("/repo", nil, nil, " (filter: lua)"), "/repo (filter: lua)")
	equal(#ctx.calls, 0)
	ctx:draw("/repo")
	equal(#ctx.queue, 1)
	ctx:reply("main\n")
	ctx:finish()
	equal(ctx:draw("/repo", nil, nil, " (filter: lua)"), "/repo (filter: lua) [main]")
	equal(ctx.calls[1].cwd, "/repo")
	equal(table.concat(ctx.calls[1].args, " "), "symbolic-ref --quiet --short HEAD")
	equal(#ctx.queue, 0)
end)

test("non-repository hides branch and caches absence", function(ctx)
	ctx:draw("/plain")
	ctx:reply("", false)
	ctx:reply("", false)
	ctx:finish()
	equal(ctx:draw("/plain"), "/plain")
	equal(ctx.state.pending, false)
	equal(#ctx.queue, 0)
end)

test("unborn branch", function(ctx)
	ctx:draw("/empty-repo")
	ctx:reply("new-branch\n")
	ctx:finish()
	equal(ctx:draw("/empty-repo"), "/empty-repo [new-branch]")
	equal(#ctx.calls, 1)
end)

test("detached HEAD uses short commit", function(ctx)
	ctx:draw("/repo/subdir")
	ctx:reply("", false)
	ctx:reply("abc1234\n")
	ctx:finish()
	equal(ctx:draw("/repo/subdir"), "/repo/subdir [abc1234]")
	equal(table.concat(ctx.calls[2].args, " "), "rev-parse --short HEAD")
end)

test("obsolete queued query is skipped", function(ctx)
	ctx:draw("/repo")
	ctx:draw("/other")
	ctx:finish()
	equal(#ctx.calls, 0)
	ctx:reply("feature\n")
	ctx:finish()
	equal(ctx:draw("/other"), "/other [feature]")
end)

test("in-flight result cannot overwrite a newer directory", function(ctx)
	ctx:draw("/repo")
	ctx.on_output = function()
		ctx.on_output = nil
		ctx:draw("/other")
	end
	ctx:reply("old-branch\n")
	ctx:finish()
	equal(ctx.state.branch, nil)
	equal(ctx.state.pending, true)
	ctx:reply("new-branch\n")
	ctx:finish()
	equal(ctx:draw("/other"), "/other [new-branch]")
end)

test("directory and tab events refresh the same directory", function(ctx)
	ctx:draw("/repo")
	ctx:reply("main\n")
	ctx:finish()
	ctx.events.cd()
	ctx:reply("develop\n")
	ctx:finish()
	ctx.events.tab()
	ctx:reply("feature\n")
	ctx:finish()
	equal(ctx:draw("/repo"), "/repo [feature]")
end)

test("redraw refreshes expired cache", function(ctx)
	ctx:draw("/repo")
	ctx:reply("main\n")
	ctx:finish()
	ctx.now = ctx.now + 2
	equal(ctx:draw("/repo"), "/repo [main]")
	ctx:reply("develop\n")
	ctx:finish()
	equal(ctx:draw("/repo"), "/repo [develop]")
end)

test("long branch reserves path width and preserves right component", function(ctx)
	ctx:draw("/very/long/path/to/repository")
	ctx:reply("feature/a-very-long-branch\n")
	ctx:finish()
	local line = ctx:draw("/very/long/path/to/repository", 30, 5)
	equal(#line <= 25, true)
	equal(line:sub(-1), "]")
	equal(line:find("%[feature/") ~= nil, true)
end)

test("narrow window prioritizes original path", function(ctx)
	ctx:draw("/repo")
	ctx:reply("main\n")
	ctx:finish()
	equal(ctx:draw("/repo", 11), "/repo")
end)

test("missing Git executable hides branch", function(ctx)
	ctx:draw("/repo")
	ctx.replies = { { missing = true }, { missing = true } }
	ctx:finish()
	equal(ctx:draw("/repo"), "/repo")
	equal(ctx.state.pending, false)
end)

os.time = real_time
print(string.format("%d tests passed", passed))
