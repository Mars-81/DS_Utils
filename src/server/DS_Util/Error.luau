local Config = require(script.Parent.LoadConfig)
local Error = {}

-- Dedicated bounded TTL store for error logs so error entries never collide
-- with data/session-lock keys in Cache and respect Config.Error limits.
local ErrorCache: { [number]: { message: string, ttl: number } } = {}
local ErrorCount = 0
local NextErrorId = 0

local function pruneExpired(now: number)
	for id, entry in pairs(ErrorCache) do
		if entry.ttl <= now then
			ErrorCache[id] = nil
			ErrorCount -= 1
		end
	end
end

local function evictOldest(): boolean
	local oldestId = nil
	for id in pairs(ErrorCache) do
		if oldestId == nil or id < oldestId then
			oldestId = id
		end
	end
	if oldestId ~= nil then
		ErrorCache[oldestId] = nil
		ErrorCount -= 1
		return true
	end
	return false
end

Error.Log = function(msg: string)
	if Config.Error.PrintMSG then
		print(msg)
	end
end

Error.Read = function(index: number | "All"): string | { [number]: string } | nil
	local now = os.time()
	if index == "All" then
		pruneExpired(now)
		local snapshot: { [number]: string } = {}
		for id, entry in pairs(ErrorCache) do
			snapshot[id] = entry.message
		end
		return snapshot
	elseif typeof(index) == "number" then
		local entry = ErrorCache[index]
		if entry ~= nil then
			if entry.ttl > now then
				return entry.message
			else
				ErrorCache[index] = nil
				ErrorCount -= 1
				return nil
			end
		end
		return nil
	else
		warn("Invalid index type. Must be a number or 'All'.")
		return "Invalid index type. Must be a number or 'All'."
	end
end

Error.Cache = function(msg: string): boolean
	if not Config.Error.CacheErrors then
		return false
	end

	local now = os.time()
	pruneExpired(now)

	local maxSize = Config.Error.MaxCacheSize
	if maxSize ~= nil then
		if maxSize <= 0 then
			return false
		end
		while ErrorCount >= maxSize do
			if not evictOldest() then
				break
			end
		end
	end

	NextErrorId += 1
	local ttlDuration = Config.Error.ErrorCacheTime
	ErrorCache[NextErrorId] = {
		message = msg,
		ttl = if ttlDuration ~= nil then now + ttlDuration else math.huge,
	}
	ErrorCount += 1
	return true
end

return Error