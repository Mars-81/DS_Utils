# NOTES — DS_Utils bug audit

Task: "look over this repository and find the bugs in the library". Scope = audit + report
(no product code changes unless asked). Repo: homebrew Roblox DataStore wrapper (Luau, Rojo).

## Environment / tooling
- No git, no python network limits issues; `curl` works.
- Luau runtime: `/opt/pi-tools/luau-bin/luau` (no --version/--compile; can run scripts;
  `require` resolves relative paths incl. `..`; global `require`/`warn`/`game` etc. can be shadowed).
- Probe: parent-relative require works (`require("../p")` from subdir) -> harness can require
  the real source files without copying.

## Verified external facts (fetched 2026-02 via curl; docs are client-rendered, use
## create.roblox.com/_next/data/<buildId>/... JSON endpoints; buildId=1o6WqXbMwObygvbEBlSEB)
1. `DataStore:UpdateAsync(key, transformFunction)`: transform args are **(currentValue, keyInfo)**
   — value FIRST. Returns `(newValue, userIds?, metadata?)`. Source: merged DataStore/
   GlobalDataStore reference page + official guide sample `makeNameUpper(currentName, keyInfo)`.
   => The library's callback arg order is CORRECT. No arg-order bug.
2. Docs: "unless you're changing existing IDs, you should return Class.DataStoreKeyInfo:GetUserIds().
   Otherwise all existing IDs will be cleared." => library returning `nil` as 2nd return value of
   every UpdateAsync callback CLEARS the key's userIds (bug B12).
3. `os.clock`: current docs describe it as "elapsed time in seconds since an arbitrary baseline
   with sub-microsecond precision... best option for benchmarking... system clock adjustments do
   not cause time to jump". Whether it is wall-monotonic or CPU-time in Roblox is NOT explicit.
   Standard Lua os.clock = CPU time. UNRESOLVED — needs in-Studio check:
   `local t0=os.clock() task.wait(30) print(os.clock()-t0)` (~30 => wall clock, ok; ~0 => CPU time,
   then cache expiry is broken on idle servers). Affects cache TTL math (SetCache/GetKey/ValidateCache).
4. `DataStoreSetOptions` IS constructible: official GlobalDataStore doc sample uses
   `Instance.new("DataStoreSetOptions")` + `SetMetadata`. Library usage valid (dsg.html,
   offset ~265777 in fetched JSON).
5. DevForum topic 176806: UpdateAsync returns nil (not stored value) when transform returns nil.

## Bug list (DS_Utils.luau unless noted; line numbers verified by grep/sed)
- B1  L95,193,274: guard `if not DataStore or not Config.DataStores[next(...)]` rejects nil
      DataStore => documented default usage (no store arg) always errors "No DataStores configured".
- B2  L33,103,201,282: `Config.DataStores[1]` — DataStores is NAME-keyed; [1] is nil =>
      "attempt to index nil". L33 crashes LogError itself when StoreLogTo=nil.
- B3  L150,355: `Config.DataStores[DataStore or 1].RetryOnFailure` — indexing name-keyed table
      with a config-table/number => nil => crash. Every retry path crashes instead of retrying.
- B4  L131,136,141,163,168,173: `.cacheTime` lowercase typo (field is `CacheTime`) => nil =>
      AddKey falls back to `or 1` => cache TTL always 1s regardless of config.
- B5  L303: `if not next(Config.DataStores) and not DataStore then` — always false when >=1
      datastore configured => RemoveData("Value") retry is dead code.
- B6  Config.luau L21 default uses lowercase `retryOnFailure`; type L5 + README + DS_Utils
      L150/355 use `RetryOnFailure`; DS_Utils L332 reads lowercase. Casing inconsistent =>
      retry behavior depends on function + which casing user picked.
- B7  L21-27: LogError dedupe compares `LastError.Value == Data` but SetCache stores `message`
      in Value slot => repeat errors never suppressed; false suppression when new error's Data
      equals previous message string. L25 `LastError = nil` useless.
- B8  L47: `(not Success and P) or P` == `if P` => with PrintMessage=true (default) every
      SUCCESSFUL store-log also warns "DS_Util LogError failed to log error: nil".
