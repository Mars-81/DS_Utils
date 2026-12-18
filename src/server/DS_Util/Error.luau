local Config = require(script.Parent.Config)
local Cache = require(script.Parent.Cache)
local Error = {}

if not Config then 
    local ConfigService = game:GetService("ConfigService")
    Config = ConfigService:GetConfig("DS_Utils")
end

Error.Log = function(msg: string)
    if Config.Error.PringMSG then
        print(msg)
    end
end

Error.Read = function(index: number | "All"):(string | {string})
    if (index == "All") then
        return Cache.GetAll()
    elseif typeof(index) == "number" then
        return Cache.Get(index)
    else
        warn("Invalid index type. Must be a number or 'All'.") 
        return "Invalid index type. Must be a number or 'All'."
    end
end

Error.Cache = function(msg: string)
    if not Config.Error.CacheErrors then
        return
    end
    Cache.Add(Cache.size() + 1, msg, Config.Error.ErrorCacheTime)
end

return Error