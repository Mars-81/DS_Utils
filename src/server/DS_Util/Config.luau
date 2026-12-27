local Config = {}

Config.DataStores = {
	ExampleDataStore = {
		Name = "ExampleDataStore",
		RetryOnFailure = true,
		CacheResults = false,
		CacheTime = 0,
		LockKey = false,
	},
}

Config.Cache = {
	AutoClean = true,
	MaxCacheSize = 25,
	EvictLastUsed = true,
}

Config.Error = {
	PrintMSG = true,
	LogToStore = false,
	StoreLogTo = "ExampleErrorDataStore",
	CacheErrors = true,
	ErrorCacheTime = 30,
	MaxCacheSize = 25,
}

Config.General = {
	export = {
		Add = false,
		Update = false,
		Remove = false,
		Clear = false,
		Get = false,
		Validate = false,
		ReadError = false,
	},
	Retry = {
		Attempts = 3,
		MinDelay = 2,
		MaxDelay = 10,
	},
	SessionLock = {
		LockTime = 30, -- amount of time the lock will be active for in seconds before it is nullified unless renewed
		MetadataKey = "_dsLock", -- reserved metadata key used for cross-server session locks
	},
}

export type Datastore = {
	Name: string,
	RetryOnFailure: boolean?,
	CacheResults: boolean?,
	CacheTime: number?,
	LockKey: boolean?,
}

return Config
