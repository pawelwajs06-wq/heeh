Config = Config or {}
Config.RoutingBucket = Config.RoutingBucket or {
    offset = 1000,
    disableWorldPopulation = true,
}
Config.Debug = Config.Debug ~= false

Config.Location = {
    focusPoint = vector3(501.45, 5605.36, 797.91),

    playerSpawn = vector3(501.45, 5605.36, 797.91),

    playerHeading = 355.01,

    worldTime = 19,

    worldWeather = 'EXTRASUNNY',
}

Config.Camera = {
    startRadius = 22.0,
    endRadius = 14.0,

    height = 3.5,

    startAngle = 0.0,
    rotationSpeed = 0.35,

    zoomCycleSeconds = 40.0,

    fov = 50.0,

    lookOffset = vector3(0.0, 0.0, 0.5),
}

Config.Cinematic = {
    barHeightPercent = 8,
    fadeInMs = 800,
    fadeOutMs = 500,

    introDurationMs = 6000,
}

Config.Player = {
    invisible = true,
    noCollision = true,
    invincible = true,
    frozen = true,
}

Config.PreviewPed = {
    enabled = true,

    coords = vector3(501.45, 5605.36, 797.91),
    heading = 355.01,

    emote = 'WORLD_HUMAN_BINOCULARS',

    defaultModel = 'mp_m_freemode_01',
}

Config.Debug = true
