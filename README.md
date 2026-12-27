# DS_Utils
A solution to the complexity of the Roblox DataStore, this wrapper exists to make the DataStore experience easier.

included:
- GetData(Key, Type ("All", "Value", "Metadata"))
	- returns a keys specified data
- SaveData(Key, Type ("All", "Value", "Metadata"))
	- saves specified data to a key
- RemoveData(Key, Type ("All", "Value", "Metadata"))
	- removes specified key, value data, or metadata
- GetManyKeyData({Keys}, Type ("All", "Value", "Metadata"))
	- takes in an array of keys and returns an array of specified data: 
	- all: {{key, all, value, metadata},...}
	- Value: {{Key, value},...}
	- Metadata: {{Key, metadata},...}
- IncrementKey(Key, delta)
	- increments a numarical keys value by the delta
- GetLog(\[index\])
	- gets the indexed error log, if no index is provided it returns the entire error cache
		- individual: {key, data, error, DS}
		- cache: {{key, data, error, DS},...}
- ReadError(\[index\] | "All")
	- If passed through you can extract the errors out of the Error cache

you can open up functions from inside the wrapper to expand functionality like giving more direct cache access and more.

## rojo
Rojo was used to help create this package, if you want to use rojo check out [Rojo](https://github.com/rojo-rbx/rojo) or [the Rojo documentation](https://rojo.space/docs)

# Documentation
## Config
The config serves to tell the wrapper how to run, you can optionally have your config in the ConfigService / Experience config if preferable. Simply delete the Config.luau script and `LoadConfig.luau` will fetch the global snapshot via `ConfigService:GetConfigAsync()` and read the keys `DataStores`, `Cache`, `Error`, and `General`.
### Data Store
The config requires you have atleast one DataStore setup in a "DataStores" table, the default format is provided in the default config and below:
~~~
DataStores {
	Name {
		Name: string,
		RetryOnFailure: boolean?, -- enables retry on failure
		CacheResults: boolean?,
		CacheTime: number?,
		LockKey: boolean?,
	},
}
~~~
### Cache
The cache serves to reduce the amount of DataStore lookups and writes. It can also be optional exposed along with the main functions for more direct control. The following is how the cache will look in the config, 
~~~
Cache {
	AutoClean: boolean?,
	MaxCacheSize: number?, -- I would make this your server size or a little higher
	EvictLastUsed: boolean? -- when full
}
~~~
### General
This is where settings that dont belong elsewhere go, read through it to make sure it is to your liking.
~~~
General {
	export { -- exports below cache functions
		Add = boolean?,
		Update = boolean?,
		Remove = boolean?,
		Clear = boolean?,
		Get = boolean?,
		Validate = boolean?,
		ReadError = boolean?
	},
	Retry {
		Attempts: number?, -- default = 1
		MinDelay: number?, -- default = 1 (seconds)
		MaxDelay: number?
	},
	SessionLock {
		LockTime: number?, -- default = 30 (seconds)
		MetadataKey: string? -- default = "_dsLock"
	},
}
~~~
### Error Handling
This along with a DataStore is the only required sections of the config and it handles how DS_Utils deals with errors.
~~~
Error {
	PrintMSG: boolean?,
	LogToStore: boolean?, -- default off, should not be used in prod
	StoreLogTo: string?, -- if none is set but LogToStore is true, it will fail
	CacheErrors: boolean?,
	ErrorCacheTime: number?,
	MaxCacheSize: number?, -- should be small
}
~~~

# Usage
Use this however you'd like, although I'd appreciate attribution.