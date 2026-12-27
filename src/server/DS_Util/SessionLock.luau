local Config = require(script.Parent.LoadConfig)
local Cache = require(script.Parent.Cache)
local Lock = {}

-- NOTE: This lock is currently local to a single server (in-memory via Cache)
-- and does not synchronize across servers via DataStore/MemoryStore.
local LockName = if game.JobId ~= "" then game.JobId else "Studio"

local function makeLockKey(storeName: string, key: string | number): string
	return "SessionLock:" .. LockName .. ":" .. tostring(storeName) .. ":" .. tostring(key)
end

Lock.GenerateLock = function(storeName: string, key: string | number): { any }?
	local duration = Config.General.SessionLock.LockTime or 30 -- Lock expires after 30 seconds by default
	local expiresAt = os.time() + duration
	local lockKey = makeLockKey(storeName, key)

	if not Cache.Add(lockKey, expiresAt, duration) then
		return nil
	end

	return { LockName, expiresAt }
end

Lock.RemoveLock = function(storeName: string, key: string | number): boolean
	-- uh herr derr idk  this legit only effects the cache but like I'm split on if this should call any store calls or not because people may wanna and should want to set custom meta data and if not kinda whats the point of this
	-- I'll look this over and consider it more when its not 4 am and I'm not tired
	return Cache.Remove(makeLockKey(storeName, key))
end

Lock.CheckLock = function(storeName: string, key: string | number): boolean
	local lockKey = makeLockKey(storeName, key)
	local lockValue = Cache.Get(lockKey)
	if typeof(lockValue) == "number" then
		if os.time() < lockValue then
			return true -- Lock is still valid
		else
			Cache.Remove(lockKey) -- Lock has expired, remove it
			return false
		end
	end
	return false -- No lock found
end

return Lock
