Config = Config or {}
Config.RoutingBucket = Config.RoutingBucket or {
    offset = 1000,
    disableWorldPopulation = true,
}
Config.Debug = Config.Debug ~= false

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
-- ============================================================

Config.Scene = {
    -- Pivot do rezydencji Michaela (Rockford Hills). Dom jest zawsze
    -- załadowany w wanilijnym GTA V — nie potrzebujemy IPL/DLC map/
    -- prop-set gimnastyki typowej dla MP apartamentów.
    ipl = nil,                -- nil/false = pomiń RequestIpl
    interiorPropSets = nil,   -- bez prop setów

    -- Parter rezydencji, okolice salonu/szklanej ściany z widokiem
    -- na basen i Vinewood. Dokładne coords do dopieszczenia przez
    -- /lotusrp_spawn_v2_save_pos po wejściu do domu.
    apartmentOrigin = vector3(-802.311, 175.9376, 72.1668),
    apartmentHeading = 180.0,
}

Config.WorldState = {
    timeH = 22,
    timeM = 0,
    weather = 'CLEAR',
}

-- Pose postaci w salonie Michaela. Stojąc przy szklanej ścianie
-- patrzącej w stronę basenu/Vinewood (heading ~180 = twarz na południe).
-- Dostrój przez /lotusrp_spawn_v2_save_pos.
Config.LoftPed = {
    coords = vector3(-803.5, 179.8, 72.17),
    heading = 180.0,
    scenario = 'WORLD_HUMAN_SMOKING',
    defaultModel = 'mp_m_freemode_01',
}

-- Waypoints kamery dla 7s animacji (spec §4):
-- phase, coords, rot (euler xyz), fov, duration_ms, easing_in, easing_out
-- easing: 0=linear, 1=ease in-out (smooth), zalecane 1,1 dla filmowego
-- Waypointy kamery dla rezydencji Michaela (Rockford Hills).
-- Start: lot drona nad dzielnicą, patrząc na willę.
-- Koniec: 3/4 za plecami postaci stojącej przy szklanej ścianie
-- — lewa 1/3 ekranu to widok na basen/Vinewood (pod panelem UI).
-- Coords do iteracyjnego dopieszczenia przez /lotusrp_spawn_v2_save_cam.
Config.CameraWaypoints = {
    {
        phase = 'intro_wide',
        coords = vector3(-810.0, 160.0, 180.0),
        rot = vector3(-45.0, 0.0, 20.0),
        fov = 55.0,
        duration = 1500,
        easing_in = 1, easing_out = 1,
    },
    {
        phase = 'approach',
        coords = vector3(-806.0, 168.0, 110.0),
        rot = vector3(-30.0, 0.0, 10.0),
        fov = 50.0,
        duration = 2000,
        easing_in = 1, easing_out = 1,
    },
    {
        phase = 'enter_loft',
        coords = vector3(-802.0, 181.0, 75.0),
        rot = vector3(-5.0, 0.0, 180.0),
        fov = 45.0,
        duration = 1000,
        easing_in = 1, easing_out = 1,
    },
    {
        phase = 'orbit',
        coords = vector3(-800.5, 179.0, 73.0),
        rot = vector3(0.0, 0.0, 220.0),
        fov = 42.0,
        duration = 1500,
        easing_in = 1, easing_out = 1,
    },
    {
        phase = 'settle',
        coords = vector3(-801.2, 177.8, 73.0),
        rot = vector3(-2.0, 0.0, 340.0),
        fov = 40.0,
        duration = 1000,
        easing_in = 1, easing_out = 1,
    },
}

Config.Tv = {
    model = 'prop_tv_flat_01',
    -- Ustawiony na ścianie w salonie Michaela, w kadrze kamery settle,
    -- po stronie która nie koliduje z panelem UI charselect po lewej.
    -- Dostrój przez /lotusrp_spawn_v2_save_pos.
    coords = vector3(-806.0, 176.3, 72.6),
    heading = 90.0,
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
