-- config file for the DS_Util module, if unusued a default config will be used

export type DataStoreConfig = {
    Name: string,
    RetryOnFailure: boolean?,
    CacheResults: boolean?,
    CacheTime: number? -- seconds
}
type ErrorOut = {
    PrintMessage: boolean?, -- if true it will print the error message to output console
    LogToStore: boolean?, -- if true it will log errors to a datastore
    StoreLogTo: string?, -- will default to the default datastore (alphabetically-first name) if LogToStore is true
    KeyToStore: string?, -- if this is nil or false it will find or create an "ErrorLog" Key and then store a new value entry under a DateTime.now() name
    CacheErrors: boolean?, -- if true, logged errors are cached (for ErrorCacheTime) and identical errors are not re-logged while cached
    ErrorCacheTime: number?, -- seconds an error stays cached for deduping (defaults to 30)
}?

local Config = {
    DataStores = {
        -- if a datastore isnt specified in a function, the default datastore is used: with
        -- several configured that is the alphabetically-first name (Lua table order is
        -- unspecified), so pass an explicit config or keep a single datastore when it matters --
        ExampleDataStore = {
            Name = "ExampleDataStore",
            RetryOnFailure = true,
            CacheResults = false,
            CacheTime = 0,
        },
    },
    Error = {
        PrintMessage = true,
        LogToStore = false,
        StoreLogTo = "ExampleErrorDataStore", -- to help with not throttling other datastores, I recomend using a dedicated datastore or not logging errors in a datastore
        CacheErrors = true,
        ErrorCacheTime = 30, -- seconds
    },
    Cache = {
        CacheAutoClean = true, -- if true, the cache is cleaned when it exceeds MaxCacheSize
        MaxCacheSize = 50, -- max number of entries in cache, do keep in mind if you have large CacheTimes then it cant clean it if you create alot of them

        CacheSize = 0, -- do not edit, used for tracking current cache size 
    }
}

return Config 