- B9  L388 AddKey increments CacheSize unconditionally (overwrite inflates); L408-410 RemoveKey
      doesn't decrement; L413-415 ClearCache doesn't reset CacheSize => counter drifts upward,
      MaxCacheSize cleanup misfires, ValidateCache runs forever removing nothing.
- B10 L248-256 SaveData "All": (a) L250 value-only branch returns whole `Data` wrapper table
      instead of `Data.Value`; (b) L252 `Data.MetaData` typo + `not Data` always-false =>
      metadata-only update falls to else and wipes metadata to {}; (c) falsy Value (false) dropped.
- B11 L232 SaveData "Metadata": `return OldValue, nil, {Data}` wraps metadata in extra table
      ({[1]=Data}) vs All branch storing Data.Metadata directly. L230 `if Data then` => false clears.
- B12 L215,232,251,253,255,293: every UpdateAsync callback returns nil userIds => per docs this
      CLEARS existing userIds on every save/remove.
- B13 L155-157: ReturnData retry success path checks lowercase `metaData` (outer pcall result,
      always nil in failure branch) instead of retry's `MetaData` => metadata never returned on retry.
      (Currently masked by B3 crash.)
- B14 README claims SaveData caches data; cache-write lines commented out (L222,239,260) =>
      SaveData never caches => stale reads up to CacheTime after writes (also B4 makes TTL 1s).
- B15 L120-127 vs L131/136/141: cache entries keyed by bare `tostring(Key)` regardless of Type
      => "Value" entry served for "Metadata" request and vice versa (cross-type cache pollution).
- B16 (minor) L35-44: LogError appends to one key per ISO-second, table grows unbounded inside
      the value; GetAsync+SetAsync without UpdateAsync => lost updates under concurrency.
- Minor/code-quality: LogError local typed `DataStore, Key: string?` but holds DataStore
      instance (L31); `sucess` typo (L119,190,289); README documents Config shape loosely.

## Repro harness (final)
- luau CLI isolates required-module environments (_ENV per chunk) and _G is READ-ONLY —
  globals cannot be injected from the host chunk (probed; see /tmp/reqprobe). Solution:
  tests/ds_utils_under_test.luau = byte-identical `cp` of DS_Utils.luau + 175-line mock
  prelude prepended (defines game/warn/Instance/DateTime/script, shadows require to inject
  the real Config, exposes DS.__mocks = {warns, stores, getStore, config, dtSeq}).
  Fidelity verified: `tail -n +176 tests/ds_utils_under_test.luau | diff - src/.../DS_Utils.luau`
  shows ONLY the 2-line `DS_Util.__mocks = __mocks` insertion.
- tests/repro_bugs.luau — test rig (reset/check/try/describe); kind="bug" tests assert
  CORRECT documented behavior (expected to FAIL while bug exists), kind="control" must PASS.
- Run: cd /workspace && /opt/pi-tools/luau-bin/luau tests/repro_bugs.luau
- RESULT (ran, 2026-02): 18 bugs confirmed | 0 unexpected passes | 0 harness problems |
  15/15 controls ok. Mock fidelity per verified facts above; UpdateAsync transform called
  (oldValue, keyInfo); nil userIds return modeled as clearing (per docs).
- Harness gotcha found while building: default CacheTime=0 + CacheResults=true => cache entry
  TTL 0 expires instantly => cache silently dead (config footgun, minor; T14 initially hit this).

## Additional minor findings (no harness test; static)
- B13 confirmed statically: retry success path (L155-157) checks outer `metaData` (always nil
  in failure branch) instead of retry's `MetaData` => metadata lost on retry. Unreachable at
  runtime until B3 (L150 crash) is fixed.
- B16: LogError (L35-44) appends entries into ONE key per ISO-second, table grows unbounded
  inside the value; GetAsync+SetAsync without UpdateAsync => lost updates under concurrency.
- Code quality: `sucess` typo (L119,190,289); LogError local `DataStore, Key: string?` (L31)
  but DataStore holds a DataStore instance (type lie); ErrorOut type (Config.luau) missing
  CacheErrors/ErrorCacheTime fields that the code reads (L26-27); README documents Config
  shape loosely (e.g. CacheSize "do not edit").

