-- =====================================================================
-- TEST PRELUDE (added by the regression harness -- NOT part of the library)
-- Everything below the "BEGIN ORIGINAL" marker is the byte-identical
-- content of src/server/DS_Util/DS_Utils.luau; the only in-body change
-- is the `DS_Util.__mocks = __mocks` export just above `return DS_Util`.
-- (Verify: tail -n +<prelude+1> this file | diff - <original>.)
-- Provides mock Roblox globals so the library can run under the luau
-- CLI, whose required-module environments are isolated (globals cannot
-- be injected from the host chunk; _G is read-only).
-- =====================================================================

local __mocks = {
	warns = {},
	stores = {},
	dtSeq = 0,
}

-- controllable clock so cache TTL behavior is deterministic under test
local __clockTime = 0
local os = {
	clock = function()
		return __clockTime
	end,
}
__mocks.setTime = function(t)
	__clockTime = t
end

local function makeKeyInfo(metadata, userIds)
	local ki = {}
	ki.GetMetadata = function() return metadata end
	ki.GetUserIds = function() return userIds end
	ki.Version = "mock"
	return ki
end

local function getStore(name)
	local s = __mocks.stores[name]
	if s == nil then
		s = {
			values = {},
			metas = {},
			userIds = {},
			attempts = { get = 0, update = 0, remove = 0, set = 0 },
			failGetLeft = 0,
			failUpdate = false,
			failRemove = false,
		}
		__mocks.stores[name] = s
	end
	return s
end

local mockDataStoreService = {}
mockDataStoreService.GetDataStore = function(_, name)
	local s = getStore(name)
	local ds = {}

	ds.GetAsync = function(_, key)
		s.attempts.get += 1
		if s.failGetLeft > 0 then
			s.failGetLeft -= 1
			error("simulated GetAsync failure #" .. s.attempts.get)
		end
		if s.values[key] == nil and s.metas[key] == nil then
			return nil, nil
		end
		return s.values[key], makeKeyInfo(s.metas[key], s.userIds[key])
	end

	ds.UpdateAsync = function(_, key, transform)
		s.attempts.update += 1
		if s.failUpdate then
			error("simulated UpdateAsync failure #" .. s.attempts.update)
		end
		local oldValue = s.values[key]
		local keyInfo = nil
		if oldValue ~= nil or s.metas[key] ~= nil or s.userIds[key] ~= nil then
			keyInfo = makeKeyInfo(s.metas[key], s.userIds[key])
		end
		-- engine calls transform with (currentValue, keyInfo) per official docs
		local newValue, userIds, metadata = transform(oldValue, keyInfo)
		s.values[key] = newValue
		s.metas[key] = metadata
		s.userIds[key] = userIds -- nil return clears userIds per docs
		return newValue, makeKeyInfo(s.metas[key], s.userIds[key])
	end

	ds.RemoveAsync = function(_, key)
		s.attempts.remove += 1
		if s.failRemove then
			error("simulated RemoveAsync failure #" .. s.attempts.remove)
		end
		s.values[key] = nil
		s.metas[key] = nil
		s.userIds[key] = nil
		return true, nil
	end

	ds.SetAsync = function(_, key, value, userIds, options, metadata)
		s.attempts.set += 1
		s.values[key] = value
		if options ~= nil and options.GetMetadata ~= nil then
			s.metas[key] = options:GetMetadata()
		elseif metadata ~= nil then
			s.metas[key] = metadata
		end
		if userIds ~= nil then
			s.userIds[key] = userIds
		end
		return true
	end

	return ds
end

local mockPlayers = {}
mockPlayers.GetUserIdFromNameAsync = function(_, name)
	if name == "KnownPlayer" then
		return 12345
	end
	error("could not find user by name: " .. tostring(name))
end

local mockServices = {
	DataStoreService = mockDataStoreService,
	Players = mockPlayers,
}

local game = {
	GetService = function(_, name)
		local s = mockServices[name]
		if s == nil then
			error("unknown service: " .. tostring(name))
		end
		return s
	end,
}

