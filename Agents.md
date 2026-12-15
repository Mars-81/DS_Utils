# Agents.md

## Repo purpose
DS_Utils: a homebrew Roblox DataStore wrapper library (Luau), distributed via Rojo.
Server-side module + config. No tests, no build config committed (sourcemap.json/rokit/selene are gitignored).

## Files
- README.md - user-facing docs for Config shape and every exported function.
- src/server/DS_Util/Config.luau - exports default Config table (DataStores, Error, Cache) + DataStoreConfig/ErrorOut types.
- src/server/DS_Util/DS_Utils.luau - the library. Exports: LogError, GetPlayerIdFromName, ReturnData,
  SaveData, RemoveData, AddKey, GetKey, RemoveKey, ClearCache, ValidateCache. Uses a local `Cache`
  table + Config.Cache.CacheSize counter. Forward-declares LogError/GetCache/SetCache/ValidateCache
  and wires them to DS_Util functions at the bottom.
- DS_Util.code-workspace - VS Code workspace file (empty settings).
- .gitignore - roblox place/lock files + sourcemap.json, rokit.toml, selene.toml.

## Tooling available in this VM
- luau CLI at /opt/pi-tools/luau-bin/luau (syntax check + runnable with mocked Roblox globals).
- No git binary in this VM (system prompt says git exists; `which git` -> not found). No network installs.

## Environment notes
- Roblox APIs used by the lib: game:GetService, DataStoreService:GetDataStore/GetAsync/UpdateAsync/
  RemoveAsync, Players:GetUserIdFromNameAsync, DateTime.now/ToIsoDate, Instance.new("DataStoreSetOptions"),
  warn, os.clock, math.max, table.clear.
- UpdateAsync transformFunction signature (Roblox docs, verified 2026-02): function(currentValue, keyInfo: DataStoreKeyInfo?) -> (newValue, userIds?, metadata?).
  VALUE FIRST, keyInfo SECOND. Returning nil userIds clears the key's existing user IDs.

## Audit (concluded)
- Bug audit completed: 18 bugs confirmed via a repro harness (15 controls pass, 0 harness
  problems). Full findings with line numbers + evidence: see NOTES.md (bug list sections).

## Fix phase (current state)
- All audit findings + 4 additional findings (CacheAutoClean unread, per-datastore cache
  namespacing, arbitrary next() default store, err/_err on RemoveData("All") retry) are
  FIXED in src/server/DS_Util/DS_Utils.luau + Config.luau; README.md updated. Changes are in
  the working tree only (no git binary in this VM) — review with `git diff`.
- Key new internals in DS_Utils.luau: resolveDataStore() (deterministic default =
  alphabetically-first datastore NAME), dataCacheKey() ("DS:"..Name..":"..key), full-pair
  cache entries, userIds/metadata preservation in every UpdateAsync callback, CacheAutoClean
  honored in AddKey, LogError dedupe-by-message + UpdateAsync-based log writes.
- tests/ds_utils_under_test.luau = copy of the FIXED DS_Utils.luau + mock prelude (controllable
  clock via __mocks.setTime; attempt-numbered mock errors). Fidelity verified by diff:
  only in-body change is the `DS_Util.__mocks = __mocks` export. Regeneration steps are in
  the header of tests/regression_tests.luau and NOTES.md.
- tests/regression_tests.luau = 72-check regression suite asserting the FIXED behavior
  (replaces the deleted audit repro harness). Run:
  cd /workspace && /opt/pi-tools/luau-bin/luau tests/regression_tests.luau  -> 72/72 pass.
- luau-analyze on src reports only the same Roblox-global/type categories as the pre-fix
  baseline (CLI cannot see Roblox types); luau-compile clean.