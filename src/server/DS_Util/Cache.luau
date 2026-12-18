local Config = require(script.Parent.Config)
local Cache = {}
local CacheCMDs = {}

if not Config then 
    local ConfigService = game:GetService("ConfigService")
    Config = ConfigService:GetConfig("DS_Utils")
end


-- idk how much I like having a specific k value you need to enter over
-- just having like a hash table but like this kinda the easiest.
CacheCMDs.Add = function(k: number | string, v: any, t: number):boolean
    if Config.Cache.MaxSize and Cache.size() >= Config.Cache.MaxSize then
        -- remove last item
    else
        if Cache[k] then
            return false
        else
            -- add item to cache
            Cache[k] = {value = v, timestamp = os.time(), ttl = t + os.time()}
            return true
        end
    end
end

CacheCMDs.Update = function(k: number | string, v: any?, t: number?):boolean
    if Cache[k] then
        if v then
            Cache[k].value = v
        end
        if t then
            Cache[k].ttl = t + os.time()
        end
        return true
    else
        return false
    end
end

CacheCMDs.Remove = function(k: number | string):boolean
    if Cache[k] then
        Cache[k] = nil
        return true
    else
        return false
    end
end

CacheCMDs.Clear = function():boolean
    Cache = {}
    return true
end

CacheCMDs.Get = function(k: number | string):boolean
    if Cache[k] then
        if Cache[k].ttl > os.time() then
            return Cache[k].value
        else
            Cache[k] = nil
            return false
        end
    else
        return false
    end
end

CacheCMDs.Validate = function(k: number | string | "All"):boolean
    if k == "All" then
        for key, value in pairs(Cache) do
            if value.ttl <= os.time() then
                Cache[key] = nil
            end
        end
    elseif Cache[k] then
        if Cache[k].ttl <= os.time() then
            Cache[k] = nil
        end
    end
    return true
end

return CacheCMDs