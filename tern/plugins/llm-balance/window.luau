--!strict

local REFRESH_MS = 180_000
local TIMEOUT_MS = 5_000
local QUOTA_PER_USD = 500_000
local WARN_RATIO = 0.2
local CRIT_RATIO = 0.05

local SECRET_KEY = "api_key"
local KV_BASE_URL = "base_url"
local KV_BALANCE = "balance"
local KV_FETCHED_AT = "fetched_at"

type Balance = {
	used: number,
	available: number,
	granted: number,
}

local fetching = false

local function base_url(): string?
	local stored = tern.kv.get(KV_BASE_URL)
	if type(stored) == "string" and stored ~= "" then
		return stored
	end
	local env = tern.getenv("LLMTOKEN_BASE_URL")
	if env and env ~= "" then
		return env
	end
	return nil
end

local function parse_balance(body: string): Balance?
	local ok, decoded = pcall(tern.json.decode, body)
	if not ok or type(decoded) ~= "table" then
		return nil
	end
	if not decoded.code then
		local msg = decoded.message
		tern.log.warn("gateway rejected request", if type(msg) == "string" then msg else "unknown")
		return nil
	end
	local data = decoded.data
	if type(data) ~= "table" then
		return nil
	end
	local used, available, granted = data.total_used, data.total_available, data.total_granted
	if type(used) ~= "number" or type(available) ~= "number" or type(granted) ~= "number" then
		return nil
	end
	return {
		used = used / QUOTA_PER_USD,
		available = available / QUOTA_PER_USD,
		granted = granted / QUOTA_PER_USD,
	}
end

local function cached_balance(): Balance?
	local b = tern.kv.get(KV_BALANCE)
	if type(b) ~= "table" then
		return nil
	end
	local used, available, granted = b.used, b.available, b.granted
	if type(used) ~= "number" or type(available) ~= "number" or type(granted) ~= "number" then
		return nil
	end
	return { used = used, available = available, granted = granted }
end

local function refresh(notify: boolean?, force: boolean?)
	if fetching then
		return
	end
	local ts = tern.kv.get(KV_FETCHED_AT)
	if not force and type(ts) == "number" and os.time() - ts < REFRESH_MS / 1000 then
		return
	end
	local url = base_url()
	if not url then
		if notify then
			tern.log.warn("no base URL configured")
		end
		return
	end
	fetching = true
	tern.secrets.get(SECRET_KEY):next(function(secret, err, scx)
		if not scx then
			fetching = false
			return
		end
		if err then
			fetching = false
			tern.log.warn("keychain read failed", err)
			if notify then
				scx:toast("error", "LLM balance", err)
			end
			return
		end
		local token = if type(secret) == "string" and secret ~= "" then secret else tern.getenv("LLMTOKEN_API_KEY")
		if not token or token == "" then
			fetching = false
			tern.kv.set(KV_FETCHED_AT, os.time())
			tern.log.warn("no API token configured")
			if notify then
				scx:toast("warning", "LLM balance", "设置 token：palette › LLM balance: setup")
			end
			return
		end
		local endpoint = string.gsub(url, "/+$", "") .. "/api/usage/token/"
		tern.fetch(endpoint, {
			headers = {
				Authorization = "Bearer " .. token,
				Accept = "application/json",
			},
			timeout_ms = TIMEOUT_MS,
		}, function(result, fcx)
			fetching = false
			tern.kv.set(KV_FETCHED_AT, os.time())
			local failure: string? = nil
			if result.error then
				failure = result.error
			elseif result.status ~= 200 then
				failure = "HTTP " .. tostring(result.status)
			else
				local b = parse_balance(result.body)
				if b then
					tern.kv.set(KV_BALANCE, b)
					tern.chrome.refresh()
					if notify and fcx then
						fcx:toast("success", "LLM balance", string.format("$%.2f/$%.2f", b.available, b.granted))
					end
					return
				end
				failure = "unexpected response"
			end
			tern.log.warn("refresh failed", failure)
			if notify and fcx then
				fcx:toast("error", "LLM balance", failure)
			end
		end)
	end)
end

local function schedule()
	tern.timer(REFRESH_MS, function(_cx)
		schedule()
		refresh(false)
	end)
end

tern.command({
	id = "setup",
	title = "LLM balance: setup",
	description = "Set the gateway URL and API token (token goes to the system keychain)",
	icon = "key",
	run = function(cx)
		local current = base_url() or ""
		cx:prompt({
			value = current,
			placeholder = "https://gateway.example.com",
			icon = "globe",
			action = "save endpoint",
		}):next(function(url, _err, pcx)
			if not url or url == "" or not pcx then
				return
			end
			pcx:prompt({
				placeholder = "API token",
				icon = "key",
				action = "save token",
			}):next(function(token, _err2, tcx)
				if not token or token == "" or not tcx then
					return
				end
				tern.kv.set(KV_BASE_URL, url)
				tern.secrets.set(SECRET_KEY, token):next(function(_, serr, scx)
					if not scx then
						return
					end
					if serr then
						scx:toast("error", "LLM balance", serr)
						return
					end
					scx:toast("success", "LLM balance", "设置已保存")
					refresh(true, true)
				end)
			end)
		end)
	end,
})

tern.command({
	id = "refresh",
	title = "LLM balance: refresh now",
	icon = "repeat",
	run = function(_cx)
		refresh(true, true)
	end,
})

tern.chrome.widget("balance", {
	name = "LLM balance",
	description = "llmtoken remaining / granted",
	icon = "gauge",
	styles = { "ring", "text" },
	render = function(_pane)
		local b = cached_balance()
		if not b then
			return nil
		end
		local ratio = if b.granted > 0 then b.available / b.granted else if b.available > 0 then 1 else 0
		local tone: string? = nil
		if ratio < CRIT_RATIO then
			tone = "error"
		elseif ratio < WARN_RATIO then
			tone = "warn"
		end
		return {
			text = string.format("$%.2f/$%.2f", b.available, b.granted),
			tone = tone,
			value = math.clamp(ratio, 0, 1),
			command = "plugin.llm-balance.refresh",
			title = string.format(
				"llmtoken balance\nremaining $%.2f of $%.2f (used $%.2f)",
				b.available,
				b.granted,
				b.used
			),
		}
	end,
})

schedule()
refresh(false)
