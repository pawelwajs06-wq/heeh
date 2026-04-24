Config = Config or {}
Config.RoutingBucket = Config.RoutingBucket or {
    offset = 1000,
    disableWorldPopulation = true,
}
Config.Debug = false

Config.Player = {
    invisible = true,
    noCollision = true,
    invincible = true,
    frozen = true,
    offMapCoords = vector3(0.0, 0.0, -500.0),
}

Config.PreviewPed = {
    enabled = true,

    coords = vector3(501.45, 5605.36, 797.91),
    heading = 355.01,

    emote = 'WORLD_HUMAN_BINOCULARS',

    defaultModel = 'mp_m_freemode_01',
}

-- ============================================================
-- v2 config (nowa scena — rework per 2026-04-23 spec)
-- ============================================================

Config.Scene = {
    -- Taras na dachu (Vinewood Hills), otwarta przestrzeń z leżakami
    -- i panoramą LS. Brak interioru do ładowania — world jest zawsze
    -- streamowany w tym rejonie, wystarczy pre-stream przed kamerą.
    ipl = nil,
    interiorPropSets = nil,

    -- Środek sceny — dla pre-streamingu i jako fallback origin.
    apartmentOrigin = vector3(-1031.35, 656.00, 156.44),
    apartmentHeading = 196.99,
}

Config.WorldState = {
    timeH = 22,
    timeM = 0,
    weather = 'CLEAR',
}

-- Pozycja gracza — środkowy leżak na tarasie.
Config.LoftPed = {
    coords = vector3(-1031.35, 656.00, 156.44),
    heading = 196.99,
    scenario = 'WORLD_HUMAN_SUNBATHE_BACK',
    defaultModel = 'mp_m_freemode_01',
}

-- Lounger props - lookup istniejącego leżaka w mapie + attach ped.
-- model hash ustawiany po jednorazowym /lotus_lounger w grze (devtools).
-- Gdy = 0 kod użyje fallback (spawn vanilla prop_beach_lounge_01).
Config.Loungers = {
    model = 0,
    fallbackModel = 'prop_beach_lounge_01',
    attachBone = 0,
    attachOffset = vector3(0.0, 0.0, 0.3),
    attachRotation = vector3(0.0, 0.0, 0.0),
    searchRadius = 2.5,
    streamRetryMs = 500,
}

-- Appearance presets dla NPC (mp_f_freemode_01 bikini).
-- Component IDs: 0=face, 2=hair, 3=torso, 4=legs, 6=feet, 8=undershirt, 11=torso2
Config.AppearancePresets = {
    bikini_1 = {
        components = {
            [0]  = {drawable=0,  texture=0},
            [2]  = {drawable=15, texture=0},
            [3]  = {drawable=15, texture=0},
            [4]  = {drawable=15, texture=0},
            [6]  = {drawable=35, texture=0},
            [8]  = {drawable=15, texture=0},
            [11] = {drawable=15, texture=0},
        },
    },
    bikini_2 = {
        components = {
            [0]  = {drawable=1,  texture=0},
            [2]  = {drawable=20, texture=3},
            [3]  = {drawable=14, texture=0},
            [4]  = {drawable=14, texture=0},
            [6]  = {drawable=34, texture=0},
            [8]  = {drawable=15, texture=0},
            [11] = {drawable=27, texture=0},
        },
    },
}

-- NPC na bocznych leżakach - zamiana stripperek na mp_f_freemode_01
-- (zawsze-w-pamieci, brak streaming lag przy 200 graczach).
Config.ExtraPeds = {
    {
        name = 'lewy_lezak',
        model = 'mp_f_freemode_01',
        coords = vector3(-1032.64, 655.85, 156.44),
        heading = 208.30,
        scenario = 'WORLD_HUMAN_SUNBATHE_BACK',
        preset = 'bikini_1',
    },
    {
        name = 'prawy_lezak',
        model = 'mp_f_freemode_01',
        coords = vector3(-1030.07, 655.75, 156.44),
        heading = 179.13,
        scenario = 'WORLD_HUMAN_SUNBATHE_BACK',
        preset = 'bikini_2',
    },
}

-- Waypoints kamery dla 7s animacji (spec §4):
-- phase, coords, rot (euler xyz), fov, duration_ms, easing_in, easing_out
-- easing: 0=linear, 1=ease in-out (smooth), zalecane 1,1 dla filmowego
-- Waypointy kamery dla sceny tarasowej — 4 punkty dostarczone przez
-- użytkownika (pozycja + heading, pitch i FOV oszacowane).
-- Phase easing 1,1 = cubic in-out (smooth cinematic).
-- Pitch (rot.x) oszacowany z różnicy wysokości między waypointami —
-- kamera startuje wysoko patrząc w dół, kończy horyzontalnie przy leżakach.
Config.CameraWaypoints = {
    {
        phase = 'intro_wide',
        coords = vector3(-1106.35, 555.08, 189.93),
        rot = vector3(-25.0, 0.0, 321.08),
        fov = 52.0,
        duration = 1800,
        easing_in = 1, easing_out = 1,
    },
    {
        phase = 'approach',
        coords = vector3(-1061.32, 606.16, 171.50),
        rot = vector3(-15.0, 0.0, 325.72),
        fov = 46.0,
        duration = 2200,
        easing_in = 1, easing_out = 1,
    },
    {
        phase = 'enter',
        coords = vector3(-1031.47, 627.43, 159.85),
        rot = vector3(-5.0, 0.0, 357.93),
        fov = 42.0,
        duration = 2000,
        easing_in = 1, easing_out = 1,
    },
    {
        phase = 'settle',
        coords = vector3(-1030.84, 653.25, 157.61),
        rot = vector3(-2.0, 0.0, 8.36),
        fov = 38.0,
        duration = 1000,
        easing_in = 1, easing_out = 1,
    },
}

-- TV wyłączony dla sceny tarasowej — brak ściany do postawienia go.
-- Gdy Config.Tv = nil, spawnTvWithLogo() w client.lua jest pomijane.
Config.Tv = nil

Config.CinematicV2 = {
    barHeightPercent = 8,
    fadeInMs = 800,
    fadeOutMs = 600,
    removeAtPhase = 'settle',  -- cinematic bars znikają w fazie Settle
}

-- Minimum czas w każdej fazie onboardingu (server-side gate, nie kick).
-- Jeśli client ACK przyjdzie wcześniej, server ignoruje i czeka.
Config.OnboardingTimings = {
    splashMinMs = 3500,
    sceneMinMs = 6500,
}

-- Flood detection: >N invalid events w oknie → kick jako anty-cheat.
Config.OnboardingFlood = {
    maxInvalidEventsPer5s = 10,
}

-- Pre-stream: jeden raz w startV2SpawnSequence, radius 60m.
Config.Scene.preStreamRadius = 60.0
Config.Scene.preStreamTimeoutMs = 5000