## Fix phase (PR prep) — user authorized fixes after audit report
All audit findings + 4 additionally-reported findings are FIXED in src/ (working tree;
no git binary in this VM, so no commit/PR from here — user reviews via `git diff`).

### Changes by group
(a) Core flow: B1 nil-DataStore default fallback (resolveDataStore helper); B2 no more
    Config.DataStores[1] (LogError StoreLogTo=nil -> default store); B3 retry reads
    StoreCfg.RetryOnFailure; B5 RemoveData("Value") retry no longer dead code.
(b) Data integrity: B10 SaveData("All") wrapper handling (stores Data.Value, partial
    updates preserve the other half, plain values and falsy Value work); B11 Metadata
    stored unwrapped; B12 all UpdateAsync callbacks preserve userIds (and untouched
    metadata).
(c) Cache subsystem: B4 .cacheTime -> CacheTime; B9 CacheSize accounting (increment only
    for new keys, RemoveKey/GetKey-expiry decrement, ClearCache resets); B14 SaveData
    refreshes cache (was commented out); B15 cache stores the full (value, metadata)
    pair and reads per Type; NEW: dataCacheKey = "DS:"..Name..":"..key namespaces per
    datastore; NEW: Config.Cache.CacheAutoClean is now actually read by AddKey.
(d) Config/logging/docs: B6 Config ExampleDataStore retryOnFailure -> RetryOnFailure;
    B7 dedupe compares message (was Data); B8 no warn on successful store-log; B13 retry
    returns retry's metadata; B16/L362 LogError uses UpdateAsync (no lost updates) and the
    RemoveData("All") retry logs _err (was outer err); ErrorOut type documents
    CacheErrors/ErrorCacheTime; `sucess` typos and type lies removed; default store is
    deterministic (alphabetically-first NAME — next() order is unspecified); README updated
    (default-store wording, SaveData "All" semantics, CacheAutoClean toggle).
- User corrections applied: B10 treated as silent-wrong-data (not crash); B5 as dead code;
  B7 regrouped as log-noise+broken-dedupe; B13 as retry-path-only (masked by B3).
- os.clock semantics doubt UNCHANGED/UNRESOLVED: TTL math still uses os.clock() as before;
  only the CacheTime source was fixed. See Verified facts #3 for the in-Studio check.

### Tests (regression suite replaces the audit repro harness)
- tests/repro_bugs.luau DELETED (it asserted the BUGGY behavior; after the fix it would
  report inverted results). Its 18-confirmed-bugs evidence lives in this NOTES.md.
- tests/ds_utils_under_test.luau REGENERATED from fixed src + extended prelude:
  adds a controllable clock (local os shadow, __mocks.setTime(t)) for deterministic TTL
  tests, and attempt-numbered error strings ("...failure #N") to prove the _err fix.
  Fidelity: `M=$(grep -n '^-- BEGIN ORIGINAL' tests/ds_utils_under_test.luau | cut -d: -f1);
  tail -n +$((M+2)) tests/ds_utils_under_test.luau | diff - src/server/DS_Util/DS_Utils.luau`
  shows ONLY the 2-line `DS_Util.__mocks = __mocks` insertion (verified).
- tests/regression_tests.luau — 72 checks, each asserting the FIXED behavior, mapped to
  bug IDs (B1..B16, "new" findings, controls). Run:
  cd /workspace && /opt/pi-tools/luau-bin/luau tests/regression_tests.luau
- RESULT (ran, this session): 72 passed, 0 failed. luau-compile OK on src + test copy.
  luau-analyze: same issue categories as the pre-fix baseline (Roblox globals/types are
  invisible to the bare CLI); the rewrite REMOVED 3 categories (DataStore, DataStoreSetOptions,
  Instance unknown-type warnings).
- Note: this luau build prefixes pcall'd error() strings with "file:line: " — the L362
  checks use substring matching because of that.

## Status
- FIX PHASE COMPLETE (pending user review): src/DS_Utils.luau + Config.luau fixed, README
  updated, regression suite green 72/72. Audit phase (read-only) concluded earlier;
  repro harness deleted after fixes landed. Open doubt above (os.clock) remains for Studio.

## Installed versions
- luau CLI: /opt/pi-tools/luau-bin/luau (version unsupported flag; unknown exact build).