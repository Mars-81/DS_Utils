local HttpService = game:GetService("HttpService")
local Config = require(script.Parent.LoadConfig)
local Store = require(script.Parent.Store)

local Lock = {}

-- Cross-server session locking backed by DataStore key metadata via UpdateAsync.
-- Uses a dedicated in-memory table (not Cache) to track this server's active leases
-- so locks are never evicted by Config.Cache.MaxCacheSize.
local MAX_METADATA_BYTES = 300
local ServerToken = HttpService:GenerateGUID(false)
local LocalLocks: { [string]: { Token: string, ExpiresAt: number } } = {}

local function getMetaKey(): string
	local sessionConfig = Config.General.SessionLock
	return (sessionConfig and sessionConfig.MetadataKey) or "_dsLock"
end

local function getLockDuration(): number
	local sessionConfig = Config.General.SessionLock
	return (sessionConfig and sessionConfig.LockTime) or 30
end

local function makeKey(storeName: string, key: string | number): string
	return tostring(storeName) .. ":" .. tostring(key)
end

local function encodeLock(token: string, expiresAt: number): string
	return token .. ":" .. string.format("%d", math.floor(expiresAt))
end

local function decodeLock(raw: any): (string?, number?)
	if typeof(raw) ~= "string" then
		return nil, nil
	end
	-- Split on the last ":" so tokens containing colons still decode cleanly.
	local token, expiresStr = string.match(raw, "^(.+):(%d+)$")
	if not token or not expiresStr then
		return nil, nil
	end
	local expiresAt = tonumber(expiresStr)
	if token == "" or expiresAt == nil then
		return nil, nil
	end
	return token, expiresAt
end

local function cloneMeta(meta: { [string]: any }?): { [string]: any }
	local out = {}
	if typeof(meta) == "table" then
		for k, v in pairs(meta) do
			out[k] = v
		end
	end
	return out
end

