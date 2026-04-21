GlobalState.lotusMaxSlots = GetConvarInt('sv_maxclients', 48)
local startTime = os.time()

CreateThread(function()
    while true do
        local players = GetPlayers()
        GlobalState.lotusPlayerCount = #players

        local diff = os.time() - startTime
        local h = math.floor(diff / 3600)
        local m = math.floor((diff % 3600) / 60)
        
        GlobalState.lotusUptime = h .. "h " .. m .. "m"

        Wait(10000) 
    end
end)