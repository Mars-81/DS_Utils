local Config = {}

Config.DataStores = {
	ExampleDataStore = {
		Name = "ExampleDataStore",
		RetryOnFailure = true,
		CacheResults = false,
		CacheTime = 0,
	},
}

Config.Cache = {
	AutoClean = true,
	MaxCacheSize = 25,
	EvictLastUsed = true,
}

Config.Error = {
	PringMSG = true,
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
}

export type Datastore = {
	Name: string,
	RetryOnFailure: boolean?,
	CacheResults: boolean?,
	CacheTime: number?,
}

return Config