local warn = function(...)
	local w = __mocks.warns
	local parts = {}
	for i = 1, select("#", ...) do
		parts[i] = tostring((select(i, ...)))
	end
	w[#w + 1] = table.concat(parts, " | ")
end

local DateTime = {
	now = function()
		__mocks.dtSeq += 1
		local iso = string.format("2026-01-01T00:00:%02d", __mocks.dtSeq)
		local obj = {}
		obj.ToIsoDate = function() return iso end
		return obj
	end,
}

local Instance = {
	new = function(className)
		if className ~= "DataStoreSetOptions" then
			error("unexpected Instance.new(" .. tostring(className) .. ")")
		end
		local obj = {}
		local meta = nil
		obj.SetMetadata = function(_, m) meta = m end
		obj.GetMetadata = function() return meta end
		return obj
	end,
}

-- Load the REAL config, then shadow `require` so the library's
-- `require(script.Parent.Config)` resolves to it.
local rawRequire = require
local ConfigModule = rawRequire("../src/server/DS_Util/Config")
local require = function(_target)
	return ConfigModule
end
local script = { Parent = { Config = ConfigModule } }

__mocks.config = ConfigModule
__mocks.getStore = getStore

-- =====================================================================
-- BEGIN ORIGINAL DS_Utils.luau (byte-identical below this marker)
-- =====================================================================
local DataStoreService = game:GetService("DataStoreService")
local Config = require(script.Parent.Config)

export type CacheEntry = {
	Value: any?,
	MetaValue: any?,
	TimeStamp: number,
	CacheTime: number
}

local Cache = {} :: {[string]: CacheEntry}

-- Resolves the effective datastore config for an optional DataStore argument:
-- returns the passed config, or the configured default when none was passed.
-- The default is deterministic: the alphabetically-first datastore name
-- (iteration order of a Lua table is unspecified, so next() cannot be relied
-- on to mean "the first datastore in config"). Configure a single datastore,
-- or pass an explicit config, to avoid relying on this.
local function resolveDataStore(DataStore: Config.DataStoreConfig?): Config.DataStoreConfig?
	if DataStore then
		return DataStore
	end
	local best: Config.DataStoreConfig? = nil
	for _, StoreCfg in pairs(Config.DataStores) do
		if best == nil or StoreCfg.Name < best.Name then
			best = StoreCfg
		end
	end
	return best
end

-- Data cache keys are namespaced by datastore so cached entries from
-- different datastores can never collide with each other.
local function dataCacheKey(StoreCfg: Config.DataStoreConfig, Key: string | number): string
	return "DS:" .. StoreCfg.Name .. ":" .. tostring(Key)
end

local function LogError(_message: string, _Data:any): () end
local function GetCache(_Name: string): () end
local function SetCache(_Name: string, _Value: any, _MetaValue: any, _TimeToCache: number): () end
local function ValidateCache(): () end
local function RemoveKey(_Key: string): () end

local DS_Util = {
	-- Logs and error if configured to log errors --
	LogError = function(message: string, Data: any): ()
		-- dedupe: skip re-logging the same message while its cache entry is valid
		local LastError: CacheEntry? = GetCache("LastError")
		if LastError and LastError.Value == message then
			return
		end
		if Config.Error.CacheErrors then
			SetCache("LastError", message, nil, Config.Error.ErrorCacheTime or 30)
		end
		if Config.Error.LogToStore then
			local storeName = Config.Error.StoreLogTo
			if storeName == nil then
				local defaultStore = resolveDataStore(nil)
				if defaultStore then
					storeName = defaultStore.Name
				end
			end
			if storeName ~= nil then
				local DataStore = DataStoreService:GetDataStore(storeName)
				local Key = tostring(DateTime.now():ToIsoDate())

				if DataStore then
					local Success, Err = pcall(function()
						local TimeStamp: string = tostring(DateTime.now())
						-- UpdateAsync (not GetAsync+SetAsync) so concurrent log
						-- writers cannot overwrite each other's entries
						DataStore:UpdateAsync(Key, function(OldLog: any)
							local Log: any = OldLog or {} -- existing or new
							Log[TimeStamp] = {
								Message = message,
								Data = Data,
							}
							return Log
						end)
					end)
					if not Success and Config.Error.PrintMessage then
						warn("DS_Util LogError failed to log error: " .. tostring(Err))
					end
					return
				else
					if Config.Error.PrintMessage then
						warn("DS_Util LogError failed: DataStore is nil")
					end
					return
				end
			else
				if Config.Error.PrintMessage then
					warn("DS_Util LogError failed: no datastore configured to log to")
				end
				return
			end
		elseif Config.Error.PrintMessage then
			warn("DS_Util Error: " .. message)
			return
		else
			return
		end
	end,
	-- wraps "GetUserIdFromNameAsync()" --
	-- will cache a key as the players name if caching is configured --
	GetPlayerIdFromName = function(Name: string): number?
		local defaultStore = resolveDataStore(nil)
		local cacheName = "Players:" .. Name
		if defaultStore and defaultStore.CacheResults then
			local CacheEntry: CacheEntry? = GetCache(cacheName)
			if CacheEntry then
				return CacheEntry.Value
			end
		end
		local PlayerService = game:GetService("Players")
		local Key: number?
		local success, err = pcall(function()
			Key = PlayerService:GetUserIdFromNameAsync(Name)
		end)
		if success and Key then
			if defaultStore and defaultStore.CacheResults then
				SetCache(cacheName, Key, nil, defaultStore.CacheTime or 5)
			end
			return Key
		else
			LogError("GetPlayerIdFromName failed for name: " .. Name, err)
			return nil
		end
	end,

	-- DataStore data functions --

	-- Returns specified data type from a key, returns nill on error --
	-- caches data with the key if caching is configured --
	ReturnData = function(DataStore: Config.DataStoreConfig?, Key: string | number, Type: "Value" | "Metadata" | "All"): (any?, any?)
		local StoreCfg = resolveDataStore(DataStore)
		if not StoreCfg then
			LogError("ReturnData failed: No DataStores configured", nil)
			return
		end
		local Store = DataStoreService:GetDataStore(StoreCfg.Name)
		if not Store then
			LogError("ReturnData failed: DataStore is nil", nil)
			return
		else
			local cacheKey = dataCacheKey(StoreCfg, Key)
			if StoreCfg.CacheResults then
				local CacheEntry: CacheEntry? = GetCache(cacheKey)
				if CacheEntry then
					if Type == "Value" then
						return CacheEntry.Value
					elseif Type == "Metadata" then
						return CacheEntry.MetaValue
					elseif Type == "All" then
						return CacheEntry.Value, CacheEntry.MetaValue
					end
				end
			end
			local success, valueData, metaData: DataStoreKeyInfo = pcall(function()
				return Store:GetAsync(tostring(Key))
			end)
			if success then
				local MetaReturn: any
				if not metaData then
					MetaReturn = {}
				else
					MetaReturn = metaData:GetMetadata()
				end
				if StoreCfg.CacheResults then
					SetCache(cacheKey, valueData, MetaReturn, StoreCfg.CacheTime)
				end
				if Type == "All" then
					return valueData, MetaReturn
				elseif Type == "Value" then
					return valueData
				elseif Type == "Metadata" then
					return MetaReturn
				else
					LogError("ReturnData failed: Bad Data type specified", nil)
					return nil, nil
				end
			else
				LogError("ReturnData failed: Error getting data from DataStore", nil)
				if StoreCfg.RetryOnFailure then
					local retrySuccess, retryValue, retryMetaData = pcall(function()
						return Store:GetAsync(tostring(Key))
					end)
					if retrySuccess then
						local MetaReturn: any
						if not retryMetaData then
							MetaReturn = {}
						else
							MetaReturn = retryMetaData:GetMetadata()
						end
						if StoreCfg.CacheResults then
							SetCache(cacheKey, retryValue, MetaReturn, StoreCfg.CacheTime)
						end
						if Type == "All" then
							return retryValue, MetaReturn
						elseif Type == "Value" then
							return retryValue
						elseif Type == "Metadata" then
							return MetaReturn
						else
							LogError("ReturnData failed: Bad Data type specified", nil)
							return nil, nil
						end
					else
						LogError("ReturnData failed: Retry failed getting data from DataStore", nil)
						return nil, nil
					end
				end
				return nil, nil
			end
		end
	end,
	-- Saves provided data to key of chosen DataStore (or the default datastore) --
	-- When setting all, provide a table with a "Value" and "Metadata" key --
	-- caches data with the key if caching is configured --
	SaveData = function(DataStore: Config.DataStoreConfig?, Key: string | number, Type: "Value" | "Metadata" | "All", Data: any): ()
		local StoreCfg = resolveDataStore(DataStore)
		if not StoreCfg then
			LogError("SaveData failed: No DataStores configured", nil)
			return
		end
		local Store = DataStoreService:GetDataStore(StoreCfg.Name)
		if not Store then
			LogError("SaveData failed: DataStore is nil", nil)
			return
		end
		local cacheKey = dataCacheKey(StoreCfg, Key)

		if Type == "Value" then
			local savedValue: any = nil
			local savedMeta: any = nil
			local success, err = pcall(function()
				Store:UpdateAsync(tostring(Key), function(_, OldKeyInfo: DataStoreKeyInfo?)
					-- only the value changes; preserve existing metadata and user IDs
					local newMeta = OldKeyInfo and OldKeyInfo:GetMetadata() or {}
					savedValue, savedMeta = Data, newMeta
					return Data, OldKeyInfo and OldKeyInfo:GetUserIds() or nil, newMeta
				end)
			end)
			if success then
				if StoreCfg.CacheResults then
					SetCache(cacheKey, savedValue, savedMeta, StoreCfg.CacheTime)
				end
				return
			else
				LogError("Error saving player data: ", err)
				return
			end
		elseif Type == "Metadata" then
			local savedValue: any = nil
			local savedMeta: any = nil
			local success, err = pcall(function()
				Store:UpdateAsync(tostring(Key), function(OldValue, OldKeyInfo: DataStoreKeyInfo?)
					-- only the metadata changes; a falsy Data clears it; preserve user IDs
					local newMeta = Data or {}
					savedValue, savedMeta = OldValue, newMeta
					return OldValue, OldKeyInfo and OldKeyInfo:GetUserIds() or nil, newMeta
				end)
			end)
			if success then
				if StoreCfg.CacheResults then
					SetCache(cacheKey, savedValue, savedMeta, StoreCfg.CacheTime)
				end
				return
			else
				LogError("Error saving player data: ", err)
				return
			end
		elseif Type == "All" then
			local savedValue: any = nil
			local savedMeta: any = nil
			local success, err = pcall(function()
				Store:UpdateAsync(tostring(Key), function(OldValue, OldKeyInfo: DataStoreKeyInfo?)
					-- "All" expects a wrapper table with optional "Value" and "Metadata"
					-- keys; a plain (non-wrapper) value is stored as the value. Missing
					-- fields are preserved from the existing key so a partial update
					-- never wipes the other half (a nil value return would delete it).
					local newValue: any
					local newMeta: any
					if type(Data) == "table" and (Data.Value ~= nil or Data.Metadata ~= nil) then
						newValue = Data.Value
						newMeta = Data.Metadata
					else
						newValue = Data
					end
					if newValue == nil then
						newValue = OldValue
					end
					if newMeta == nil then
						newMeta = OldKeyInfo and OldKeyInfo:GetMetadata() or {}
					end
					savedValue, savedMeta = newValue, newMeta
					return newValue, OldKeyInfo and OldKeyInfo:GetUserIds() or nil, newMeta
				end)
			end)
			if success then
				if StoreCfg.CacheResults then
					SetCache(cacheKey, savedValue, savedMeta, StoreCfg.CacheTime)
				end
				return
			else
				LogError("Error saving player data: ", err)
				return
			end
		else
			LogError("SaveData failed: Invalid Type specified", nil)
			return
		end
	end,
	-- Removes data of specified type from key --
	-- If Type is "All" it will delete the key --
	RemoveData = function(DataStore: Config.DataStoreConfig?, Key: string | number, Type: "Value" | "Metadata" | "All"): ()
		local StoreCfg = resolveDataStore(DataStore)
		if not StoreCfg then
			LogError("RemoveData failed: No DataStores configured", nil)
			return
		end
		local Store = DataStoreService:GetDataStore(StoreCfg.Name)
		if not Store then
			LogError("RemoveData failed: DataStore is nil", nil)
			return
		end
		local cacheKey = dataCacheKey(StoreCfg, Key)

		if Type == "Value" then
			local success, err = pcall(function()
				Store:UpdateAsync(tostring(Key), function(_, OldKeyInfo: DataStoreKeyInfo?)
					-- blank the value but keep metadata and user IDs
					return {}, OldKeyInfo and OldKeyInfo:GetUserIds() or nil, OldKeyInfo and OldKeyInfo:GetMetadata() or {}
				end)
			end)
			if success then
				if StoreCfg.CacheResults then
					RemoveKey(cacheKey)
				end
				return
			else
				LogError("Error deleting player data: ", err)
				if StoreCfg.RetryOnFailure then
					local _success, _err = pcall(function()
						Store:UpdateAsync(tostring(Key), function(_, OldKeyInfo: DataStoreKeyInfo?)
							return {}, OldKeyInfo and OldKeyInfo:GetUserIds() or nil, OldKeyInfo and OldKeyInfo:GetMetadata() or {}
						end)
					end)
					if _success then
						if StoreCfg.CacheResults then
							RemoveKey(cacheKey)
						end
						return
					else
						LogError("Error deleting player data on retry: ", _err)
						return
					end
				end
				return
			end
		elseif Type == "Metadata" then
			local success, err = pcall(function()
				Store:UpdateAsync(tostring(Key), function(valueData, OldKeyInfo: DataStoreKeyInfo?)
					return valueData, OldKeyInfo and OldKeyInfo:GetUserIds() or nil, {}
				end)
			end)
			if success then
				if StoreCfg.CacheResults then
					RemoveKey(cacheKey)
				end
				return
			else
				LogError("Error deleting player metadata: ", err)
				if StoreCfg.RetryOnFailure then
					local _success, _err = pcall(function()
						Store:UpdateAsync(tostring(Key), function(valueData, OldKeyInfo: DataStoreKeyInfo?)
							return valueData, OldKeyInfo and OldKeyInfo:GetUserIds() or nil, {}
						end)
					end)
					if _success then
						if StoreCfg.CacheResults then
							RemoveKey(cacheKey)
						end
						return
					else
						LogError("Error deleting player metadata on retry: ", _err)
						return
					end
				end
				return
			end
		elseif Type == "All" then
			local success, err = pcall(function()
				Store:RemoveAsync(tostring(Key))
			end)
			if success then
				if StoreCfg.CacheResults then
					RemoveKey(cacheKey)
				end
				return
			else
				LogError("Error deleting Key: " .. Key .. " error: ", err)
				if StoreCfg.RetryOnFailure then
					local _success, _err = pcall(function()
						Store:RemoveAsync(tostring(Key))
					end)
					if _success then
						if StoreCfg.CacheResults then
							RemoveKey(cacheKey)
						end
						return
					else
						LogError("Error deleting Key on retry: " .. Key .. " error: ", _err)
						return
					end
				end
				return
			end
		else
			LogError("Invalid Type specified for deleting data.")
			return
		end
	end,

	-- cache functions --


	-- Adds a key to the cache --
	AddKey = function(Key: string, Value: any, MetaValue: any, TimeToCache: number): ()
		if Config.Cache.CacheAutoClean and Config.Cache.MaxCacheSize and Config.Cache.CacheSize > Config.Cache.MaxCacheSize then
			ValidateCache()
		end

		if Cache[Key] == nil then
			Config.Cache.CacheSize = Config.Cache.CacheSize + 1
		end
		Cache[Key] = {
			Value = Value,
			MetaValue = MetaValue,
			TimeStamp = os.clock(),
			CacheTime = math.max(0, TimeToCache or 1)
		}
	end,

	-- Retrieves cached key if it exists and is valid --
	GetKey = function(Key: string): CacheEntry?
		local CacheEntry: CacheEntry? = Cache[Key]
		if CacheEntry then
			if os.clock() - CacheEntry.TimeStamp <= CacheEntry.CacheTime then
				return CacheEntry
			else
				Config.Cache.CacheSize = Config.Cache.CacheSize - 1
				Cache[Key] = nil
				return nil
			end
		else
			return nil
		end
	end,

	-- clears a specific key from the cache --
	RemoveKey = function(Key: string): ()
		if Cache[Key] ~= nil then
			Config.Cache.CacheSize = Config.Cache.CacheSize - 1
			Cache[Key] = nil
		end
	end,

	-- Clears entire cache --
	ClearCache = function(): ()
		table.clear(Cache)
		Config.Cache.CacheSize = 0
	end,

	-- validates all keys in cache --
	ValidateCache = function(): ()
		local now = os.clock()
		for Key, Entry in pairs(Cache) do
			if now - Entry.TimeStamp > Entry.CacheTime then
				Config.Cache.CacheSize = Config.Cache.CacheSize - 1
				Cache[Key] = nil
			end
		end
	end,
}

LogError = function(message: string, Data: any): () 
	DS_Util.LogError(message, Data)
end

GetCache = function(Name: string): CacheEntry?
	return DS_Util.GetKey(Name)
end

SetCache = function(_Name, _Value, _MetaValue, _TimeToCache) : ()
	DS_Util.AddKey(_Name, _Value, _MetaValue, _TimeToCache)
end

ValidateCache = function(): ()
	DS_Util.ValidateCache()
end

RemoveKey = function(Key: string): ()
	DS_Util.RemoveKey(Key)
end

DS_Util.__mocks = __mocks

return DS_Util 