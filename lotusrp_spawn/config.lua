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

-- ============================================================
-- v2 config (nowa scena — rework per 2026-04-23 spec)
-- Stare pola (Config.Location, Config.Camera itd.) pozostają aktywne
-- dopóki client.lua nie zostanie w pełni zmigrowany (Task 6+).
-- ============================================================

Config.Scene = {
    -- Eclipse Towers MP Penthouse. Alternatywy do przetestowania:
    -- 'apa_v_mp_h_01_a' (High-End 1 / Modern)
    -- 'apa_v_mp_h_08_a' (Eclipse Towers Apt 3 / High-End 8) — domyślny
    -- 'apa_v_mp_h_09_a' (High-End 9)
    ipl = 'apa_v_mp_h_08_a',

    -- Dokładne coords apartamentu Eclipse Apt 3 (potwierdzić po IPL load):
    apartmentOrigin = vector3(-774.0131, 342.0518, 196.6864),
    apartmentHeading = 0.0,
}

Config.WorldState = {
    timeH = 22,
    timeM = 0,
    weather = 'CLEAR',
}

-- Pose przy oknie lofta. Konkretne coords do dostrojenia in-game
-- (użyj vMenu albo LambdaMenu + /save, wklej tutaj).
Config.LoftPed = {
    coords = vector3(-774.9, 342.8, 196.69),
    heading = 180.0,
    scenario = 'WORLD_HUMAN_SMOKING',
    defaultModel = 'mp_m_freemode_01',
}

-- Waypoints kamery dla 7s animacji (spec §4):
-- phase, coords, rot (euler xyz), fov, duration_ms, easing_in, easing_out
-- easing: 0=linear, 1=ease in-out (smooth), zalecane 1,1 dla filmowego
Config.CameraWaypoints = {
    {
        phase = 'intro_wide',
        coords = vector3(-750.0, 340.0, 400.0),
        rot = vector3(-25.0, 0.0, 90.0),
        fov = 50.0,
        duration = 1500,
        easing_in = 1, easing_out = 1,
    },
    {
        phase = 'approach',
        coords = vector3(-770.0, 341.0, 250.0),
        rot = vector3(-10.0, 0.0, 90.0),
        fov = 45.0,
        duration = 2000,
        easing_in = 1, easing_out = 1,
    },
    {
        phase = 'enter_loft',
        coords = vector3(-773.5, 341.5, 200.0),
        rot = vector3(0.0, 0.0, 90.0),
        fov = 42.0,
        duration = 1000,
        easing_in = 1, easing_out = 1,
    },
    {
        phase = 'orbit',
        coords = vector3(-774.8, 343.2, 197.5),
        rot = vector3(0.0, 0.0, 160.0),
        fov = 42.0,
        duration = 1500,
        easing_in = 1, easing_out = 1,
    },
    {
        phase = 'settle',
        coords = vector3(-775.4, 343.5, 197.2),
        rot = vector3(-2.0, 0.0, 205.0),
        fov = 40.0,
        duration = 1000,
        easing_in = 1, easing_out = 1,
    },
}

Config.Tv = {
    model = 'prop_tv_flat_01',
    coords = vector3(-773.7, 344.0, 197.1),
    heading = 270.0,
    logoUrl = 'nui://lotusrp_spawn/html/tv.html',
    textureDict = 'lotusrp_tv_dict',
    textureName = 'lotusrp_tv_logo',
    -- Nazwa texture w modelu TV do podmiany (zweryfikuj w OpenIV
    -- jeśli nie działa — często 'Screen' lub 'tvscreen')
    targetModelTexture = 'Screen',
}

Config.CinematicV2 = {
    barHeightPercent = 8,
    fadeInMs = 800,
    fadeOutMs = 600,
    removeAtPhase = 'settle',  -- cinematic bars znikają w fazie Settle
}
