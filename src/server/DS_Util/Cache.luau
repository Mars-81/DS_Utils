local Config = require(script.Parent.Config)
local Cache = {}
local CacheCMDs = {}

CacheCMDs.Add = function(k: number | string, v: any, t: number)  {
    if Cache.size() == Config.Cache.MaxCacheSize then
        if Config.Cache.EvictLastUsed then
            local oldestKey = nil
            local oldestTime = os.time()
            for key, value in pairs(Cache) do
                if value.t0 < oldestTime then
                    oldestKey = key
                    oldestTime = value.t0
                end
            end
            if oldestKey then
                Cache[oldestKey] = nil
                Config.Cache.CacheSize -= 1
            end
        else
            return false -- Cache is full and eviction is disabled
        end
    end
    if not Cache[k] then
        Cache[k] = {v, t0 = os.time(), t1 = t}
        Config.Cache.CacheSize += 1
        return true
    else
        return false
    end
}

CacheCMDs.Update = function(k: number | string, v: any?, t: number?) {
    if Cache[k] then
        if v then
            Cache[k][0] = v
        end
        if t then
            Cache[k][2] = t
        end
        return true
    else 
        return false
    end
}

CacheCMDs.Remove = function(k: number | string) {
    if Cache[k] then
        Cache[k] = nil
        Config.Cache.CacheSize -= 1
        return true
    else 
        return false
    end
}

CacheCMDs.Clear = function() {
    Cache = {}
    return true
}

CacheCMDs.Get = function(k: number | string) {
    if Cache[k] then
        return Cache[k]
    else 
        return nil
    end
}

CacheCMDs.Validate = function(k: number | string | "All") {

}

return CacheCMDs