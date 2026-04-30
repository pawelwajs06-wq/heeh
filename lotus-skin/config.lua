Config = {}

-- Toggle dev-only commands (e.g. /test_skin). Set to false in production.
Config.Debug = false

Config.BackpackWeight = {
    [40] = 16,
    [41] = 20,
    [44] = 25,
    [45] = 23,
}

-- Per-tattoo prices, layout: Config.TattooPrices[collection][value] = price.
-- Empty table = all tattoos free. Server checks this in `lotusrp:server:buyTattoo`
-- and never trusts the client-supplied price (§8.6).
Config.TattooPrices = {}

-- Lokalizacje spawnu (fallback jeśli serwer nie zwróci listy)
Config.SpawnLocations = {
    last      = { coords = nil }, -- pobierane z bazy
    hospital  = { coords = vector4(295.0, -1446.0, 29.9, 180.0),  label = 'Szpital'       },
    mission_row = { coords = vector4(428.0, -982.0, 30.7, 90.0),  label = 'Mission Row'   },
    beach     = { coords = vector4(-1232.0, -1520.0, 4.0, 300.0), label = 'Plaża'         },
    apartment = { coords = nil }, -- pobierane z metadata
}
