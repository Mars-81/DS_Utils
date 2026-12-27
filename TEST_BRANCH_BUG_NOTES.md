# `Test_Branch` Bug Audit Notes

Scope: Static analysis of all modules on `Test_Branch` (`HEAD` commit `1a44168`) in `src/server/DS_Util/` against Luau language rules, Roblox API contracts, cross-module contracts, and `README.md`.

> **Note:** The existing `NOTES.md`, `Agents.md`, and `tests/` files describe the *pre-overhaul* single-module implementation (`370ecc1`). This file documents bugs in the *current* multi-module overhaul on `Test_Branch`.
> **Environment note:** No `luau` / `luau-analyze` binary is installed in this VM, so findings are based on static inspection plus verification of Roblox Engine API docs (`create.roblox.com`).
> **Fix status (branch `fix/test-branch-bug-fixes`):**
> - **Fixed:** C1 (new shared `LoadConfig.luau`), S1–S11 (`Store.luau` + `Store.Update` now returns `keyInfo` as 3rd value), CA1–CA7 (`Cache.luau`), E1–E5 (`Error.luau`), L1–L7 (`SessionLock.luau` rewritten for cross-server DataStore metadata locking with GUID token and `Acquire`/`Renew`/`Release`/`Check` API), `Config.luau` (`PrintMSG`, `MetadataKey`), `DS_Utils.luau` (`LoadConfig`, `PlayerKeyLookup` race/typo), and `README.md` Config field names & `ConfigService` note.
> - **Left for author decision:** `DS_Utils.luau` empty stubs + `GetKey`/`SaveKey`/`RemoveKey` vs `README.md` `GetData`/`SaveData`/`RemoveData`/`ReadError`, and DataStore options pass-through in `Store.luau`.

---

## Summary Table

| Severity | Count | Key Issues |
| --- | ---: | --- |
| **Syntax / Load-time Blockers** | 5 | `Store.luau` fails to parse (`else if`, `? :` ternary, `..any` type) and is missing `return Store`, blocking `DS_Utils.luau` from loading |
| **Runtime Crashes / Wrong API Usage** | 12 | Non-existent methods (`Cache.size`, `Cache.GetAll`, `ConfigService:GetConfig`), `BatchGetAsync` on standard `DataStore`, `number < string` in `SessionLock.CheckLock`, undefined `lockKey`, missing `return` in `pcall`, broken `Store.Get` metadata/value handling, `Store.GetManyKeyData` calling `Store.Get` |
| **Logic / Data / Silent Failure Bugs** | 11 | Double-added `os.time()` TTL in `SessionLock`, `Cache.Get` returning `false` on miss, `Cache.Update` dropping `false`, truthy error strings returned on failure in `Store.luau`, `Error.Cache` key collisions, empty cache eviction branch, missing `storeName` in lock keys |
| **Config / Naming / Contract Mismatches** | 9 | `PringMSG` vs `PrintMSG`, `MaxCacheSize` vs `MaxSize` / `MaxCacheEntries`, `Store.Incrememnt` typo, `Config` fallback unreachable and inconsistent, `README.md` vs `DS_Utils.luau` export names |

---

## 1. Cross-Cutting Bug (All 5 Modules)

### C1. `ConfigService` fallback is unreachable and calls a non-existent API
- **Affected files:**
  - `src/server/DS_Util/DS_Utils.luau` (lines 1, 9–29)
  - `src/server/DS_Util/Store.luau` (lines 2, 11–27)
  - `src/server/DS_Util/Cache.luau` (lines 1, 5–8)
  - `src/server/DS_Util/Error.luau` (lines 1, 5–8)
  - `src/server/DS_Util/SessionLock.luau` (lines 1, 8–11)
