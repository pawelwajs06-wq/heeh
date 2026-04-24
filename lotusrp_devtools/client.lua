-- lotusrp_devtools: standalone coord / camera / interior capture commands.
-- Zero zależności — działa obok qbx_core, lotusrp_spawn nie musi być włączony.
-- Wszystkie komendy drukują wynik do F8 i serverlogu.

local function out(label, line)
    local full = ('[lotusrp_devtools %s] %s'):format(label, line)
    print(full)
    TriggerEvent('chat:addMessage', {
        color = { 255, 64, 88 },
        multiline = true,
        args = { 'devtools', line }
    })
end

-- Pozycja gracza (postać na nogach). Użyj gdy chcesz zapisać gdzie stoi
-- ped — np. pozycja startowa postaci przy oknie albo miejsce gdzie
-- postawimy prop TV.
RegisterCommand('lotus_pos', function()
    local ped = PlayerPedId()
    local c = GetEntityCoords(ped)
    local h = GetEntityHeading(ped)
    out('pos', ('vector3(%.4f, %.4f, %.4f), heading %.2f'):format(c.x, c.y, c.z, h))
end, false)

-- Pozycja/rotacja/FOV kamery gameplay. Działa w noclipie — celujesz
-- myszką w kadr, odpalasz komendę, masz linijkę gotową do wklejenia
-- jako waypoint kamery.
RegisterCommand('lotus_cam', function()
    local c = GetGameplayCamCoord()
    local r = GetGameplayCamRot(2)
    local fov = GetGameplayCamFov()
    out('cam', ('coords = vector3(%.4f, %.4f, %.4f), rot = vector3(%.4f, %.4f, %.4f), fov = %.2f'):format(
        c.x, c.y, c.z, r.x, r.y, r.z, fov
    ))
end, false)

-- Interior ID dla miejsca gdzie stoi ped. Pomaga zidentyfikować w
-- którym MP apartamencie jesteś (każdy ma unikalny numer).
RegisterCommand('lotus_int', function()
    local ped = PlayerPedId()
    local c = GetEntityCoords(ped)
    local fromEntity = GetInteriorFromEntity(ped)
    local atCoords = GetInteriorAtCoords(c.x, c.y, c.z)
    out('int', ('pos = vector3(%.4f, %.4f, %.4f), heading %.2f, interiorFromEntity=%d, interiorAtCoords=%d'):format(
        c.x, c.y, c.z, GetEntityHeading(ped), fromEntity, atCoords
    ))
end, false)

-- Skanuje prop'y w promieniu 3m i drukuje ich modele/coords. Użyj żeby
-- zidentyfikować wbudowany TV na ścianie apartamentu (stań 1-2m od niego
-- i odpal — wyświetli model name do AddReplaceTexture).
RegisterCommand('lotus_scan', function()
    local ped = PlayerPedId()
    local myCoords = GetEntityCoords(ped)
    local radius = 3.0

    local handle, object = FindFirstObject()
    local success = true
    local count = 0
    repeat
        if DoesEntityExist(object) then
            local c = GetEntityCoords(object)
            local dist = #(c - myCoords)
            if dist <= radius then
                local model = GetEntityModel(object)
                out('scan', ('model=%d (hash), coords=(%.2f, %.2f, %.2f), dist=%.2fm'):format(
                    model, c.x, c.y, c.z, dist
                ))
                count = count + 1
            end
        end
        success, object = FindNextObject(handle)
    until not success
    EndFindObject(handle)
    out('scan', ('done — found %d object(s) within %.1fm'):format(count, radius))
end, false)

print('[lotusrp_devtools] loaded — commands: /lotus_pos /lotus_cam /lotus_int /lotus_scan')