local function metadataFitsLimit(meta: { [string]: any }): (boolean, string?)
	local ok, encoded = pcall(function()
		return HttpService:JSONEncode(meta)
	end)
	if not ok then
		return false, "Failed to serialize lock metadata: " .. tostring(encoded)
	end
	if #encoded > MAX_METADATA_BYTES then
		return false,
			"Session lock metadata exceeds Roblox's "
				.. tostring(MAX_METADATA_BYTES)
				.. "-character metadata limit ("
				.. tostring(#encoded)
				.. " chars)"
	end
	return true, nil
end

-- Pure helper (never yields): safe to call inside a DataStore:UpdateAsync callback.
-- Verifies that another server does not hold a live lock and that this server
-- has not lost ownership of a lock it previously recorded locally.
function Lock.CanAccess(storeName: string, key: string | number, keyInfo: DataStoreKeyInfo?): (boolean, string?)
	local lockKey = makeKey(storeName, key)
	local existingMeta = if keyInfo then keyInfo:GetMetadata() else nil
	local remoteToken, remoteExpires = decodeLock(existingMeta and existingMeta[getMetaKey()])
	local localRecord = LocalLocks[lockKey]
	local now = os.time()

	if remoteToken ~= nil and remoteToken ~= ServerToken and (remoteExpires or 0) > now then
		return false, "Key is locked by another server until " .. tostring(remoteExpires)
	end

	-- Even if remoteToken is nil now, another server may have taken over and
	-- later released the key since this server acquired its lock.
	if localRecord ~= nil and remoteToken ~= localRecord.Token then
		return false, "Lock ownership was lost to another server"
	end

	return true, nil
end

-- Pure helper (never yields): clones existing metadata and updates or clears
-- only the reserved lock key, preserving all custom user metadata keys.
function Lock.ApplyLockMetadata(
	existingMeta: { [string]: any }?,
	unlock: boolean?
): ({ [string]: any }?, number?, string?)
	local nextMeta = cloneMeta(existingMeta)
	local keyName = getMetaKey()

	if unlock then
		nextMeta[keyName] = nil
		return nextMeta, nil, nil
	end

	local expiresAt = os.time() + getLockDuration()
	nextMeta[keyName] = encodeLock(ServerToken, expiresAt)

	local fits, err = metadataFitsLimit(nextMeta)
	if not fits then
		return nil, nil, err
	end

	return nextMeta, expiresAt, nil
end

-- Records/clears local ownership after an UpdateAsync orchestrated by DS_Utils succeeds.
function Lock.TrackLocal(storeName: string, key: string | number, expiresAt: number)
	LocalLocks[makeKey(storeName, key)] = {
		Token = ServerToken,
		ExpiresAt = expiresAt,
	}
end

function Lock.UntrackLocal(storeName: string, key: string | number)
	LocalLocks[makeKey(storeName, key)] = nil
end

-- Fast zero-yield check against this server's in-memory lease table.
function Lock.IsOwnedLocally(storeName: string, key: string | number): boolean
	local record = LocalLocks[makeKey(storeName, key)]
	if not record then
		return false
	end
	return os.time() < record.ExpiresAt
end

-- Acquires (or re-acquires if already owned by this server) a cross-server lock.
-- UpdateAsync cancels writes when a callback returns nil, so locking a key that
-- does not exist yet requires a non-nil defaultValue.
function Lock.Acquire(
	storeName: string,
	key: string | number,
	defaultValue: any?
): (boolean, { Token: string, ExpiresAt: number } | string)
	local lockKey = makeKey(storeName, key)
	local acquired = false
	local failureReason: string? = nil
	local acquiredExpiresAt: number? = nil

	local ok, err = Store.Update(storeName, key, function(currentValue, keyInfo: DataStoreKeyInfo?)
		-- Reset per invocation because UpdateAsync may retry the callback.
		acquired = false
		failureReason = nil
		acquiredExpiresAt = nil

		if currentValue == nil and defaultValue == nil then
			failureReason = "Cannot acquire metadata lock on a non-existent key without a defaultValue"
			return nil
		end

		local existingMeta = if keyInfo then keyInfo:GetMetadata() else nil
		local existingUserIds = if keyInfo then keyInfo:GetUserIds() else nil
		local remoteToken, remoteExpires = decodeLock(existingMeta and existingMeta[getMetaKey()])
		local now = os.time()

		if remoteToken ~= nil and remoteToken ~= ServerToken and (remoteExpires or 0) > now then
			failureReason = "Key is locked by another server until " .. tostring(remoteExpires)
			return nil
		end

		local nextMeta, expiresAt, metaErr = Lock.ApplyLockMetadata(existingMeta, false)
		if not nextMeta or expiresAt == nil then
			failureReason = metaErr or "Failed to build lock metadata"
			return nil
		end

		acquired = true
		acquiredExpiresAt = expiresAt
		local nextValue = if currentValue ~= nil then currentValue else defaultValue
		return nextValue, existingUserIds, nextMeta
	end, false)

	if not ok then
		return false, tostring(err)
	end
	if not acquired or acquiredExpiresAt == nil then
		return false, failureReason or "Failed to acquire lock for '" .. lockKey .. "'"
	end

	local record = { Token = ServerToken, ExpiresAt = acquiredExpiresAt }
	LocalLocks[lockKey] = record
	return true, record
end

-- Extends the active lock lease only if this server still owns it remotely.
function Lock.Renew(storeName: string, key: string | number): (boolean, number | string)
	local lockKey = makeKey(storeName, key)
	local renewed = false
	local failureReason: string? = nil
	local renewedExpiresAt: number? = nil

	local ok, err = Store.Update(storeName, key, function(currentValue, keyInfo: DataStoreKeyInfo?)
		renewed = false
		failureReason = nil
		renewedExpiresAt = nil

		if currentValue == nil then
			failureReason = "Lock target key no longer exists"
			return nil
		end

		local existingMeta = if keyInfo then keyInfo:GetMetadata() else nil
		local existingUserIds = if keyInfo then keyInfo:GetUserIds() else nil
		local remoteToken = decodeLock(existingMeta and existingMeta[getMetaKey()])

		if remoteToken ~= ServerToken then
			failureReason = "Lock ownership was lost to another server"
			return nil
		end

		local nextMeta, expiresAt, metaErr = Lock.ApplyLockMetadata(existingMeta, false)
		if not nextMeta or expiresAt == nil then
			failureReason = metaErr or "Failed to build renewed lock metadata"
			return nil
		end

		renewed = true
		renewedExpiresAt = expiresAt
		return currentValue, existingUserIds, nextMeta
	end, false)

	if not ok then
		return false, tostring(err)
	end
	if not renewed or renewedExpiresAt == nil then
		LocalLocks[lockKey] = nil
		return false, failureReason or "Failed to renew lock for '" .. lockKey .. "'"
	end

	LocalLocks[lockKey] = { Token = ServerToken, ExpiresAt = renewedExpiresAt }
	return true, renewedExpiresAt
end

-- Releases the lock only if this server still owns it (or the key no longer has our lock).
function Lock.Release(storeName: string, key: string | number): (boolean, string?)
	local lockKey = makeKey(storeName, key)
	local released = false
	local failureReason: string? = nil

	local ok, err = Store.Update(storeName, key, function(currentValue, keyInfo: DataStoreKeyInfo?)
		released = false
		failureReason = nil

		if currentValue == nil then
			-- Key is already gone; nothing left to unlock remotely.
			released = true
			return nil
		end

		local existingMeta = if keyInfo then keyInfo:GetMetadata() else nil
		local existingUserIds = if keyInfo then keyInfo:GetUserIds() else nil
		local remoteToken = decodeLock(existingMeta and existingMeta[getMetaKey()])

		if remoteToken == nil then
			released = true
			return nil
		end
		if remoteToken ~= ServerToken then
			failureReason = "Lock is owned by another server"
			return nil
		end

		local nextMeta = Lock.ApplyLockMetadata(existingMeta, true)
		released = true
		return currentValue, existingUserIds, nextMeta
	end, false)

	if not ok then
		return false, tostring(err)
	end
	if not released then
		return false, failureReason or "Failed to release lock for '" .. lockKey .. "'"
	end

	LocalLocks[lockKey] = nil
	return true, nil
end

-- Non-writing lock status check via Store.Get(..., "Meta").
-- Note: GetAsync results may be cached by Roblox for up to 4 seconds;
-- atomic ownership checks during writes should use Lock.CanAccess inside UpdateAsync.
function Lock.Check(storeName: string, key: string | number): (boolean, string?, number?, string?)
	local meta, err = Store.Get(storeName, key, "Meta")
	if err ~= nil then
		return false, nil, nil, err
	end
	local remoteToken, remoteExpires = decodeLock(meta and meta[getMetaKey()])
	if remoteToken == nil or remoteExpires == nil then
		return false, nil, nil, nil
	end
	if os.time() < remoteExpires then
		return true, remoteToken, remoteExpires, nil
	end
	return false, remoteToken, remoteExpires, nil
end

return Lock