- **What's wrong:**
  1. `README.md` (line 32) tells users to delete `Config.luau` to fall back to `ConfigService`. However, `require(script.Parent.Config)` throws a runtime error when `Config` does not exist — it does not return `nil` — so `if not Config then` is never reached.
  2. `ConfigService:GetConfig("DS_Utils")` does not exist in Roblox's Engine API. The real method is `ConfigService:GetConfigAsync()` (takes no name parameter, yields, and returns a `ConfigSnapshot` whose values are accessed via `:GetValue(key)`).
  3. In `Cache.luau`, `Error.luau`, and `SessionLock.luau`, the fallback never calls `:GetValue(...)` at all, so indexing `Config.Cache`, `Config.Error`, or `Config.General` on a `ConfigSnapshot` would fail.
  4. In `DS_Utils.luau` (lines 23–28) and `Store.luau` (lines 21–26), the fallback assigns `Config:GetValue("General").Retry` directly to `Config.General`, dropping `export` and `SessionLock` (as well as `Cache` and `Error`), and will crash if `Config:GetValue("General")` returns `nil`.
  5. In `DS_Utils.luau` (line 22) and `Store.luau` (line 20), `DataStores` is typed as `DataStore` (the Roblox built-in Instance class) instead of `{ [string]: Datastore }`.
  6. The local `type Datastore` declarations (`DS_Utils.luau` lines 12–18, `Store.luau` lines 14–19) use lowercase field names (`name`, `retryOnFailure`, `cacheResults`, `cacheTime`), whereas `Config.luau` and `Store.luau` line 34 (`dataStoreConfig.Name`) use PascalCase.

---

## 2. `src/server/DS_Util/Store.luau`

This module currently **cannot compile or load**.

### S1. Syntax error: `else if` without matching `end`s (lines 42, 44)
- **Code:**
  ```lua
  if type == "All" then
      return data
  else if type == "Value" then
      return data.Value
  else if type == "Meta" then
      return data.Meta
  else
      return nil, "Invalid type specified: '" .. type .. "'"
  end
  ```
- **Bug:** Luau uses `elseif`, not `else if`. Writing `else if` starts nested `if` blocks requiring two additional `end` statements. Fails to parse.

### S2. Syntax error: invalid variadic parameter type `..any` (line 74)
- **Code:** `Store.Update = function(storeName: string, key: string, transformation: (..any)->...any, returnUpdate: boolean?):(string | boolean)`
- **Bug:** Luau variadic types require three dots (`...any`), not two (`..any`). Fails to parse.

### S3. Syntax error: C-style ternary `? :` operator (lines 85, 103, 121)
- **Code:**
  - Line 85: `return returnUpdate ? data : true`
  - Line 103: `return returnUpdate ? removedValue : true`
  - Line 121: `return returnUpdate ? newValue : true`
- **Bug:** Luau does not support `? :` ternary operators. The Luau expression syntax is `if returnUpdate then data else true`. Fails to parse.

### S4. Missing `return Store` (end of file, line 145)
- **Bug:** `Store.luau` never returns the `Store` table. Calling `require(script.Parent.Store)` in `DS_Utils.luau` (line 5) will throw `Module code did not return exactly one value`.

### S5. `Store.Get` discards `DataStoreKeyInfo` and indexes `data.Value` / `data.Meta` (lines 35–48)
- **Code:**
  ```lua
  local success, data = pcall(function()
      return dataStore:GetAsync(tostring(key))
  end)
  if success then
      if type == "All" then
          return data
      else if type == "Value" then
          return data.Value
      else if type == "Meta" then
          return data.Meta
  ```
- **Bug:**
  1. `GlobalDataStore:GetAsync()` returns `(value, keyInfo: DataStoreKeyInfo?)`. Capturing only `data` throws away `keyInfo`, where Roblox stores metadata (`keyInfo:GetMetadata()`).
  2. `value` is the raw stored value, not a `{ Value = ..., Meta = ... }` wrapper. `data.Value` and `data.Meta` will either error (`attempt to index nil` for unset keys / `attempt to index number/string/boolean`) or return `nil`.
  3. Line 50 concatenates `key` directly (`'for key \'' .. key .. '\''`), which throws if `key` is `nil` (as happens when `Store.GetManyKeyData` calls `Store.Get(storeName)` at line 133).

### S6. Missing `return` inside `pcall` callbacks in `Store.Update` and `Store.Remove` (lines 80–82, 98–100)
- **Code:**
  - `Store.Update` (lines 80–82):
    ```lua
    local sucess, data = pcall(function()
        dataStore:UpdateAsync(key, transformation)
    end)
    ```
  - `Store.Remove` (lines 98–100):
    ```lua
    local success, removedValue = pcall(function()
        dataStore:RemoveAsync(key)
    end)
    ```
