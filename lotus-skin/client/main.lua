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

    TriggerEvent('lotusrp:client:doSpawn', data.locationId)
    -- Tell charselect that identity flow is complete
    TriggerServerEvent('lotusrp:server:identityFlowComplete')
end)

-- =====================================================================
-- Spawn execution
-- =====================================================================
AddEventHandler('lotusrp:client:doSpawn', function(locationId)
    local loc = Config.SpawnLocations[locationId]

    if locationId == 'last' then
        TriggerEvent('qb-spawn:client:setupSpawns', 'lastLocation')
        return
    end

    if loc and loc.coords then
        local c = loc.coords
        SetEntityCoords(cache.ped, c.x, c.y, c.z, false, false, false, false)
        SetEntityHeading(cache.ped, c.w or 0.0)
        DoScreenFadeIn(500)
        lib.notify({ type = 'success', description = locale('spawn.respawned', loc.label or locationId) })
    else
        -- Fallback
        local fb = Config.SpawnLocations.mission_row
        if fb and fb.coords then
            local c = fb.coords
            SetEntityCoords(cache.ped, c.x, c.y, c.z, false, false, false, false)
            SetEntityHeading(cache.ped, c.w or 0.0)
            DoScreenFadeIn(500)
        end
    end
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
