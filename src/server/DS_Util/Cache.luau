local Config = require(script.Parent.LoadConfig)
local Cache = {}
local CacheCount = 0
local AccessSeq = 0
local CacheCMDs = {}

local function nextSeq(): number
	AccessSeq += 1
	return AccessSeq
end

local function evictLeastRecentlyUsed(): boolean
	local oldestKey = nil
	local oldestTime = math.huge
	local oldestSeq = math.huge

	for key, entry in pairs(Cache) do
		if entry.lastUsed < oldestTime or (entry.lastUsed == oldestTime and entry.accessOrder < oldestSeq) then
			oldestKey = key
			oldestTime = entry.lastUsed
			oldestSeq = entry.accessOrder
		end
	end

	if oldestKey ~= nil then
		Cache[oldestKey] = nil
		CacheCount -= 1
		return true
	end
	return false
end

CacheCMDs.Size = function(): number
	return CacheCount
end

-- t is optional; omitting it creates a non-expiring entry until removed or evicted.
CacheCMDs.Add = function(k: number | string, v: any, t: number?): boolean
	local now = os.time()

	if Cache[k] ~= nil then
		if Cache[k].ttl <= now then
			Cache[k] = nil
			CacheCount -= 1
		else
			return false
		end
	end

	local maxSize = Config.Cache.MaxCacheSize
	if maxSize ~= nil then
		if maxSize <= 0 then
			return false
		end
		if CacheCount >= maxSize then
			if Config.Cache.AutoClean ~= false then
				CacheCMDs.Validate("All")
			end
			if CacheCount >= maxSize then
				if Config.Cache.EvictLastUsed then
					while CacheCount >= maxSize do
						if not evictLeastRecentlyUsed() then
							break
						end
					end
				else
					return false
				end
			end
		end
	end

	Cache[k] = {
		value = v,
		timestamp = now,
		lastUsed = now,
		accessOrder = nextSeq(),
		ttl = if t ~= nil then now + t else math.huge,
	}
	CacheCount += 1
	return true
end

CacheCMDs.Update = function(k: number | string, v: any?, t: number?): boolean
	local entry = Cache[k]
	if entry == nil then
		return false
	end

	local now = os.time()
	if entry.ttl <= now then
		Cache[k] = nil
		CacheCount -= 1
		return false
	end

	if v ~= nil then
		entry.value = v
	end
	if t ~= nil then
		entry.ttl = now + t
	end
	entry.lastUsed = now
	entry.accessOrder = nextSeq()
	return true
end

CacheCMDs.Remove = function(k: number | string): boolean
	if Cache[k] ~= nil then
		Cache[k] = nil
		CacheCount -= 1
		return true
	end
	return false
end

CacheCMDs.Clear = function(): boolean
	Cache = {}
	CacheCount = 0
	return true
end

CacheCMDs.Get = function(k: number | string): any
	local entry = Cache[k]
	if entry ~= nil then
		local now = os.time()
		if entry.ttl > now then
			entry.lastUsed = now
			entry.accessOrder = nextSeq()
			return entry.value
		else
			Cache[k] = nil
			CacheCount -= 1
			return nil
		end
	end
	return nil
end

CacheCMDs.GetAll = function(): { [number | string]: any }
	local now = os.time()
	local snapshot = {}
	for key, entry in pairs(Cache) do
		if entry.ttl > now then
			snapshot[key] = entry.value
		else
			Cache[key] = nil
			CacheCount -= 1
		end
	end
	return snapshot
end

CacheCMDs.Validate = function(k: number | string | "All"): boolean
	local now = os.time()
	if k == "All" then
		for key, entry in pairs(Cache) do
			if entry.ttl <= now then
				Cache[key] = nil
				CacheCount -= 1
			end
		end
	elseif Cache[k] ~= nil then
		if Cache[k].ttl <= now then
			Cache[k] = nil
			CacheCount -= 1
		end
	end
	return true
end

return CacheCMDs