- **Bug:** Neither callback returns the result of the DataStore call, so `data` and `removedValue` are always `nil` on success. When `returnUpdate` is `true`, both functions always return `nil`. (By contrast, `Store.Incrememnt` at line 117 *does* include `return`.)

### S7. Missing config returns truthy string instead of `false`/`nil` + message (lines 58, 77, 95, 113, 131)
- **Code:**
  ```lua
  return "DataStore configuration not found for '", storeName, "'"
  ```
- **Bug:** Returns 3 separate values with a truthy string in slot 1, instead of `false, "DataStore configuration not found for '" .. storeName .. "'"` (or `nil, msg` in `Store.GetManyKeyData`, matching `Store.Get` line 32). Callers checking `if Store.Add(...)` / `if Store.Update(...)` / etc. treat this error as success.

### S8. `Store.Incrememnt` typo in exported function name (line 110)
- **Code:** `Store.Incrememnt = function(...)`
- **Bug:** Misspelled (`Incrememnt` instead of `Increment`).

### S9. `Store.GetManyKeyData` calls `Store.Get(storeName)` instead of `GetDataStore` (line 133)
- **Code:** `local dataStore = Store.Get(storeName)`
- **Bug:** Calls `Store.Get` with missing `key` and `type` arguments instead of `DataStoreService:GetDataStore(dataStoreConfig.Name)`. Even if `Store.Get` didn't error when concatenating `nil` `key`, it would return stored data (or `nil, err`), not a `DataStore` instance.

### S10. `Store.GetManyKeyData` calls `BatchGetAsync` on a standard `DataStore` (line 135)
- **Code:** `return dataStore:BatchGetAsync(keys)`
- **Bug:** Per Roblox's official docs (`GlobalDataStore:BatchGetAsync`), `BatchGetAsync()` is **only supported on `OrderedDataStore`**. Calling it on a standard `GlobalDataStore` or `DataStore` (returned by `DataStoreService:GetDataStore`) throws an error.

### S11. Minor: inconsistent `tostring(key)` and error string concatenation
- `Store.Update` (line 81), `Store.Remove` (line 99), and `Store.Incrememnt` (line 117) pass `key` directly without `tostring(key)`, unlike `Store.Get` (line 36) and `Store.Add` (line 62).
- `Store.Get` (line 50), `Store.Add` (line 68), and `Store.GetManyKeyData` (line 141) concatenate `data`/`err`/`results` directly without `tostring(...)`.
- Typos: `sucess` in `Store.Add` (lines 61, 65) and `Store.Update` (lines 80, 84) — consistent locally so not a runtime bug.

---

## 3. `src/server/DS_Util/Cache.luau`

### CA1. Undefined method `Cache.size()` (line 12)
- **Code:** `if Config.Cache.MaxSize and Cache.size() >= Config.Cache.MaxSize then`
- **Bug:** `Cache` is a plain empty table (`local Cache = {}`, line 2). `size` is never defined on `Cache` or `CacheCMDs`. If `Config.Cache.MaxSize` were ever set, this crashes with `attempt to call a nil value`. (Also called by `Error.luau` line 31.)

### CA2. Missing `CacheCMDs.GetAll` (expected by `Error.luau` line 18)
- **Bug:** `Error.Read("All")` calls `Cache.GetAll()`, which does not exist anywhere in `Cache.luau`.

### CA3. Wrong config field name: `Config.Cache.MaxSize` vs `Config.Cache.MaxCacheSize` (line 12)
- **Bug:** `Config.luau` line 15 defines `MaxCacheSize = 25`, not `MaxSize`. `Config.Cache.MaxSize` is always `nil`, so the max cache size check never runs.

### CA4. Full-cache branch does nothing and returns `nil` (lines 12–14)
- **Code:**
  ```lua
  if Config.Cache.MaxSize and Cache.size() >= Config.Cache.MaxSize then
      -- remove last item
  else
  ```
