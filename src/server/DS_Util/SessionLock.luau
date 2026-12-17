local Config = require(script.Parent.Config)
local Cache = require(script.Parent.Cache)
local Lock = {}

Lock.GenerateLock = function(storeName: string, key: string)
	local lockKey = storeName .. "_" .. key .. "_lock"
	local lockValue = os.time() + 30 -- Lock expires after 30 seconds
	local success, errorMessage = pcall(function()
		Cache.Add(lockKey, lockValue, 30)
	end)

	if not success then
		error("Failed to generate lock for '" .. storeName .. "' and key '" .. key .. "': " .. errorMessage)
	end

	return lockKey
end

Lock.RemoveLock = function(lockKey: string)
	local success, errorMessage = pcall(function()
		Cache.Remove(lockKey)
	end)

	if not success then
		error("Failed to remove lock for key '" .. lockKey .. "': " .. errorMessage)
	end
end

Lock.CheckLock = function(lockKey: string)
	local lockValue = Cache.Get(lockKey)
	if lockValue then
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
