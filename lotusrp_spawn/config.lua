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
    model = `prop_patio_lounger1`,
    fallbackModel = 'prop_patio_lounger1',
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

-- Waypointy kamery — wartości dostarczone przez użytkownika (noclip + /lotus_cam)
-- dla sceny tarasowej. Przeczytane z kordy.txt 2026-04-24.
-- Pitch (rot.x) schodzi od -24° w wide shot do -54° w close-up nad leżakami.
Config.CameraWaypoints = {
    {
        phase = 'intro_wide',
        coords = vector3(-1162.5378, 547.8250, 230.7940),
        rot = vector3(-23.7883, 0.0, -104.3395),
        fov = 54.82,
        duration = 1800,
        easing_in = 1, easing_out = 1,
    },
    {
        phase = 'approach',
        coords = vector3(-1043.6577, 570.8030, 192.0508),
        rot = vector3(-24.7001, 0.0, -43.4598),
        fov = 52.19,
        duration = 2200,
        easing_in = 1, easing_out = 1,
    },
    {
        phase = 'enter',
        coords = vector3(-1034.2821, 639.7712, 168.4873),
        rot = vector3(-58.0520, 0.0, -37.7554),
        fov = 50.11,
        duration = 2000,
        easing_in = 1, easing_out = 1,
    },
    {
        phase = 'settle',
        coords = vector3(-1033.1732, 648.6564, 164.5668),
        rot = vector3(-54.4034, 0.0, -32.7125),
        fov = 50.00,
        duration = 1200,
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
