-- lotusrp_spawn server-side: routing bucket isolation per player
-- Every player joining the server is placed in a unique routing bucket so
-- that 200 concurrent players do not see each other during onboarding
-- (spawn intro → charselect → skin creator). Bucket is reset to 0 only
-- when another server script calls the MarkPlayerOnboardingComplete export.

local BUCKET_OFFSET = Config.RoutingBucket.offset or 1000

local playerInOnboarding = {}

local function debug(msg)
    if Config.Debug then
        print('[lotusrp_spawn:server] ' .. tostring(msg))
    end
end

local function bucketFor(src)
    return src + BUCKET_OFFSET
end

local function applyBucketToPlayer(src)
    local bucket = bucketFor(src)

    SetPlayerRoutingBucket(src, bucket)
    if Config.RoutingBucket.disableWorldPopulation then
        SetRoutingBucketPopulationEnabled(bucket, false)
    end
    SetRoutingBucketEntityLockdownMode(bucket, 'relaxed')

    playerInOnboarding[src] = true
    debug(('player %d -> routing bucket %d'):format(src, bucket))
end

AddEventHandler('playerJoining', function()
    applyBucketToPlayer(source)
end)

AddEventHandler('playerDropped', function()
    local src = source
    playerInOnboarding[src] = nil
    debug(('player %d dropped, state cleared'):format(src))
end)

-- Re-populate onboarding tracking on resource restart.
-- playerJoining does NOT fire for already-connected players, so we
-- detect them by their current routing bucket: anyone in bucket >=
-- BUCKET_OFFSET is still in onboarding from before the restart.
AddEventHandler('onResourceStart', function(resourceName)
    if resourceName ~= GetCurrentResourceName() then return end

    for _, idStr in ipairs(GetPlayers()) do
        local src = tonumber(idStr)
        if src then
            local currentBucket = GetPlayerRoutingBucket(src)
            if currentBucket >= BUCKET_OFFSET then
                playerInOnboarding[src] = true
                debug(('resumed onboarding tracking for player %d (bucket %d)'):format(src, currentBucket))
            end
        end
    end
end)

exports('MarkPlayerOnboardingComplete', function(src)
    src = tonumber(src)
    if not src or src < 1 then
        debug(('MarkPlayerOnboardingComplete: invalid src %s'):format(tostring(src)))
        return false
    end

    -- Idempotent: always move to bucket 0 regardless of tracking state.
    -- Tracking state may be stale (e.g., after resource restart), but the
    -- caller's intent is unambiguous: "this player is done with onboarding".
    SetPlayerRoutingBucket(src, 0)

    local wasTracked = playerInOnboarding[src] == true
    playerInOnboarding[src] = nil

    if wasTracked then
        debug(('player %d onboarding complete, moved to bucket 0'):format(src))
    else
        debug(('player %d moved to bucket 0 (was not in tracking table — stale state?)'):format(src))
    end

    return true
end)

exports('IsPlayerInOnboarding', function(src)
    src = tonumber(src)
    if not src then return false end
    return playerInOnboarding[src] == true
end)

-- ============================================================
-- Anti-teleport watchdog (per 2026-04-23 spec §13)
-- Every 5s, for each player in onboarding, verify their ped is near
-- the apartment origin. If >50m away they've either been injected by
-- a client-side teleport cheat or have glitched. Reset them.
-- ============================================================

local WATCHDOG_INTERVAL_MS = 5000
local MAX_DRIFT_M          = 50.0

local function apartmentOrigin()
    return Config.Scene and Config.Scene.apartmentOrigin
        or vector3(0.0, 0.0, 0.0)
end

CreateThread(function()
    while true do
        Wait(WATCHDOG_INTERVAL_MS)

        for src, _ in pairs(playerInOnboarding) do
            local ped = GetPlayerPed(src)
            if ped and ped ~= 0 then
                local coords = GetEntityCoords(ped)
                local origin = apartmentOrigin()
                local dist = #(coords - origin)

                if dist > MAX_DRIFT_M then
                    debug(('[watchdog] player %d drifted %.1fm from origin — resetting position'):format(src, dist))
                    SetEntityCoords(
                        ped,
                        origin.x, origin.y, origin.z,
                        false, false, false, false
                    )
                end
            end
        end
    end
end)

RegisterCommand('lotusrp_spawn_debug_complete', function(source, args)
    local target = tonumber(args[1]) or source
    if target == 0 then
        print('[lotusrp_spawn:server] debug_complete needs a player id arg or in-game source')
        return
    end
    local ok = exports.lotusrp_spawn:MarkPlayerOnboardingComplete(target)
    print(('[lotusrp_spawn:server] debug_complete for %d -> %s'):format(target, tostring(ok)))
end, true)
