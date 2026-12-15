--!nocheck
-- =====================================================================
-- Regression suite for the DS_Utils bug-fix PR.
-- Every check asserts the CORRECT (fixed) behavior; all must pass.
-- Bug IDs (B1..B16) refer to the audit report; "(new)" marks the
-- additionally-reported findings (CacheAutoClean unread, per-datastore
-- cache namespacing, arbitrary next() default store, err/_err on the
-- RemoveData("All") retry path).
--
-- Run:  cd /workspace && /opt/pi-tools/luau-bin/luau tests/regression_tests.luau
--
-- Depends on tests/ds_utils_under_test.luau: a copy of
-- src/server/DS_Util/DS_Utils.luau with a mock Roblox prelude (see that
-- file's header). To regenerate after library changes:
--   cp src/server/DS_Util/DS_Utils.luau tests/ds_utils_under_test.luau
--   then re-apply the prelude + `DS_Util.__mocks = __mocks` export, and
--   verify: tail -n +<marker+2> <copy> | diff - <src> shows only the
--   __mocks export lines.
-- =====================================================================

local DS = require("./ds_utils_under_test")
local M = DS.__mocks
local ConfigModule = M.config

local passed, failed = 0, 0
local failures = {}

local function fmt(v)
	if v == nil then
		return "nil"
	elseif type(v) == "table" then
		local parts = {}
		for k2, v2 in pairs(v) do
			parts[#parts + 1] = tostring(k2) .. "=" .. tostring(v2)
		end
		return "{" .. table.concat(parts, ", ") .. "}"
	else
		return tostring(v)
	end
end

local function check(name, condition, detail)
	if condition then
		passed += 1
		print(string.format("PASS  %s", name))
	else
		failed += 1
		failures[#failures + 1] = name
		local suffix = detail ~= nil and ("  -- got: " .. fmt(detail)) or ""
		print(string.format("FAIL  %s%s", name, suffix))
	end
end

local function deepClone(t)
	local out = {}
	for k, v in pairs(t) do
		if type(v) == "table" then
			out[k] = deepClone(v)
		else
			out[k] = v
		end
	end
	return out
end

local pristine = deepClone(ConfigModule)

local function restore(dst, src)
	for k in pairs(dst) do
		dst[k] = nil
	end
	for k, v in pairs(src) do
		dst[k] = deepClone(v)
	end
end

local function reset()
	restore(ConfigModule, pristine)
	for name in pairs(M.stores) do
		M.stores[name] = nil
	end
	table.clear(M.warns)
	DS.ClearCache()
	M.setTime(0)
end

local function getStore(name)
	return M.getStore(name)
end

local function defaultCfg()
	return ConfigModule.DataStores.ExampleDataStore
end

local function dataKey(name, key)
	return "DS:" .. (name or "ExampleDataStore") .. ":" .. tostring(key)
end

local function warnTexts()
	local out = {}
	for _, w in ipairs(M.warns) do
		out[#out + 1] = w
	end
	return out
end

local function warnCount(substr)
	local n = 0
	for _, w in ipairs(M.warns) do
		if string.find(w, substr, 1, true) then
			n += 1
		end
	end
	return n
end

-- collects Message/Data payloads of every error-log entry in a store
local function collectLogEntries(store)
	local messages, datas = {}, {}
	for _, log in pairs(store.values) do
		if type(log) == "table" then
			for _, entry in pairs(log) do
				if type(entry) == "table" then
					if entry.Message ~= nil then
						messages[#messages + 1] = tostring(entry.Message)
					end
					if entry.Data ~= nil then
						datas[#datas + 1] = tostring(entry.Data)
					end
				end
			end
		end
	end
	return messages, datas
end

local function contains(list, value)
	for _, v in ipairs(list) do
		if v == value then
			return true
		end
	end
	return false
end

-- substring variant: pcall'd error() strings may carry a "file:line: " prefix
local function containsSub(list, substr)
	for _, v in ipairs(list) do
		if string.find(v, substr, 1, true) then
			return true
		end
	end
	return false
end

-- =====================================================================
-- B1: nil DataStore argument must fall back to the configured default
-- =====================================================================
reset()
do
	local store = getStore("ExampleDataStore")
	store.values["k"] = 42
	local v = DS.ReturnData(nil, "k", "Value")
	check("B1: ReturnData(nil) uses default datastore", v == 42, v)
end

reset()
do
	DS.SaveData(nil, "k", "Value", 7)
	local store = getStore("ExampleDataStore")
	check("B1: SaveData(nil) writes to default datastore", store.values["k"] == 7, store.values["k"])
end

reset()
do
	local store = getStore("ExampleDataStore")
	store.values["k"] = 1
	DS.RemoveData(nil, "k", "All")
	check("B1: RemoveData(nil) deletes from default datastore", store.values["k"] == nil, store.values["k"])
end

reset()
do
	for name in pairs(ConfigModule.DataStores) do
		ConfigModule.DataStores[name] = nil
	end
	local v = DS.ReturnData(nil, "k", "Value")
	check("B1: no datastores configured -> soft fail", v == nil, v)
	check("B1: no datastores configured -> logged", warnCount("No DataStores configured") >= 1, warnTexts())
end

-- =====================================================================
-- B2: LogError must not index Config.DataStores[1]; StoreLogTo=nil falls
-- back to the default datastore
-- =====================================================================
reset()
do
	ConfigModule.Error.LogToStore = true
	ConfigModule.Error.StoreLogTo = nil
	DS.LogError("boom", nil)
	local messages = collectLogEntries(getStore("ExampleDataStore"))
	check("B2: LogError(StoreLogTo=nil) logs to default store", contains(messages, "boom"), messages)
	check("B2: no crash-warn from LogError", warnCount("failed") == 0, warnTexts())
end

-- =====================================================================
-- B3: retry paths must read RetryOnFailure from the resolved config
-- (previously indexed Config.DataStores[DataStore or 1] -> crash)
-- =====================================================================
reset()
do
	local cfg = defaultCfg()
	cfg.RetryOnFailure = true
	local store = getStore("ExampleDataStore")
	store.values["k"] = 42
	store.failGetLeft = 1
	local v = DS.ReturnData(cfg, "k", "Value")
	check("B3: ReturnData retries failed GetAsync", v == 42 and store.attempts.get == 2, { v = v, gets = store.attempts.get })
end

reset()
do
	local cfg = defaultCfg()
	cfg.RetryOnFailure = false
	local store = getStore("ExampleDataStore")
	store.values["k"] = 1
	store.failUpdate = true
	DS.RemoveData(cfg, "k", "Value")
	check("B3: RemoveData with retry disabled does not crash", store.attempts.update == 1, store.attempts.update)
	check("B3: failure logged", warnCount("Error deleting player data") >= 1, warnTexts())
end

-- =====================================================================
-- B5: RemoveData("Value") retry must not be dead code
-- =====================================================================
reset()
do
	local cfg = defaultCfg()
	cfg.RetryOnFailure = true
	local store = getStore("ExampleDataStore")
	store.values["k"] = 1
	store.failUpdate = true
	DS.RemoveData(cfg, "k", "Value")
	check("B5: RemoveData(Value) retry executes", store.attempts.update == 2, store.attempts.update)
	check("B5: retry failure logged with _err", warnCount("on retry") >= 1, warnTexts())
end

-- =====================================================================
-- B6: config field casing (RetryOnFailure) consistent end to end
-- =====================================================================
reset()
do
	local cfg = defaultCfg()
	check("B6: default config uses RetryOnFailure", cfg.RetryOnFailure == true and cfg.retryOnFailure == nil, { cfg.RetryOnFailure, cfg.retryOnFailure })
end

-- =====================================================================
-- B4: cache TTL must use the CacheTime field (not the .cacheTime typo)
-- =====================================================================
reset()
do
	local cfg = defaultCfg()
	cfg.CacheResults = true
	cfg.CacheTime = 100
	local store = getStore("ExampleDataStore")
	store.values["k"] = 1
	DS.ReturnData(cfg, "k", "Value")
	local entry = DS.GetKey(dataKey("ExampleDataStore", "k"))
	check("B4: cached entry uses CacheTime", entry ~= nil and entry.CacheTime == 100, entry ~= nil and entry.CacheTime)
end

reset()
do
	local cfg = defaultCfg()
	cfg.CacheResults = true
	cfg.CacheTime = nil
	local store = getStore("ExampleDataStore")
	store.values["k"] = 1
	DS.ReturnData(cfg, "k", "Value")
	local entry = DS.GetKey(dataKey("ExampleDataStore", "k"))
	check("B4: absent CacheTime falls back to 1s", entry ~= nil and entry.CacheTime == 1, entry ~= nil and entry.CacheTime)
end

-- =====================================================================
-- B7: LogError dedupe keys on the message (was comparing against Data)
-- =====================================================================
reset()
do
	DS.LogError("boom")
	DS.LogError("boom")
	check("B7: identical message deduped", #M.warns == 1, warnTexts())
	DS.LogError("other")
	check("B7: different message logged", #M.warns == 2, warnTexts())
end

reset()
do
	-- old bug: second call's Data matched the cached message -> wrongly dropped
	DS.LogError("dup", "dup")
	DS.LogError("a different message", "dup")
	check("B7: no false suppression when Data collides with cached message", #M.warns == 2, warnTexts())
end

-- =====================================================================
-- B8: successful store logging must not warn
-- =====================================================================
reset()
do
	ConfigModule.Error.LogToStore = true
	ConfigModule.Error.StoreLogTo = "ErrStore"
	DS.LogError("msg", nil)
	check("B8: successful store log produces no warns", #M.warns == 0, warnTexts())
	local messages = collectLogEntries(getStore("ErrStore"))
	check("B8: entry actually written", #messages == 1 and messages[1] == "msg", messages)
end

-- =====================================================================
-- B9: CacheSize accounting (no inflation on overwrite, decrements, reset)
-- =====================================================================
reset()
do
	DS.AddKey("a", 1, nil, 100)
	check("B9: new key increments size", ConfigModule.Cache.CacheSize == 1, ConfigModule.Cache.CacheSize)
	DS.AddKey("a", 2, nil, 100)
	check("B9: overwrite does not inflate size", ConfigModule.Cache.CacheSize == 1, ConfigModule.Cache.CacheSize)
	local entry = DS.GetKey("a")
	check("B9: overwrite updates value", entry ~= nil and entry.Value == 2, entry ~= nil and entry.Value)
	DS.RemoveKey("a")
	check("B9: RemoveKey decrements size", ConfigModule.Cache.CacheSize == 0 and DS.GetKey("a") == nil, ConfigModule.Cache.CacheSize)
	DS.AddKey("b", 1, nil, 100)
	DS.AddKey("c", 1, nil, 100)
	DS.ClearCache()
	check("B9: ClearCache resets size", ConfigModule.Cache.CacheSize == 0 and DS.GetKey("b") == nil, ConfigModule.Cache.CacheSize)
end

-- =====================================================================
-- B10: SaveData("All") semantics (wrapper handling, partial updates)
-- =====================================================================
reset()
do
	local cfg = defaultCfg()
	DS.SaveData(cfg, "k1", "All", { Value = 5 })
	local store = getStore("ExampleDataStore")
	check("B10: All{Value=..} stores the value, not the wrapper", store.values["k1"] == 5, store.values["k1"])
end

reset()
do
	local cfg = defaultCfg()
	local store = getStore("ExampleDataStore")
	store.values["k"] = 9
	store.metas["k"] = { m = 0 }
	DS.SaveData(cfg, "k", "All", { Metadata = { m = 2 } })
	check("B10: All{Metadata=..} keeps old value", store.values["k"] == 9, store.values["k"])
	local meta = store.metas["k"]
	check("B10: All{Metadata=..} updates metadata", type(meta) == "table" and meta.m == 2, meta ~= nil and meta.m)
end

reset()
do
	local cfg = defaultCfg()
	local store = getStore("ExampleDataStore")
	DS.SaveData(cfg, "k", "All", { Value = 1, Metadata = { m = 3 } })
	local meta = store.metas["k"]
	check("B10: All{Value,Metadata} stores both", store.values["k"] == 1 and type(meta) == "table" and meta.m == 3, { store.values["k"], meta ~= nil and meta.m })
end

reset()
do
	local cfg = defaultCfg()
	local store = getStore("ExampleDataStore")
	DS.SaveData(cfg, "k", "All", 5) -- plain (non-wrapper) value
	check("B10: All with plain value stores the value", store.values["k"] == 5, store.values["k"])
end

reset()
do
	local cfg = defaultCfg()
	local store = getStore("ExampleDataStore")
	DS.SaveData(cfg, "k", "All", { Value = false })
	check("B10: falsy Value is stored, not dropped", store.values["k"] == false, store.values["k"])
end

-- =====================================================================
-- B11: SaveData("Metadata") must not double-wrap
-- =====================================================================
reset()
do
	local cfg = defaultCfg()
	local store = getStore("ExampleDataStore")
	DS.SaveData(cfg, "k", "Metadata", { m = 1 })
	local meta = store.metas["k"]
	check("B11: metadata stored unwrapped", type(meta) == "table" and meta.m == 1 and meta[1] == nil, meta)
end

reset()
do
	local cfg = defaultCfg()
	local store = getStore("ExampleDataStore")
	DS.SaveData(cfg, "k", "Metadata", nil)
	local meta = store.metas["k"]
	check("B11: nil metadata clears to empty table", type(meta) == "table" and next(meta) == nil, meta)
end

-- =====================================================================
-- B12: writes must preserve existing user IDs (nil return clears them)
-- =====================================================================
reset()
do
	local cfg = defaultCfg()
	local store = getStore("ExampleDataStore")
	store.values["k"] = 1
	store.userIds["k"] = { 5 }
	DS.SaveData(cfg, "k", "Value", 2)
	local ids = store.userIds["k"]
	check("B12: SaveData(Value) preserves user IDs", type(ids) == "table" and ids[1] == 5, ids)
end

reset()
do
	local cfg = defaultCfg()
	local store = getStore("ExampleDataStore")
	store.values["k"] = 1
	store.metas["k"] = { m = 1 }
	store.userIds["k"] = { 5 }
	DS.SaveData(cfg, "k", "All", { Value = 2 })
	local ids = store.userIds["k"]
	local meta = store.metas["k"]
	check("B12: SaveData(All) preserves user IDs", ids ~= nil and ids[1] == 5, ids)
	check("B12: SaveData(All) preserves metadata on partial update", type(meta) == "table" and meta.m == 1, meta)
end

reset()
do
	local cfg = defaultCfg()
	local store = getStore("ExampleDataStore")
	store.values["k"] = 5
	store.metas["k"] = { m = 1 }
	store.userIds["k"] = { 7 }
	DS.RemoveData(cfg, "k", "Value")
	local ids = store.userIds["k"]
	local meta = store.metas["k"]
	check("B12: RemoveData(Value) preserves user IDs and metadata", ids ~= nil and ids[1] == 7 and type(meta) == "table" and meta.m == 1, { ids = ids, meta = meta })
end

-- =====================================================================
-- B13: retry success must return the retry's metadata
-- =====================================================================
reset()
do
	local cfg = defaultCfg()
	cfg.RetryOnFailure = true
	local store = getStore("ExampleDataStore")
	store.values["k"] = 42
	store.metas["k"] = { m = 1 }
	store.failGetLeft = 1
	local v, m = DS.ReturnData(cfg, "k", "All")
	check("B13: retry returns value and metadata", v == 42 and type(m) == "table" and m.m == 1, { v = v, m = m })
end

-- =====================================================================
-- B14: SaveData must refresh the cache when caching is enabled
-- =====================================================================
reset()
do
	local cfg = defaultCfg()
	cfg.CacheResults = true
	cfg.CacheTime = 100
	local store = getStore("ExampleDataStore")
	DS.SaveData(cfg, "k", "Value", 7)
	local entry = DS.GetKey(dataKey("ExampleDataStore", "k"))
	check("B14: SaveData writes cache entry", entry ~= nil and entry.Value == 7, entry ~= nil and entry.Value)
	local v = DS.ReturnData(cfg, "k", "Value")
	check("B14: ReturnData served from cache after SaveData", v == 7 and store.attempts.get == 0, { v = v, gets = store.attempts.get })
end

reset()
do
	local cfg = defaultCfg()
	cfg.CacheResults = true
	cfg.CacheTime = 100
	local store = getStore("ExampleDataStore")
	store.values["k"] = "stale"
	DS.ReturnData(cfg, "k", "Value") -- caches "stale"
	DS.SaveData(cfg, "k", "Value", "fresh")
	local v = DS.ReturnData(cfg, "k", "Value")
	check("B14: no stale reads after SaveData", v == "fresh" and store.attempts.get == 1, { v = v, gets = store.attempts.get })
end

-- =====================================================================
-- B15: cache must not cross Value/Metadata boundaries
-- =====================================================================
reset()
do
	local cfg = defaultCfg()
	cfg.CacheResults = true
	cfg.CacheTime = 100
	local store = getStore("ExampleDataStore")
	store.values["k"] = 42
	store.metas["k"] = { m = 1 }
	local v = DS.ReturnData(cfg, "k", "Value")
	local m = DS.ReturnData(cfg, "k", "Metadata") -- old bug: returned 42
	check("B15: Metadata read after Value read returns metadata", type(m) == "table" and m.m == 1, m)
	check("B15: Value read returns value", v == 42, v)
	local v2, m2 = DS.ReturnData(cfg, "k", "All")
	check("B15: All read from same cache entry", v2 == 42 and type(m2) == "table" and m2.m == 1, { v2 = v2, m2 = m2 })
end

-- =====================================================================
-- B17 (new): cache must be namespaced per datastore
-- =====================================================================
reset()
do
	local cfgA = defaultCfg()
	cfgA.CacheResults = true
	cfgA.CacheTime = 100
	local cfgB = { Name = "SecondStore", CacheResults = true, CacheTime = 100, RetryOnFailure = false }
	getStore("ExampleDataStore").values["k"] = "fromA"
	getStore("SecondStore").values["k"] = "fromB"
	local a = DS.ReturnData(cfgA, "k", "Value")
	local b = DS.ReturnData(cfgB, "k", "Value") -- old bug: cache collision returned "fromA"
	check("B17: same key in different datastores does not collide", a == "fromA" and b == "fromB", { a = a, b = b })
	check("B17: per-store cache entries exist", DS.GetKey(dataKey("ExampleDataStore", "k")) ~= nil and DS.GetKey(dataKey("SecondStore", "k")) ~= nil, nil)
end

reset()
do
	local cfg = defaultCfg()
	cfg.CacheResults = true
	cfg.CacheTime = 100
	local store = getStore("ExampleDataStore")
	store.values["KnownPlayer"] = "data-not-player-id"
	local id = DS.GetPlayerIdFromName("KnownPlayer")
	check("B17: player cache namespaced", id == 12345 and DS.GetKey("Players:KnownPlayer") ~= nil, id)
	local v = DS.ReturnData(cfg, "KnownPlayer", "Value")
	check("B17: data key unaffected by player cache", v == "data-not-player-id", v)
end

-- =====================================================================
-- B16 (new): CacheAutoClean must actually be read
-- =====================================================================
reset()
do
	ConfigModule.Cache.CacheAutoClean = false
	ConfigModule.Cache.MaxCacheSize = 1
	DS.AddKey("a", 1, nil, 100)
	DS.AddKey("b", 1, nil, 100)
	DS.AddKey("c", 1, nil, 100)
	check("B16: CacheAutoClean=false never cleans", ConfigModule.Cache.CacheSize == 3, ConfigModule.Cache.CacheSize)
	M.setTime(1000) -- everything is now expired
	DS.AddKey("d", 1, nil, 100)
	check("B16: expired entries still not auto-cleaned", ConfigModule.Cache.CacheSize == 4, ConfigModule.Cache.CacheSize)
end

reset()
do
	ConfigModule.Cache.CacheAutoClean = true
	ConfigModule.Cache.MaxCacheSize = 2
	DS.AddKey("a", 1, nil, 10)
	DS.AddKey("b", 1, nil, 10)
	check("B16: baseline size 2", ConfigModule.Cache.CacheSize == 2, ConfigModule.Cache.CacheSize)
	M.setTime(1000) -- a, b now expired
	DS.AddKey("c", 1, nil, 10) -- size was 2, not > 2: no clean yet
	check("B16: no clean at exactly MaxCacheSize", ConfigModule.Cache.CacheSize == 3, ConfigModule.Cache.CacheSize)
	DS.AddKey("d", 1, nil, 10) -- size 3 > 2: clean runs, drops a+b
	local c, d = DS.GetKey("c"), DS.GetKey("d")
	check("B16: expired entries cleaned on overflow", ConfigModule.Cache.CacheSize == 2 and c ~= nil and d ~= nil, ConfigModule.Cache.CacheSize)
	check("B16: cleaned entries gone", DS.GetKey("a") == nil and DS.GetKey("b") == nil, nil)
end

-- =====================================================================
-- default-store determinism (next() order must not matter)
-- =====================================================================
reset()
do
	ConfigModule.DataStores.ZetaStore = { Name = "ZetaStore", RetryOnFailure = false, CacheResults = false, CacheTime = 0 }
	ConfigModule.DataStores.AlphaStore = { Name = "AlphaStore", RetryOnFailure = false, CacheResults = false, CacheTime = 0 }
	getStore("ZetaStore").values["k"] = "fromZeta"
	getStore("AlphaStore").values["k"] = "fromAlpha"
	local v = DS.ReturnData(nil, "k", "Value")
	check("default store: alphabetically-first name wins", v == "fromAlpha", v)
	DS.SaveData(nil, "k2", "Value", "saved")
	check("default store: SaveData(nil) hits same default", getStore("AlphaStore").values["k2"] == "saved" and getStore("ZetaStore").values["k2"] == nil, nil)
end

-- =====================================================================
-- L362 (new): RemoveData("All") retry must log the retry's own error
-- =====================================================================
reset()
do
	local cfg = defaultCfg()
	cfg.RetryOnFailure = true
	ConfigModule.Error.LogToStore = true
	ConfigModule.Error.StoreLogTo = "ErrStore"
	local store = getStore("ExampleDataStore")
	store.values["k"] = 1
	store.failRemove = true
	DS.RemoveData(cfg, "k", "All")
	check("L362: retry actually ran", store.attempts.remove == 2, store.attempts.remove)
	local _, datas = collectLogEntries(getStore("ErrStore"))
	check("L362: first failure logged with its error", containsSub(datas, "simulated RemoveAsync failure #1"), datas)
	check("L362: retry failure logged with the retry's error (_err, not outer err)", containsSub(datas, "simulated RemoveAsync failure #2"), datas)
end

-- =====================================================================
-- controls: basic round-trips and cache primitives
-- =====================================================================
reset()
do
	local cfg = defaultCfg()
	local store = getStore("ExampleDataStore")
	DS.SaveData(cfg, "k", "Value", "hello")
	DS.SaveData(cfg, "k", "Metadata", { tag = "x" })
	local v, m = DS.ReturnData(cfg, "k", "All")
	check("control: value+metadata round-trip", v == "hello" and type(m) == "table" and m.tag == "x", { v = v, m = m })
	local v2 = DS.ReturnData(cfg, "k", "Value")
	check("control: value-only read", v2 == "hello", v2)
	local m2 = DS.ReturnData(cfg, "k", "Metadata")
	check("control: metadata-only read", type(m2) == "table" and m2.tag == "x", m2)
	DS.RemoveData(cfg, "k", "All")
	check("control: RemoveData(All) deletes key", store.values["k"] == nil and store.metas["k"] == nil, nil)
end

reset()
do
	local cfg = defaultCfg()
	cfg.CacheResults = true
	cfg.CacheTime = 100
	local store = getStore("ExampleDataStore")
	store.values["k"] = 1
	DS.ReturnData(cfg, "k", "Value") -- caches
	DS.RemoveData(cfg, "k", "All")
	check("control: RemoveData invalidates cache", DS.GetKey(dataKey("ExampleDataStore", "k")) == nil, DS.GetKey(dataKey("ExampleDataStore", "k")))
	check("control: RemoveData deletes from store", store.values["k"] == nil, store.values["k"])
end

reset()
do
	DS.AddKey("x", 1, nil, 100)
	local e = DS.GetKey("x")
	check("control: AddKey/GetKey round-trip", e ~= nil and e.Value == 1 and e.MetaValue == nil, e)
	DS.ValidateCache()
	check("control: ValidateCache keeps fresh entries", DS.GetKey("x") ~= nil, nil)
	M.setTime(1000)
	check("control: GetKey expires stale entries", DS.GetKey("x") == nil and ConfigModule.Cache.CacheSize == 0, ConfigModule.Cache.CacheSize)
end

reset()
do
	local id = DS.GetPlayerIdFromName("KnownPlayer")
	check("control: GetPlayerIdFromName known name", id == 12345, id)
	local missing = DS.GetPlayerIdFromName("Unknown")
	check("control: GetPlayerIdFromName unknown name -> nil", missing == nil, missing)
	check("control: unknown name logged", warnCount("GetPlayerIdFromName failed") >= 1, warnTexts())
end

reset()
do
	ConfigModule.Error.LogToStore = true
	DS.LogError("store-me", { x = 1 })
	local messages = collectLogEntries(getStore("ExampleErrorDataStore"))
	check("control: LogError writes to configured store", contains(messages, "store-me"), messages)
end

-- =====================================================================
print(string.format("\n== REGRESSION: %d passed, %d failed ==", passed, failed))
if #failures > 0 then
	print("failed checks:")
	for _, name in ipairs(failures) do
		print("  - " .. name)
	end
end
if failed > 0 and os.exit then
	os.exit(1)
end