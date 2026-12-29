-- MUST BE SET: public address of the bot's API, no trailing slash (a trailing slash is stripped anyway)
local API_URL = "https://sacramento-usd-asylum-reason.trycloudflare.com"

local HttpService = game:GetService("HttpService")
local lp = game:GetService("Players").LocalPlayer

local function fail(text)
	warn("[MANITU] " .. text)
	pcall(function()
		game:GetService("StarterGui"):SetCore("SendNotification", { Title = "MANITU", Text = text, Duration = 8 })
	end)
end

API_URL = API_URL:gsub("/+$", "")
if API_URL:find("YOUR%-API%-DOMAIN", 1, false) or not API_URL:match("^https?://") then
	return fail("API_URL is not set in loader.lua.")
end

-- The panel gives `script_key = "..."`; depending on the executor it lands in getgenv(), _G or a plain global.
local KEY
pcall(function() KEY = getgenv().script_key end)
if type(KEY) ~= "string" or KEY == "" then
	pcall(function() KEY = _G.script_key end)
end
if type(KEY) ~= "string" or KEY == "" then
	pcall(function() KEY = script_key end)
end
if type(KEY) ~= "string" or KEY == "" then
	return fail("script_key is not set. Get a key from the Manitu Panel in Discord.")
end

-- Whichever request function the executor provides.
local request_fn = (syn and syn.request) or (http and http.request) or http_request or request
	or (fluxus and fluxus.request)
if not request_fn then
	return fail("Your executor has no HTTP request function.")
end

-- HWID candidates, tried in order. UNVERIFIED for your executor: check which one returns a value.
local function sanitize(id)
	if type(id) ~= "string" then return nil end
	id = (id:gsub("[^%w_%.:%-]", ""))
	if #id < 16 or #id > 128 then return nil end
	return id
end

local function getHwid()
	local candidates = {
		function() return gethwid() end,
		function() return get_hwid() end,
		function() return game:GetService("RbxAnalyticsService"):GetClientId() end,
	}
	for _, fn in ipairs(candidates) do
		local ok, value = pcall(fn)
		local clean = ok and sanitize(value)
		if clean then return clean end
	end
	-- Weak fallback: binds the key to the Roblox account, not the machine.
	warn("[MANITU] no hardware id available, binding to your Roblox account instead")
	return "roblox-userid-" .. tostring(lp.UserId)
end

local function collectMeta()
	local meta = {
		roblox_user_id = lp.UserId,
		roblox_name = lp.Name,
		display_name = lp.DisplayName,
		place_id = game.PlaceId,
		game_id = game.GameId,
		job_id = game.JobId,
	}
	pcall(function()
		meta.game_name = game:GetService("MarketplaceService"):GetProductInfo(game.PlaceId).Name
	end)
	pcall(function()
		local name, version = identifyexecutor()
		meta.executor = version and (tostring(name) .. " " .. tostring(version)) or tostring(name)
	end)
	return meta
end

local REASONS = {
	invalid = "Unknown key. Check it in the Manitu Panel.",
	expired = "Your key expired. Claim a new one in the Manitu Panel.",
	banned = "You are blocked.",
	hwid_mismatch = "This key is bound to another machine. Use Reset HWID in the panel.",
	rate_limited = "Too many attempts, wait a few minutes.",
	bad_format = "The key has the wrong format.",
	script_unavailable = "Server is updating, try again shortly.",
}

local ok, response = pcall(request_fn, {
	Url = API_URL .. "/script",
	Method = "POST",
	Headers = { ["Content-Type"] = "application/json" },
	Body = HttpService:JSONEncode({ key = KEY, hwid = getHwid(), meta = collectMeta() }),
})
if not ok or type(response) ~= "table" then
	return fail("Could not reach the license server.")
end

if response.StatusCode ~= 200 then
	local reason
	pcall(function() reason = HttpService:JSONDecode(response.Body).reason end)
	return fail(REASONS[reason] or ("Check failed (HTTP " .. tostring(response.StatusCode) .. ")"))
end

local fn, err = loadstring(response.Body)
if not fn then
	return fail("Script failed to compile: " .. tostring(err))
end
fn()