-- lotusrp_spawn server-side: routing bucket isolation per player
-- Every player joining the server is placed in a unique routing bucket so
-- that 200 concurrent players do not see each other during onboarding
-- (spawn intro → charselect → skin creator). Bucket is reset to 0 only
-- when another server script calls the MarkPlayerOnboardingComplete export.

local BUCKET_OFFSET = (Config.RoutingBucket and Config.RoutingBucket.offset) or 1000

local playerInOnboarding = {}

local function debug(msg)
    if Config.Debug then
        print('[lotusrp_spawn:server] ' .. tostring(msg))
    end
end

local function bucketFor(src)
    return src + BUCKET_OFFSET
end

AddEventHandler('playerJoining', function()
    local src = source
    local bucket = bucketFor(src)

    SetPlayerRoutingBucket(src, bucket)
    SetRoutingBucketPopulationEnabled(bucket, false)
    SetRoutingBucketEntityLockdownMode(bucket, 'relaxed')

    playerInOnboarding[src] = true
    debug(('player %d -> routing bucket %d'):format(src, bucket))
end)

AddEventHandler('playerDropped', function()
    local src = source
    playerInOnboarding[src] = nil
    debug(('player %d dropped, state cleared'):format(src))
end)

exports('MarkPlayerOnboardingComplete', function(src)
    if not src or not playerInOnboarding[src] then
        debug(('MarkPlayerOnboardingComplete called for %s but not in onboarding'):format(tostring(src)))
        return false
    end

    SetPlayerRoutingBucket(src, 0)
    playerInOnboarding[src] = nil
    debug(('player %d onboarding complete, moved to bucket 0'):format(src))
    return true
end)

exports('IsPlayerInOnboarding', function(src)
    return playerInOnboarding[src] == true
end)
