-- =====================================================================
-- lotusrp_skin / client/main.lua
-- Guide: cache.ped, lib.callback, event naming lotusrp:client/server:*
-- =====================================================================

-- =====================================================================
-- Identity / Role / Spawn flow
-- Triggered by lotusrp_charselect when isNew = true
-- §4.2: block local TriggerEvent abuse — only server can start this
-- =====================================================================
local identityState = {
    roleDone     = false,
    identityDone = false,
    spawnDone    = false,
}

RegisterNetEvent('lotusrp:client:startIdentityFlow', function()
    -- §4.2: only server (invokingResource == nil on networked events)
    local invoker = GetInvokingResource()
    print(('[lotus-skin] startIdentityFlow received (invoker=%s)'):format(tostring(invoker)))
    if invoker then return end

    identityState.roleDone     = false
    identityState.identityDone = false
    identityState.spawnDone    = false

    print('[lotus-skin] sending NUI ShowRoleSelect + setting focus')
    SendNUIMessage({ action = 'ShowRoleSelect', state = true })
    SetNuiFocus(true, true)
end)

-- Role chosen in NUI
RegisterNUICallback('SelectRole', function(data, cb)
    -- §10.4: server confirms via lib.callback
    local ok = lib.callback.await('lotusrp:server:saveRole', false, data.role)
    if ok then
        identityState.roleDone = true
        lib.notify({ type = 'success', description = locale('identity.role_selected', data.role) })
        SendNUIMessage({ action = 'ShowIdentityCreate', state = true })
    else
        lib.notify({ type = 'error', description = locale('errors.invalid_role') })
    end
    cb({ ok = ok })
end)

-- Identity form submitted
RegisterNUICallback('SaveIdentity', function(data, cb)
    local ok = lib.callback.await('lotusrp:server:saveIdentity', false,
        data.firstname, data.lastname, data.dob, data.gender, data.height, data.weight)
    if ok then
        identityState.identityDone = true
        SendNUIMessage({ action = 'ShowCharacterCustom', state = true })
    else
        lib.notify({ type = 'error', description = locale('identity.invalid_data') })
    end
    cb({ ok = ok })
end)

-- Character custom confirmed — opens skin creator
RegisterNUICallback('ConfirmCharacterCustom', function(data, cb)
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'ShowCharacterCustom', state = false })
    cb({ ok = true })

    Wait(300)

    -- Skin creator (blokujące, zwraca true gdy gracz kliknął "Zatwierdź postać")
    local pd     = exports.qbx_core:GetPlayerData()
    local gender = (pd and pd.charinfo and pd.charinfo.gender == 1) and 'female' or 'male'
    OpenSkinCreator(gender)

    -- Po save skinu — spawn select
    local locations = lib.callback.await('lotusrp:server:getSpawnLocations', false)
    SendNUIMessage({ action = 'ShowSpawnSelect', state = true, locations = locations })
    SetNuiFocus(true, true)
end)

-- Spawn location selected
RegisterNUICallback('SelectSpawn', function(data, cb)
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'ShowSpawnSelect', state = false })
    identityState.spawnDone = true
    cb({ ok = true })

    -- Bucket reset MUST happen before doSpawn — otherwise the player teleports
    -- while still in the isolated intro bucket and the world (collisions,
    -- ipls, props) isn't streamed there → falling through the map.
    -- Server fires identityFlowComplete handler which calls SetPlayerRoutingBucket(src, 0).
    TriggerServerEvent('lotusrp:server:identityFlowComplete')
    Wait(250)  -- give the server a tick to process and the client to receive bucket change

    TriggerEvent('lotusrp:client:doSpawn', data.locationId)
end)

-- =====================================================================
-- Spawn execution — full pattern: fade out, reset entity flags from intro,
-- request collision + scene load, teleport, wait for ground, fade in.
-- Without this the player falls through the map because the world isn't
-- streamed yet at the new coords.
-- =====================================================================
AddEventHandler('lotusrp:client:doSpawn', function(locationId)
    if locationId == 'last' then
        TriggerEvent('qb-spawn:client:setupSpawns', 'lastLocation')
        return
    end

    local loc    = Config.SpawnLocations[locationId]
    local target = (loc and loc.coords) or (Config.SpawnLocations.mission_row and Config.SpawnLocations.mission_row.coords)
    if not target then return end

    DoScreenFadeOut(500)
    while not IsScreenFadedOut() do Wait(0) end

    local ped = cache.ped

    -- Clear leftover state from intro flow / skin creator preview
    FreezeEntityPosition(ped, false)
    SetEntityInvincible(ped, false)
    SetEntityVisible(ped, true, false)
    SetEntityCollision(ped, true, true)
    SetPlayerControl(PlayerId(), true, 0)

    -- Pre-stream the area so collisions are loaded before teleport
    RequestCollisionAtCoord(target.x, target.y, target.z)
    NewLoadSceneStart(target.x, target.y, target.z, 0.0, 0.0, 0.0, 50.0, 0)

    SetEntityCoords(ped, target.x, target.y, target.z, false, false, false, true)
    SetEntityHeading(ped, target.w or 0.0)

    -- Wait up to 5s for collision to load around the player
    local deadline = GetGameTimer() + 5000
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() < deadline do
        Wait(50)
    end
    NewLoadSceneStop()

    -- Place on ground (defensive — if the configured z is slightly off)
    local ground, gz = GetGroundZFor_3dCoord(target.x, target.y, target.z + 5.0, false)
    if ground then
        SetEntityCoords(ped, target.x, target.y, gz, false, false, false, true)
    end

    DoScreenFadeIn(500)
    lib.notify({ type = 'success', description = locale('spawn.respawned', (loc and loc.label) or locationId) })
end)

-- =====================================================================
-- Debug command (dev only, gated by Config.Debug)
-- §3.7: lib.addCommand for consistency; restricted to admins in prod
-- =====================================================================
if Config.Debug then
    lib.addCommand('test_skin', {
        help       = 'Test skin menu',
        restricted = false,
    }, function()
        OpenSkinCreator('male')
    end)
end