- **Bug:** Contains only a comment. It neither evicts an entry nor inserts the new item, and falls through returning `nil` (violating `: boolean`).

### CA5. `CacheCMDs.Add` crashes if `t` is `nil` (line 19)
- **Code:** `Cache[k] = { value = v, timestamp = os.time(), ttl = t + os.time() }`
- **Bug:** No nil guard or default for `t`; if omitted or `nil` (e.g., if `Config.Error.ErrorCacheTime` is unset), `t + os.time()` throws `attempt to perform arithmetic (add) on nil and number`.

### CA6. `CacheCMDs.Update` silently ignores falsy values (`false`) (lines 27–29)
- **Code:**
  ```lua
  if v then
      Cache[k].value = v
  end
  ```
- **Bug:** Using `if v then` prevents updating a cached entry to `false`. Should be `if v ~= nil then`.

### CA7. `CacheCMDs.Get` returns `false` on miss/expiration and has wrong return type (lines 53–64)
- **Code:** `CacheCMDs.Get = function(k: number | string): boolean` ... returns `Cache[k].value` on hit, `false` on miss/expiration.
- **Bug:**
  1. Return type `: boolean` contradicts returning `Cache[k].value` (`any`).
  2. Returning `false` on miss makes it impossible for callers to distinguish a cache miss from a legitimately cached `false` value. Returning `nil` is standard.

---

## 4. `src/server/DS_Util/Error.luau`

### E1. Calls non-existent `Cache.GetAll()` (line 18)
- **Code:**
  ```lua
  if (index == "All") then
      return Cache.GetAll()
  ```
- **Bug:** Crashes at runtime with `attempt to call a nil value`.

### E2. Calls non-existent `Cache.size()` (line 31)
- **Code:** `Cache.Add(Cache.size() + 1, msg, Config.Error.ErrorCacheTime)`
- **Bug:** Crashes at runtime with `attempt to call a nil value`.

### E3. Flawed error indexing and shared cache namespace (line 31)
- **Bug:**
  1. Even if `Cache.size()` existed, using `size() + 1` as the key breaks after any entry expires or is removed: if key `1` expires while key `2` still exists, `size()` returns `1`, so `size() + 1` produces `2`, colliding with the existing key `2` — `Cache.Add` returns `false` and **silently drops the new error**.
  2. `Error.luau` writes numeric keys directly into the same shared `Cache` table used by `SessionLock` and data caching. This risks key collisions and would mix non-error entries into `Error.Read("All")`.
  3. `Config.Error.MaxCacheSize` (line 25 of `Config.luau`) is never enforced.

### E4. `Error.Log` reads misspelled `Config.Error.PringMSG` (line 11)
- **Bug:** Matches the typo in `Config.luau` line 20, but contradicts `README.md` line 77 (`PrintMSG`). Users configuring `PrintMSG` per the README will see no output.

### E5. `Error.Read` return value/type mismatch on miss (lines 16–20)
- **Code:** `Error.Read = function(index: number | "All"):(string | {string})` ... `return Cache.Get(index)`
- **Bug:** On a cache miss, `Cache.Get(index)` returns `false`, which does not match `string | {string}`.

---

## 5. `src/server/DS_Util/SessionLock.luau`

### L1. Double-added `os.time()` causes locks to expire ~56+ years in the future (lines 16–17)
- **Code:**
  ```lua
  local lockTime = os.time() + Config.General.SessionLock.LockTime
  Cache.Add(LockName .. key, storeName .. key, lockTime)
  ```
- **Bug:** `lockTime` is already an absolute Unix timestamp (`os.time() + 30`). `Cache.Add` (line 19 of `Cache.luau`) expects a *relative duration* `t` and computes `ttl = t + os.time()`. Passing `lockTime` sets `ttl = 2 * os.time() + 30`, so the cache entry effectively never expires.

### L2. Runtime crash in `Lock.CheckLock`: compares number `<` string (lines 17, 30–32)
- **Code:**
  - `GenerateLock` line 17 stores `storeName .. key` (a **string**) as the cached value.
  - `CheckLock` line 30–32 reads it back and runs: `if os.time() < lockValue then`
