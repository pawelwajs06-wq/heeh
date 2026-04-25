Config = {}

Config.Debug = false

Config.RoutingBucket = {
    offset = 1000,
}

Config.PlayerPed = {
    coords = vector3(-171.7930, -1002.9616, 296.2059),
    heading = 39.49,
    scenario = 'WORLD_HUMAN_SIT_LEDGE',
    defaultModel = 'mp_m_freemode_01',
    appearanceUpdateRateLimitMs = 200,
}

Config.SwatCop = {
    coords = vector3(-168.6736, -1002.1746, 296.2059),
    heading = 113.51,
    model = 's_m_y_swat_01',
    weapon = 'weapon_carbinerifle',
}

Config.Helicopter = {
    coords = vector3(-168.2304, -996.8246, 317.4810),
    heading = 153.38,
    model = 'polmav',
    searchlight = true,
    siren = true,
}

Config.Camera = {
    waypoints = {
        { coords = vector3(-205.9452, -943.2021, 313.0765), fov = 60.0 },
        { coords = vector3(-188.1336, -975.0428, 303.0235), fov = 50.0 },
        { coords = vector3(-174.1641, -998.8011, 297.2723), fov = 40.0 },
    },
    lookAt = vector3(-171.7930, -1002.9616, 296.2059),
    segmentDurations = { 2000, 3000 },
    fadeInMs = 400,
    fadeOutMs = 600,
}

Config.WorldState = {
    timeH = 17,
    timeM = 0,
    weather = 'EXTRASUNNY',
}

Config.Streaming = {
    preStreamRadius = 60.0,
    preStreamTimeoutMs = 5000,
    modelLoadTimeoutMs = 5000,
}

Config.RealPlayer = {
    offMapCoords = vector3(0.0, 0.0, -500.0),
    invisible = true,
    frozen = true,
    invincible = true,
    noCollision = true,
}

Config.Skip = {
    kvpKey = 'lotusrp_intro_seen',
    skipKey = 22,  -- Spacebar
    fastFadeMs = 400,
}

Config.Onboarding = {
    splashMinMs = 3500,
    introMinMs = 4500,
    introMinMsWithSkip = 100,
}

Config.AntiFlood = {
    maxInvalidEventsPer5s = 10,
    confirmRateLimitMs = 2000,
}
