local get_cwd = ya.sync(function(st, generation)
	return st.generation == generation and st.cwd or nil
end)

local save = ya.sync(function(st, cwd, generation, branch)
	if st.cwd ~= cwd or st.generation ~= generation then
		return
	end

	st.branch = branch
	st.pending = false
	st.checked_at = os.time()
	ui.render()
end)

local function git(cwd, args)
	local output = Command("git"):cwd(cwd):arg(args):output()
	if not output or not output.status.success then
		return
	end

	local value = output.stdout:gsub("[\r\n]+$", "")
	return value ~= "" and value or nil
end

local function entry(_, job)
	local generation = tonumber(job.args[1])
	if not generation then
		return
	end
	local cwd = get_cwd(generation)
	if not cwd then
		return
	end

	local branch = git(cwd, { "symbolic-ref", "--quiet", "--short", "HEAD" })
		or git(cwd, { "rev-parse", "--short", "HEAD" })
	save(cwd, generation, branch)
end

local function setup(st)
	st.generation = 0
	st.checked_at = 0
	st.pending = false

	local function refresh(cwd)
		if st.cwd ~= cwd then
			st.branch = nil
		end
		st.cwd = cwd
		st.generation = st.generation + 1
		st.pending = true
		ya.emit("plugin", { "local-git-branch", tostring(st.generation) })
	end

	local function on_change()
		local current = cx.active.current
		if current then
			refresh(tostring(current.cwd))
		end
	end

	ps.sub("cd", on_change)
	ps.sub("tab", on_change)

	local original = Header.cwd
	function Header:cwd()
		local cwd = tostring(self._current.cwd)
		if st.cwd ~= cwd or (not st.pending and os.time() - st.checked_at >= 2) then
			refresh(cwd)
		end

		local available = self._area.w - self._right_width
		if not st.branch or st.cwd ~= cwd or available < 12 then
			return original(self)
		end

		local label = ui.truncate(st.branch, { max = math.floor(available / 2) - 3 })
		local branch = ui.Line { ui.Span(" [" .. label .. "]"):fg("green") }
		local right_width = self._right_width
		-- Reserve branch width for the original path truncation and flags.
		self._right_width = right_width + branch:width()
		local path = original(self)
		self._right_width = right_width
		return ui.Line { path, branch }
	end
end

return { setup = setup, entry = entry }