- **Bug:** `os.time()` is a number and `lockValue` is a string. Whenever a lock exists, `CheckLock` crashes with `attempt to compare number < string`.

### L3. Undefined variable `lockKey` in `Lock.CheckLock` (line 35)
- **Code:** `Cache.Remove(lockKey)`
- **Bug:** `lockKey` is never declared anywhere in `SessionLock.luau` (it is `nil`). It should be `LockName .. key`. Leaving it as `lockKey` fails to remove the expired lock.

### L4. Unreachable dead code in `Lock.CheckLock` (line 40)
- **Code:**
  ```lua
  if os.time() < lockValue then
      return true
  else
      Cache.Remove(lockKey)
      return false
  end
  Cache.Validate(key) -- unreachable
  ```
- **Bug:** Both branches unconditionally return before line 40. Even if reached, it passes `key` instead of `LockName .. key`.

### L5. Cache key collisions (`LockName .. key`)
- **Bug:**
  1. `storeName` is omitted from the cache key in `GenerateLock` (line 17), `RemoveLock` (line 23), and `CheckLock` (line 30), so the same `key` in two different DataStores collides on the same lock entry.
  2. In Roblox Studio playtests, `game.JobId` is `""` (empty string), making `LockName .. key` equal to raw `key` — colliding directly with non-lock entries in the shared `Cache`.

### L6. Locks are strictly local to one server
- **Bug:** `GenerateLock` and `RemoveLock` only touch the in-memory `Cache` table and never read/write a DataStore or MemoryStore, so locks cannot prevent two different servers from modifying the same key concurrently. (Already noted in author comment on line 24.)

### L7. `GenerateLock` ignores `Cache.Add` return value (line 17)
- **Bug:** If `Cache.Add` returns `false` (key already locked or cache full), `GenerateLock` still returns `{ LockName, lockTime }` as if it acquired the lock.

---

## 6. `src/server/DS_Util/Config.luau` & `README.md` Mismatches

| Field / Name | `Config.luau` / Code | `README.md` | Impact |
| --- | --- | --- | --- |
| Error print toggle | `PringMSG` (`Config.luau:20`, `Error.luau:11`) | `PrintMSG` (`README.md:77`) | Typo; README-documented config silently does nothing |
| Cache max entries | `MaxCacheSize` (`Config.luau:15`), reads `MaxSize` (`Cache.luau:12`) | `MaxSize` (`README.md:50`) | Limit is never enforced |
| Error cache max entries | `MaxCacheSize` (`Config.luau:25`) | `MaxCacheEntries` (`README.md:82`) | Unused by `Error.luau` |
| Retry flag | `RetryOnFailure` (`Config.luau:6`), `retryOnFailure` (fallback types) | `Retry` (`README.md:39`) | Inconsistent naming |
| Cache behavior flags | `AutoClean` (`Config.luau:14`), `EvictLastUsed` (`Config.luau:16`) | `AutoClean`, `EvictLastUsed` | Never read by any module |
| Exported API names | `GetKey`, `SaveKey`, `RemoveKey` (`DS_Utils.luau:47–51`) | `GetData`, `SaveData`, `RemoveData`, `ReadError` (`README.md:5–22`) | Public API mismatch (`ReadError` missing from `DS_Utils.luau`) |

---

## 7. `src/server/DS_Util/DS_Utils.luau`

- **Lines 1–5:** Fails to load because `Store.luau` has syntax errors and no `return Store`.
- **Lines 9–29:** Unreachable `ConfigService` fallback (see C1).
- **Lines 31–45 (`PlayerKeyLookup`):**
  - Unused local function (never called or exported).
  - Lines 32–33: `if game.Players:FindFirstChild(Name) then return game.Players[Name].UserId` has a minor race condition if the player leaves between `FindFirstChild` and indexing `game.Players[Name]` (better to store `local player = Players:FindFirstChild(Name)`).
  - Line 36: `sucess` typo (consistent locally).
- **Lines 47–57:** `GetKey`, `SaveKey`, `RemoveKey`, `GetManyKeyData`, `IncrementKey`, and `GetLog` are empty stubs (`function() end`). Not bugs in logic yet, just unimplemented; `ReadError` is missing.
