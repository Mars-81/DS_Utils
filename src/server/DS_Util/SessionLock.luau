local Config = require(script.Parent.Config)
local Cache = require(script.Parent.Cache)
local Lock = {}

-- ngl dont know if I actually wrote this or if this is autocomplete, check for validity
-- yea I think this was autocomplete

if not Config then
	local ConfigService = game:GetService("ConfigService")
	Config = ConfigService:GetConfig("DS_Utils")
end

local LockName = game.JobId

Lock.GenerateLock = function(storeName: string, key: string)
	local lockTime = os.time() + Config.General.SessionLock.LockTime -- Lock expires after 30 seconds
	Cache.Add(LockName .. key, storeName .. key, lockTime) -- realilistically this is kinda just a bad way to do this caching?

	return { LockName, lockTime }
end

Lock.RemoveLock = function(key: string)
	Cache.Remove(LockName .. key)
	-- uh herr derr idk  this legit only effects the cache but like I'm split on if this should call any store calls or not because people may wanna and should want to set custom meta data and if not kinda whats the point of this
	-- I'll look this over and consider it more when its not 4 am and I'm not tired
end

-- I hate this game, this kinda sucks
Lock.CheckLock = function(key: string)
	local lockValue = Cache.Get(LockName .. key)
	if lockValue then
		if os.time() < lockValue then
			return true -- Lock is still valid
		else
			Cache.Remove(lockKey) -- Lock has expired, remove it
			return false
		end

		-- like may aswell
		Cache.Validate(key) -- or even all beforehand and then do this if and then if there ret true if not ret false like klajsdkdaskjjdaskl
	end
	return false -- No lock found
end

return Lock
