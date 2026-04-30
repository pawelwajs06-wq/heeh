# FiveM Script Writing Guide — lotusrp

**Audience:** Claude Code (me), when authoring or editing Lua in any `lotusrp_*` resource.
**Stack assumed:** qbx_core + ox_lib + oxmysql, Lua 5.4, fxv2_oal.
**Purpose:** make every script I write secure, performant, and idiomatic by default.

This is a working reference. Read § 1 every time. Read deeper sections before touching code in their domain.

---

## § 1. Quick Reference (Cheatsheet)

### 1.1 Server-vs-client decision

> **Default to server.** Move to client only when the work is purely visual, per-frame, or input-routing.

| Concern                                    | Side       | Why                                                 |
| ------------------------------------------ | ---------- | --------------------------------------------------- |
| Money, inventory, jobs, permissions, bans  | **Server** | Client can't be trusted with state of record.       |
| Position checks for action validity        | **Server** | Use `GetEntityCoords(GetPlayerPed(source))`.        |
| Database, file I/O, remote APIs            | **Server** | Client has no business reaching these.              |
| Routing buckets, dimensions                | **Server** | Authoritative.                                      |
| Markers, draws, HUD, cameras, NUI plumbing | **Client** | Pure visuals — can't be done server-side.           |
| Keybinds, command parsing                  | **Client** | Input lives where the keyboard is.                  |
| Distance / proximity gating                | **Client** | But the *result* (action) is re-validated server.   |
| Sounds, particles, animations              | **Client** | Visual.                                             |

The pattern is: **client detects intent → server validates → server commits → server replicates back.**

### 1.2 ox_lib vs FiveM native lookup

| Don't write                                   | Write                                          | Notes                                    |
| --------------------------------------------- | ---------------------------------------------- | ---------------------------------------- |
| `PlayerPedId()`                               | `cache.ped`                                    | Free, auto-updated on respawn.           |
| `GetVehiclePedIsIn(PlayerPedId(), false)`     | `cache.vehicle`                                | Auto-updates on enter/exit.              |
| `GetPedInVehicleSeat(...)`                    | `cache.seat`                                   |                                          |
| `GetSelectedPedWeapon(PlayerPedId())`         | `cache.weapon`                                 |                                          |
| `GetPlayerServerId(PlayerId())` (client)      | `cache.serverId`                               |                                          |
| `GetCurrentResourceName()`                    | `cache.resource`                               | Both sides.                              |
| TriggerServerEvent + response event pair      | `lib.callback` / `lib.callback.await`          | One round-trip, with timeout + types.    |
| Per-frame distance loops to N coords          | `lib.points.new`                               | Internal grid, scales to thousands.      |
| Polygon-in-poly math                          | `lib.zones.poly` / `.box` / `.sphere`          | Built-in shape detection.                |
| Hardcoded English strings                     | `locale('key', ...)` + `locales/*.json`        | Free i18n, variable substitution.        |
| `print(...)` for security/audit events        | `lib.logger(source, event, message, ...tags)`  | Goes to Datadog/Loki/Fivemanage.         |
| `RegisterCommand` + `RegisterKeyMapping`      | `lib.addCommand` / `lib.addKeybind`            | Built-in restricted/help/params.         |
| `GetDistanceBetweenCoords(...)`               | `#(a - b)`                                     | Lua vector op. ~10× faster.              |
| `Wait(0)` polling for input                   | `RegisterCommand('+x', ...)` + key mapping     | Zero CPU at rest.                        |
| `MySQL.Async.fetchAll('... \'..id..\'')`      | `MySQL.query.await('... ?', { id })`           | Parameterized; injection-proof.          |
| `string.format` for SQL                       | `?` placeholder                                | Always.                                  |

### 1.3 Wait() picker

| Wait     | Calls/sec | Use                                                            |
| -------- | --------- | -------------------------------------------------------------- |
| `0`      | ~60       | Per-frame natives only (`*ThisFrame*`, draws, disable controls). |
| `5–10`   | 100–200   | Speed/control read while actively in vehicle.                  |
| `100`    | 10        | Active gameplay polling (must feel responsive).                |
| `250–500`| 2–4       | Proximity scans, zone checks, status updates.                  |
| `1000`   | 1         | Health/HUD refresh, passive checks.                            |
| `5000+`  | <1        | Sync, cleanup, watchdogs.                                      |

**Default to the longest Wait that still feels right.** Halving the rate halves the CPU.

### 1.4 Resmon thresholds (per resource, F8 → `resmon 1`)

| ms      | Verdict                            |
| ------- | ---------------------------------- |
| 0.00–0.10 | Excellent.                       |
| 0.10–0.30 | Fine.                            |
| 0.30–0.50 | Investigate.                     |
| 0.50–1.00 | Optimize before merging.         |
| 1.00+   | Block. Something is wrong.         |

Total of all resources should stay **under 8ms** for stable 60 FPS.

---

## § 2. Server-First Mindset

### Rule 0 — never trust the client

The client process is hostile. Any value sent from client → server (event args, NUI message fields, state bag writes for player state) was potentially crafted by a cheat. Validate or reject.

### Mandatory server-side checks before any state mutation

1. **Identity** — does `source` correspond to a logged-in qbx_core player? `exports.qbx_core:GetPlayer(source)` returns nil if not.
2. **Authority** — does this player have permission for this action? (job, grade, ace, admin)
3. **Position** — is the player physically near the thing they're acting on? `#(GetEntityCoords(GetPlayerPed(source)) - targetCoords) < tolerance`.
4. **State** — is the prerequisite world state actually true? (e.g., quest active, item owned, vehicle exists)
5. **Bounds** — are numeric inputs within sane min/max? Item count ≤ stack size, money delta ≤ realistic, etc.

### Canonical insecure → secure example

**Insecure:**

```lua
-- server.lua — gives whatever the client asks for
RegisterNetEvent('shop:buy', function(itemName, count, price)
    local player = exports.qbx_core:GetPlayer(source)
    player.Functions.RemoveMoney('cash', price)
    player.Functions.AddItem(itemName, count)
end)
```

A cheater calls `TriggerServerEvent('shop:buy', 'lockpick', 999, 0)` and gets 999 free lockpicks.

**Secure:**

```lua
-- shared/config.lua
Config.Shops = {
    ammunation_paleto = {
        coords = vector3(-330.24, 6083.88, 31.45),
        radius = 3.0,
        items = {
            lockpick = { price = 35, max = 5 },
            pistol_ammo = { price = 2, max = 60 },
        },
    },
}

-- server.lua
local cooldowns = {}

RegisterNetEvent('lotusrp:server:shopBuy', function(shopId, itemName, count)
    local src = source

    -- 1. cooldown
    local now = GetGameTimer()
    if cooldowns[src] and now - cooldowns[src] < 250 then return end
    cooldowns[src] = now

    -- 2. shop exists
    local shop = Config.Shops[shopId]
    if not shop then return end

    -- 3. item exists in this shop
    local entry = shop.items[itemName]
    if not entry then return end

    -- 4. count is sane
    count = tonumber(count)
    if not count or count < 1 or count > entry.max then return end

    -- 5. player exists
    local player = exports.qbx_core:GetPlayer(src)
    if not player then return end

    -- 6. position
    local ped = GetPlayerPed(src)
    if #(GetEntityCoords(ped) - shop.coords) > shop.radius + 1.0 then
        lib.logger(src, 'shop_distance_fail', 'player tried to buy out of range', shopId)
        return
    end

    -- 7. money — server-derived price, not client-supplied
    local price = entry.price * count
    if not player.Functions.RemoveMoney('cash', price, 'shop:' .. shopId) then return end

    player.Functions.AddItem(itemName, count)
end)
```

Note what the client cannot influence: the price, the radius, the per-item cap, the cooldown, or the shop's existence.

---

## § 3. ox_lib vs FiveM Natives — When to Use Which

### 3.1 `cache.*` over PlayerPedId & friends

The `cache` table is auto-populated via state-bag-change handlers. Reads are O(1) and always current — no native call.

**Client cache keys:** `cache.ped`, `cache.vehicle` (or `false` if on foot), `cache.seat`, `cache.weapon`, `cache.mount` (RedM), `cache.playerId`, `cache.serverId`.
**Shared:** `cache.resource`, `cache.game`.

```lua
-- Subscribe to changes (e.g., react when entering a vehicle)
lib.onCache('vehicle', function(newVehicle, oldVehicle)
    if newVehicle then
        -- entered a vehicle
    else
        -- exited
    end
end)
```

**Don't** call `PlayerPedId()` in tight loops — it's not free, and respawn invalidates stale ids. Always read `cache.ped`.

### 3.2 `lib.callback` over hand-rolled request/response

**Don't:**

```lua
-- client
TriggerServerEvent('shop:requestStock', shopId)
RegisterNetEvent('shop:stockResponse', function(stock)
    -- now what? what if it never fires?
end)
```

**Do:**

```lua
-- server
lib.callback.register('lotusrp:server:getShopStock', function(source, shopId)
    -- validate source/shopId, then:
    return Config.Shops[shopId] and Config.Shops[shopId].items
end)

-- client
local stock = lib.callback.await('lotusrp:server:getShopStock', false, shopId)
if stock then
    -- use it
end
```

`lib.callback.await` yields the coroutine until the response arrives — or the optional throttle (`delay` arg) blocks repeated calls. The `false` second arg disables throttling.

For server → client (rare, e.g., asking the owner of a vehicle for state):

```lua
-- client
lib.callback.register('lotusrp:client:getVehicleDamage', function()
    if not cache.vehicle then return nil end
    return GetVehicleEngineHealth(cache.vehicle)
end)

-- server
local hp = lib.callback.await('lotusrp:client:getVehicleDamage', targetSource)
```

### 3.3 `lib.points` over distance loops

When you have N fixed coordinates that need "is the player near?" gating:

**Don't:**

```lua
CreateThread(function()
    while true do
        Wait(0)
        local coords = GetEntityCoords(PlayerPedId())
        for _, m in ipairs(Config.Markers) do
            if #(coords - m.coords) < 2.0 then DrawMarker(...) end
        end
    end
end)
```

**Do:**

```lua
for _, m in ipairs(Config.Markers) do
    lib.points.new({
        coords = m.coords,
        distance = 30.0,
        onEnter = function(self) self.show = true end,
        onExit  = function(self) self.show = false end,
        nearby  = function(self) DrawMarker(...) end,  -- only ticks while inside
    })
end
```

Internally `lib.points` runs one 300 ms scan pass over a spatial grid and only ticks the `nearby` callback for points the player is actually inside. Goes from "60 fps × N markers" to "near-zero unless you're standing next to one."

### 3.4 `lib.zones` over polygon math

For arbitrary 3D shapes (interiors, gang turfs):

```lua
local zone = lib.zones.poly({
    points = {
        vector3(100.0, 200.0, 30.0),
        vector3(110.0, 200.0, 30.0),
        vector3(110.0, 210.0, 30.0),
        vector3(100.0, 210.0, 30.0),
    },
    thickness = 4.0,
    onEnter = function() end,
    onExit  = function() end,
    inside  = function() end,
    debug   = false,
})
-- zone:remove() to clean up
```

Variants: `lib.zones.box`, `lib.zones.sphere`. Cheaper than poly for axis-aligned/spherical cases.

### 3.5 `lib.locale` over hardcoded strings

Even if the project is single-language today, threading every string through `locale()` makes future translation a no-op and centralizes copy.

```
resource/
  locales/
    en.json
    pl.json
  fxmanifest.lua  -- shared_scripts: '@ox_lib/init.lua', 'shared/init.lua'
```

```lua
-- shared/init.lua
lib.locale()  -- loads locales/<convar>.json with en.json fallback
```

```json
// locales/en.json
{
    "shop": {
        "out_of_range": "You're too far from the shop.",
        "bought":       "You bought %sx %s for $%s."
    }
}
```

```lua
TriggerClientEvent('ox_lib:notify', src, {
    description = locale('shop.bought', count, itemName, price),
    type = 'success',
})
```

### 3.6 `lib.logger` over `print`

`print` goes to stdout and is lost. `lib.logger` ships structured events to Datadog / Loki / Fivemanage with tags. Use it for **every** security-relevant action and unexpected condition.

```lua
lib.logger(source, 'money_transfer',
    ('player %s sent $%d to %s'):format(citizenid, amount, targetCid),
    'amount:' .. amount, 'from:' .. citizenid, 'to:' .. targetCid)
```

Convars: `ox:logger` (`datadog`/`loki`/`fivemanage`) plus per-service auth keys.

### 3.7 `lib.addCommand` / `lib.addKeybind`

```lua
lib.addCommand('teleport', {
    help = 'Teleport to a player',
    params = {
        { name = 'target', type = 'playerId', help = 'Server ID' },
    },
    restricted = 'group.admin',  -- ace permission, free
}, function(source, args)
    -- args.target is already validated as a playerId
end)
```

The `restricted` field uses ace permissions — set in `server.cfg` once, hardcode never.

### 3.8 When to stay native

- **`*ThisFrame*` natives** (DisableControlAction, DrawMarker, DrawText3D) — must run every frame; no wrapper helps.
- **One-off setup** that runs once (RequestModel, SetEntityCoords, etc.) — wrappers add no value.
- **Hot loops where the wrapper adds a function call you can't afford.** Rare. Profile before deciding.

---

## § 4. Events: The Security & Sanity Rules

### 4.1 Pick the right registration

| Function                  | Use for                                                                 |
| ------------------------- | ----------------------------------------------------------------------- |
| `AddEventHandler`         | Same-context only (server→server *or* client→client). Not networked.    |
| `RegisterNetEvent`        | Cross-context (client↔server). Networked. Default to *paranoid* checks. |

### 4.2 Source-side check pattern

A `RegisterNetEvent` on the client can be triggered from:

- **Server** — intended.
- **Same client** (other resources via `TriggerEvent`) — usually intended, sometimes not.
- **Other clients** — never directly, but `GetInvokingResource()` distinguishes.

```lua
-- client.lua — server-only event
RegisterNetEvent('lotusrp:client:onSpawnAuthorized', function(payload)
    if GetInvokingResource() then return end  -- block local TriggerEvent abuse
    -- handle
end)
```

On the **server**, when an event is intended to be fired by a teammate resource (server-only) but you registered it as a NetEvent for cross-server convenience, gate `source`:

```lua
-- server.lua — server-only event (don't expose to clients)
RegisterNetEvent('lotusrp:server:internalRecount', function(payload)
    if source ~= 0 and source ~= 65535 then return end  -- 65535 = server-originated
    -- handle
end)
```

But the better answer is to **not** `RegisterNetEvent` server-internal events at all — use `AddEventHandler` if it never crosses the wire.

### 4.3 Naming convention (project-wide)

```
{resource}:{client|server}:{verbInPastTense}
```

- `lotusrp:server:shopBuy` — client → server: "buy this thing"
- `lotusrp:client:onShopReceipt` — server → client: "shop sent you a receipt"
- Past tense for handlers (handler describes the *cause*, not the effect)

**Don't** name the *effect* in the event (`drawNotification`); name the *cause* (`onShopReceipt`). Multiple handlers can react to the same cause — keep it neutral.

### 4.4 Events vs exports vs callbacks — decision matrix

| Need                                       | Use            | Why                                          |
| ------------------------------------------ | -------------- | -------------------------------------------- |
| Cross-resource, same-side, no return value | `AddEventHandler` | Fire-and-forget, multiple subscribers. |
| Cross-resource, same-side, *with* return   | `exports`      | Direct call, return value, type-checked.     |
| Cross-resource, cross-network              | `RegisterNetEvent` | Required — no other option for the wire. |
| Request-response across the network        | `lib.callback` | Built-in correlation, timeout, types.        |
| Same-resource, same-file logic             | Plain function | No event/export overhead.                    |

> **Rule of thumb:** if you don't need fan-out (multiple subscribers), use an export, not an event.

### 4.5 Rate-limiting / cooldown pattern

Apply to any event that mutates state on the server.

```lua
-- shared utility
local cooldowns = {}

local function checkCooldown(src, key, ms)
    local now = GetGameTimer()
    local k = src .. ':' .. key
    if cooldowns[k] and now - cooldowns[k] < ms then return false end
    cooldowns[k] = now
    return true
end

AddEventHandler('playerDropped', function()
    local src = source
    for k in pairs(cooldowns) do
        if k:sub(1, #tostring(src) + 1) == src .. ':' then
            cooldowns[k] = nil
        end
    end
end)

-- usage
RegisterNetEvent('lotusrp:server:useItem', function(itemName)
    if not checkCooldown(source, 'useItem', 500) then return end
    -- ...
end)
```

For high-traffic events (per-frame inputs leaking server-side), make the cooldown the *first* line; reject before any other work.

### 4.6 Don't ping-pong

```lua
-- BAD: 4 round-trips for one logical operation
TriggerServerEvent('shop:openRequested', shopId)
-- server fires shop:stockSent
-- client renders
-- player picks
TriggerServerEvent('shop:itemSelected', itemId)
-- server fires shop:purchaseConfirmed
-- client closes
```

Use one callback for the open, one event for the buy:

```lua
local stock = lib.callback.await('lotusrp:server:openShop', false, shopId)
-- show UI, get user pick
TriggerServerEvent('lotusrp:server:shopBuy', shopId, picked.id, picked.count)
```

---

## § 5. Optimization (Threads, Waits, Loops)

### 5.1 The execution model

`CreateThread(fn)` doesn't make an OS thread — it makes a **Lua coroutine**. All scripts on the server share one CPU thread, and on the client share another. Coroutines yield via `Wait(ms)`, and the scheduler resumes them at-or-after that delay.

**Consequences:**

- An infinite loop without `Wait` **freezes the entire script runtime** (server crash on the server side).
- Sleeping for 0 ms = "yield this frame, resume next frame" ≈ 60×/sec on client, ≈ 20×/sec on server (tickrate-dependent).
- Two threads doing 0.5 ms of work each at Wait(0) on client = 60 ms/sec = 6% of frame budget.

### 5.2 The frame budget

At 60 FPS, the client has **16.6 ms per frame** for *everything* — engine, network sync, all scripts, rendering. Resmon's "per-resource" number is your slice of that. Keep it under 0.5 ms while idle, under 2 ms while active.

### 5.3 Filter / draw split (the canonical optimization)

When you need both proximity gating and per-frame drawing:

```lua
-- BAD: 0.4+ ms idle, scales with N markers
CreateThread(function()
    while true do
        Wait(0)
        local me = GetEntityCoords(cache.ped)
        for _, m in ipairs(Config.Markers) do
            if #(me - m.coords) < 50.0 then
                DrawMarker(...)
            end
        end
    end
end)
```

```lua
-- GOOD: 0.05 ms idle. Filter runs 2×/sec, draw runs 60×/sec but only over filtered set.
local nearby = {}

CreateThread(function()
    while true do
        Wait(500)
        local me = GetEntityCoords(cache.ped)
        local out = {}
        for _, m in ipairs(Config.Markers) do
            if #(me - m.coords) < 50.0 then out[#out+1] = m end
        end
        nearby = out
    end
end)

CreateThread(function()
    while true do
        Wait(0)
        if #nearby == 0 then Wait(500) end  -- back off when nothing to draw
        for i = 1, #nearby do DrawMarker(...) end
    end
end)
```

Even better: skip the whole pattern, use `lib.points` (§ 3.3).

### 5.4 Event-driven > polling for input

```lua
-- BAD: 10 ticks/sec just to maybe respond to a key
CreateThread(function()
    while true do
        Wait(100)
        if IsControlJustPressed(0, 38) then OpenMenu() end
    end
end)
```

```lua
-- GOOD: zero CPU until pressed
lib.addKeybind({
    name = 'lotusrp_openmenu',
    description = 'Open the lotusrp menu',
    defaultKey = 'E',
    onPressed = function() OpenMenu() end,
})
```

### 5.5 Cache native results in locals

Inside a hot loop, **read once, reuse**:

```lua
-- inside a per-frame thread
local me     = cache.ped
local coords = GetEntityCoords(me)
local health = GetEntityHealth(me)
-- ...use 'coords' / 'health' multiple times below
```

### 5.6 Vector math over distance natives

```lua
-- BAD
GetDistanceBetweenCoords(ax, ay, az, bx, by, bz, true)
-- GOOD (Lua native vector op, no native call)
#(a - b)
```

For squared distance (when comparing against a constant — skip the sqrt):

```lua
local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
local sq = dx*dx + dy*dy + dz*dz
if sq < 25.0 then  -- 5.0² — equivalent to #(a-b) < 5.0
```

### 5.7 Multi-thread architecture by frequency

Split a feature into threads of **different Wait** values:

| Thread     | Wait     | Job                                |
| ---------- | -------- | ---------------------------------- |
| Render     | 0        | Markers, HUD, DrawText3D.          |
| Input      | —        | (event-driven via keybinds)        |
| Active     | 50–200   | Vehicle telemetry, aim assist.     |
| Passive    | 250–500  | Proximity, zone changes.           |
| Status     | 1000     | Hunger/thirst/health refresh.      |
| Background | 5000+    | Sync to server, cleanup, watchdogs.|

Don't lump everything into a single Wait(0) loop "for simplicity" — you pay 60×/sec for the slowest thing in there.

### 5.8 Profiling

`profiler record 500` (F8 console) → `profiler view` opens a Chrome DevTools flame graph. Use it before optimizing to find the actual hot spot, not the suspected one.

---

## § 6. State Bags vs Events vs Callbacks

### 6.1 Decision matrix

| Need                                   | Use         | Example                         |
| -------------------------------------- | ----------- | ------------------------------- |
| Persistent shared fact about a player  | State bag   | `isDead`, `currentJob`, `cuffed`|
| Persistent shared fact about an entity | State bag   | `vehicle.engineDamaged`         |
| One-time "this happened" notification  | Event       | "play this sound now"           |
| "I need an answer right now"           | Callback    | "what's my balance?"            |
| Streamed numeric update (HP bar etc.)  | State bag   | Auto-replicates on change.      |

### 6.2 Access patterns

```lua
-- Player state (server writes; client reads on owner)
Player(source).state:set('cuffed', true, true)  -- replicated

-- Entity state (server or owning client)
Entity(vehicleNetId).state:set('engineDamaged', true, true)

-- Global state (server only)
GlobalState.economyMultiplier = 1.25

-- Reading (any side)
local cuffed = Player(source).state.cuffed
local mult   = GlobalState.economyMultiplier
```

### 6.3 Write-permission table

| State    | Writable by                         | Notes                                        |
| -------- | ----------------------------------- | -------------------------------------------- |
| Global   | Server only                         | All clients can read.                        |
| Player   | That player + server                | **Don't trust player-written values**.       |
| Entity   | Owning player + server              | Owner changes when entities move hosts.      |

### 6.4 The flattened-key trick

Nested writes don't replicate. **Flatten with `:` separator.**

```lua
-- BAD: doesn't replicate
Entity(net).state.damage.engine = 0.5

-- GOOD
Entity(net).state:set('damage:engine', 0.5, true)
```

### 6.5 Pitfalls

- **Don't store large blobs.** State payloads replicate to every client around the entity. A 5 KB write × 32 nearby players = 160 KB networked per change. Use latent events or an explicit RPC for big payloads.
- **Don't write at 60 Hz.** State changes serialize and network — high-frequency writes thrash. Throttle to ≤ 5 Hz for anything streaming.
- **Don't trust player-written state for security.** Mirror the value to a server-side table for the canonical version.

### 6.6 Change handlers

```lua
AddStateBagChangeHandler('cuffed', nil, function(bagName, key, value, _reserved, replicated)
    local entity = GetEntityFromStateBagName(bagName)
    if entity == 0 then return end
    -- react
end)
```

The 2nd arg is a bag-name filter; pass `nil` to match all bags. For per-player handlers, filter on `'player:' .. serverId`.

---

## § 7. oxmysql Patterns

### 7.1 Pick the smallest tool

| Method                | Returns                                   | Use when                                |
| --------------------- | ----------------------------------------- | --------------------------------------- |
| `MySQL.query`         | array of rows                             | SELECT returning ≥0 rows.               |
| `MySQL.single`        | first row or nil                          | SELECT returning ≤1 row (LIMIT 1).      |
| `MySQL.scalar`        | first column of first row                 | `SELECT COUNT(*)`, single-value lookup. |
| `MySQL.insert`        | inserted ID                               | INSERT.                                 |
| `MySQL.update`        | affected rows                             | UPDATE/DELETE.                          |
| `MySQL.prepare`       | per-row results for many parameter sets   | Hot bulk loops only.                    |
| `MySQL.transaction`   | success boolean                           | Multi-statement atomicity.              |

Each has `.await` (sync, returns), and the bare form (callback, fire-and-forget).

### 7.2 Always parameterize

```lua
-- BAD — SQL injection
MySQL.query("SELECT * FROM characters WHERE citizenid = '" .. cid .. "'")

-- GOOD — positional placeholder
MySQL.query.await('SELECT * FROM characters WHERE citizenid = ?', { cid })

-- GOOD — named placeholder (better readability)
MySQL.query.await('SELECT * FROM characters WHERE citizenid = :cid', { cid = cid })
```

There is **no scenario** where you should be string-concatenating into SQL. Even if the value is "definitely a number" — pass it as a parameter.

### 7.3 Sync inside callbacks, async fire-and-forget

When the result is required for the rest of a callback, use `.await`:

```lua
lib.callback.register('lotusrp:server:getCharBalance', function(source)
    local player = exports.qbx_core:GetPlayer(source)
    if not player then return 0 end
    return MySQL.scalar.await('SELECT money FROM characters WHERE citizenid = ?', {
        player.PlayerData.citizenid,
    }) or 0
end)
```

When you don't care about the result and don't need to block:

```lua
MySQL.update('UPDATE log_actions SET seen = 1 WHERE id = ?', { id })
```

### 7.4 Transactions for atomic multi-write

```lua
local ok = MySQL.transaction.await({
    { 'UPDATE characters SET money = money - ? WHERE citizenid = ?', { amount, fromCid } },
    { 'UPDATE characters SET money = money + ? WHERE citizenid = ?', { amount, toCid } },
    { 'INSERT INTO money_transfers (from_cid, to_cid, amount) VALUES (?, ?, ?)', { fromCid, toCid, amount } },
})
if not ok then
    lib.logger(source, 'transfer_failed', 'transaction rolled back', 'from:' .. fromCid, 'to:' .. toCid)
end
```

If any statement fails, all are rolled back. Use this for any operation where partial completion is worse than total failure (money transfers, item swaps, job changes with side effects).

### 7.5 `prepare` for hot loops

When inserting/updating many rows in a loop:

```lua
-- one connection round-trip per call instead of plan+exec each time
MySQL.prepare.await('INSERT INTO playtime_log (citizenid, minutes) VALUES (?, ?)', {
    { cidA, 1 },
    { cidB, 1 },
    -- ...
})
```

Don't reach for `prepare` for one-off inserts — `MySQL.insert` is fine and clearer.

### 7.6 Connection pool sanity

In `server.cfg`, set `mysql_connection_string` with a sensible pool size:

```
set mysql_connection_string "mysql://user:pass@host/db?charset=utf8mb4&MinimumPoolSize=5&MaximumPoolSize=100"
```

Pool exhaustion under burst load = stalls. Default 100 max is usually fine; lower it if the DB host is the bottleneck.

---

## § 8. Anti-Cheat & Hardening

### 8.1 The multi-layer model

No single technique is sufficient. Layer:

1. **Server-side validation** (§ 2) — the foundation. Without this, nothing else matters.
2. **Rate limiting** (§ 4.5) — kills event spam exploits.
3. **Position/state sanity** — physical impossibility checks.
4. **Behavior heuristics** — over-time stats: kill streaks, money/hour, item gain rate.
5. **Audit logging** (`lib.logger`) — so a forensic review can find what happened.
6. **Server convars** (§ 8.4) — built-in CitizenFX hardening.
7. **Commercial AC** (FiveGuard, Badger, etc.) — file/memory scanning. Out of scope for script code, but layered.

### 8.2 Common exploit vectors and defenses

| Vector                                            | Defense                                                              |
| ------------------------------------------------- | -------------------------------------------------------------------- |
| Spoofed `TriggerServerEvent('giveItem', x, 999)`  | Validate every arg server-side; never trust client deltas (§ 2).     |
| Replayed events (recorded then re-fired)          | Per-source per-event cooldowns (§ 4.5); idempotency keys.            |
| Tampered NUI messages                             | Re-validate on server; never act on client's claimed authority.      |
| Forced control of foreign entities                | `sv_filterRequestControl 2` in server.cfg.                           |
| Position teleport / vehicle warp                  | Server-side max-velocity sanity check + log; `sv_disableClientReplays`. |
| State-bag stuffing on player state                | Mirror to server-side table; ignore player-written critical fields.  |
| Spamming a chat / interact event for DoS          | Rate limit + log + auto-kick on N-strikes.                           |
| Inflated client-claimed weapon damage             | Server doesn't apply damage from client claims; only from natives or whitelisted weapon → damage maps. |

### 8.3 Per-source rate limit + auto-kick template

```lua
local strikes = {}

local function strike(src, reason)
    strikes[src] = (strikes[src] or 0) + 1
    lib.logger(src, 'strike', reason, 'count:' .. strikes[src])
    if strikes[src] >= 5 then
        DropPlayer(src, 'Suspicious activity. If you think this is wrong, contact staff.')
    end
end

AddEventHandler('playerDropped', function() strikes[source] = nil end)

-- usage in any sensitive event
RegisterNetEvent('lotusrp:server:openInventory', function()
    if not checkCooldown(source, 'openInv', 250) then
        strike(source, 'inventory open spam')
        return
    end
    -- ...
end)
```

### 8.4 Server convars worth setting (FXServer 8450+)

```cfg
# in server.cfg
sv_filterRequestControl 2                    # block REQUEST_CONTROL_EVENT routing
sv_pure_verify_client_settings true          # validate client config against server policy
sv_disableClientReplays true                 # disables Rockstar Editor (cuts cheat surface)
sv_kickplayers_cnl_timeout_sec 30            # kick unresponsive clients
sv_authMaxVariance 1
sv_authMinTrust 4
sv_scriptHookAllowed 0                       # ALWAYS 0
```

### 8.5 Position sanity check (anti-teleport)

```lua
local lastPos = {}

CreateThread(function()
    while true do
        Wait(1000)
        for _, src in ipairs(GetPlayers()) do
            src = tonumber(src)
            local ped = GetPlayerPed(src)
            if ped ~= 0 then
                local now = GetEntityCoords(ped)
                local prev = lastPos[src]
                if prev then
                    local d = #(now - prev)
                    -- in 1 sec, max ~95 m/s in fastest vehicle. Anything >150 is fishy.
                    if d > 150.0 then
                        lib.logger(src, 'tp_suspicion',
                            ('moved %.1fm in 1s'):format(d),
                            'from:' .. tostring(prev),
                            'to:' .. tostring(now))
                    end
                end
                lastPos[src] = now
            end
        end
    end
end)

AddEventHandler('playerDropped', function() lastPos[source] = nil end)
```

This is a *signal*, not a verdict — false positives during legitimate teleports (loading-screen warp, admin TP, fall-through-map respawn). Pair with whitelist for known TP causes.

### 8.6 Money & items: never trust client deltas

The client may *display* a balance for UX, but the server is the only place balances change. The client never sends `newBalance`; it sends an *intent* (`buyItem(shopId, itemId, count)`), and the server derives the delta from authoritative config.

Same for items: the only valid client-originated inventory event is "I want to use/move/drop item X with quantity Y" — the server checks the player actually has X with quantity Y before allowing.

---

## § 9. qbx_core Integration Patterns

### 9.1 Player object — server side

```lua
local player = exports.qbx_core:GetPlayer(source)
if not player then return end  -- not loaded yet

-- common reads
local cid    = player.PlayerData.citizenid
local job    = player.PlayerData.job.name
local grade  = player.PlayerData.job.grade.level
local cash   = player.PlayerData.money.cash
local bank   = player.PlayerData.money.bank

-- common writes (these are functions, not field assignments)
player.Functions.AddMoney('cash', 100, 'reason')
player.Functions.RemoveMoney('cash', 50, 'reason')
player.Functions.SetJob('police', 2)
```

### 9.2 Lookups

```lua
exports.qbx_core:GetPlayer(source)
exports.qbx_core:GetPlayerByCitizenId(cid)
exports.qbx_core:GetPlayerByUserId(userId)
exports.qbx_core:GetPlayers()           -- array of all online sources
```

### 9.3 Metadata

```lua
local stress = exports.qbx_core:GetMetadata(source, 'stress') or 0
exports.qbx_core:SetMetadata(source, 'stress', math.min(100, stress + 5))
```

Metadata is server-authoritative and persists. Use it for slow-changing per-character data (stress, hunger, thirst, lockpicking skill).

### 9.4 Lifecycle hooks

```lua
RegisterNetEvent('QBCore:Server:OnPlayerLoaded', function()
    local src = source  -- player just finished loading
end)

RegisterNetEvent('QBCore:Server:OnPlayerUnload', function(src)
    -- cleanup tied to that source
end)

RegisterNetEvent('QBCore:Server:OnJobUpdate', function(src, job)
    -- react to job change
end)
```

### 9.5 Client mirror

`QBX.PlayerData` (client global) is the local mirror, kept in sync. **Read-only on the client.** Any mutation goes through a server export — the client mirror updates afterward via event.

---

## § 10. NUI Message Validation

### 10.1 Always validate the type

```javascript
// html/script.js
window.addEventListener('message', (e) => {
    const data = e.data;
    if (!data || typeof data !== 'object') return;
    switch (data.action) {
        case 'open':       handleOpen(data.payload);  break;
        case 'close':      handleClose();             break;
        case 'updateData': handleUpdate(data.payload);break;
        default: return;  // unknown → drop silently
    }
});
```

### 10.2 Field-level validation

Anything received in NUI must be treated as untrusted (the player can edit `script.js` and inject). Validate:

- Strings: `typeof === 'string'` and `.length` bounds.
- Numbers: `Number.isFinite(x)` and range.
- Enum values: against an explicit allowlist.

### 10.3 No `eval`, no `innerHTML` of user data

```javascript
// BAD — XSS into your own NUI
el.innerHTML = data.userMessage;

// GOOD
el.textContent = data.userMessage;
```

### 10.4 Server confirms every state change

The NUI tells the *client Lua* what the user picked. The client Lua sends an event to the server. **The server is the only thing that can mutate state.** Even if the NUI is local, it's compromised by definition.

```lua
-- client.lua
RegisterNUICallback('shopBuy', function(data, cb)
    -- echo the server's response so NUI can react, but server decides
    local ok = lib.callback.await('lotusrp:server:shopBuy', false, data.shopId, data.itemId, data.count)
    cb(ok and 'ok' or 'denied')
end)
```

### 10.5 CSP-friendly assets

In `fxmanifest.lua`:

```lua
ui_page 'html/index.html'
files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
    'html/assets/*.png',
}
```

Don't pull from `<script src="https://...">` — keep all assets local. CSP blocks remote in NUI by default and you don't want to fight it.

---

## § 11. Resource Manifest Hygiene

### 11.1 Required header

```lua
fx_version 'cerulean'
game 'gta5'

lua54 'yes'                        -- 5.4 features (integer/, goto, bitwise ops, attributes)
use_experimental_fxv2_oal 'yes'    -- faster Lua dispatch
```

### 11.2 Dependencies

Declare every resource you `exports`/`@include` from:

```lua
dependencies {
    'qbx_core',
    'oxmysql',
    'ox_lib',
    'lotusrp_shared',  -- if you use it
}
```

If a dep is missing the resource refuses to start — fail loud, not silently broken.

### 11.3 Shared scripts

Always include `@ox_lib/init.lua` as `shared_script` (not client/server-specific) so cache, locale, etc. work both sides.

```lua
shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
}
```

### 11.4 Don't declare files that don't exist

A typo in `client_scripts {}` makes the resource fail to start, often with a confusing error. Globs (`'client/*.lua'`) are safer than per-file lists for stable folders.

### 11.5 Server scripts — oxmysql include

```lua
server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server.lua',
}
```

The `@oxmysql/lib/MySQL.lua` shim is what gives you the `MySQL.*` global.

---

## § 12. Conventions for This Project (lotusrp)

### 12.1 Stack

Every resource here uses **qbx_core + ox_lib + oxmysql**. Don't add ESX/qb-core legacy patterns. If you see a pattern in an existing `lotusrp_*` resource that doesn't match this guide, prefer this guide — older code may pre-date the ruleset.

### 12.2 Resource layout

```
lotusrp_<feature>/
  fxmanifest.lua
  config.lua            -- server-overridable config
  shared/init.lua       -- if shared logic exists
  client/
    main.lua            -- entry, registers events/keybinds
    <subsystem>.lua     -- one file per cohesive unit
  server/
    main.lua            -- entry
    <subsystem>.lua
  locales/
    en.json
    pl.json
  html/                 -- NUI, if any
    index.html style.css script.js
    assets/
```

Existing examples in repo: `lotusrp_intro/`, `lotusrp_charselect/`, `lotusrp_splash/`. Match their structure.

### 12.3 Event naming

```
lotusrp:client:<verbPastTense>      -- server → client
lotusrp:server:<verbPastTense>      -- client → server
lotusrp:shared:<verbPastTense>      -- (rare) same-side, cross-resource
```

Always include the resource subsystem when ambiguous: `lotusrp:server:charselectFinalized` not just `lotusrp:server:finalized`.

### 12.4 Documentation paths

```
docs/superpowers/research/YYYY-MM-DD-<topic>.md   -- reference docs (this file)
docs/superpowers/specs/YYYY-MM-DD-<topic>.md      -- design specs
docs/superpowers/plans/YYYY-MM-DD-<topic>.md      -- implementation plans
docs/superpowers/qa/YYYY-MM-DD-<topic>.md         -- manual test checklists
```

Always date-prefix. Never overwrite an old spec — write a follow-up.

### 12.5 Logging

Every `lotusrp_*` resource that mutates persistent state should call `lib.logger` for:

- Money/item changes
- Job/grade/permission changes
- Admin actions
- Anti-cheat strikes
- Failed validation that would have resulted in mutation

The `event` parameter convention: `lotusrp_<resource>_<action>` (e.g., `lotusrp_charselect_created`).

### 12.6 Routing buckets

Set the player's routing bucket on the server **before** spawning, and clean up on disconnect. The intro flow handles this — see `lotusrp_intro/server.lua` for the pattern. Don't set routing buckets from the client.

---

## § 13. Anti-Pattern Catalog

A "do not write this" list. Each line: bad symptom → fix.

| Anti-pattern                                                       | Fix                                                       |
| ------------------------------------------------------------------ | --------------------------------------------------------- |
| `while true do Wait(0) ... end` for non-rendering work             | Increase Wait, or make it event-driven (§ 5.4).           |
| `PlayerPedId()` in a loop                                          | `cache.ped` (§ 3.1).                                      |
| `RegisterNetEvent` without a source check                          | Add `if GetInvokingResource()` or source validation (§ 4.2). |
| `MySQL.query("... '" .. x .. "'")`                                 | `?` placeholder (§ 7.2). Always.                          |
| `TriggerServerEvent` then waiting for a response event             | `lib.callback.await` (§ 3.2).                             |
| `print()` for security events                                      | `lib.logger` (§ 3.6).                                     |
| Server reads `Player(source).state.<fieldClientControls>` as truth | Mirror to server-side table (§ 6.5).                      |
| Per-frame distance loop over N coords                              | `lib.points.new` (§ 3.3).                                 |
| Hardcoded English strings                                          | `locale()` + `locales/*.json` (§ 3.5).                    |
| `RegisterCommand` + manual `RegisterKeyMapping`                    | `lib.addKeybind` / `lib.addCommand` (§ 3.7).              |
| Trusting `count`/`price`/`amount` from client event                | Derive from server config; ignore client value (§ 2).     |
| Single Wait(0) thread doing 10 unrelated jobs                      | Split by frequency (§ 5.7).                               |
| `e.data.html` rendered with `innerHTML`                            | `textContent`, never `innerHTML` for untrusted (§ 10.3).  |
| State bag write at 60 Hz                                           | Throttle ≤ 5 Hz; or use latent event (§ 6.5).             |
| Client tells server its own balance                                | Server is source of truth; client never asserts (§ 8.6).  |
| Nested state assignment `state.x.y = ...`                          | Flattened key `state:set('x:y', ...)` (§ 6.4).            |
| `dependencies {}` missing                                          | Declare every resource you depend on (§ 11.2).            |
| `lua54 'no'` (or unset)                                            | `lua54 'yes'` (§ 11.1).                                   |
| `GetDistanceBetweenCoords(...)`                                    | `#(a - b)` (§ 5.6).                                       |
| Mutating money/items from a NUI callback without server roundtrip  | Server validates and commits (§ 10.4).                    |

---

## Appendix A — ox_lib module index

The 43 modules ox_lib ships, grouped:

**Communication:** callback, triggerClientEvent
**Caching:** cache (via init.lua), onCache subscriptions
**World queries:** getClosestObject/Ped/Player/Vehicle, getNearbyObjects/Peds/Players/Vehicles, getRelativeCoords, raycast
**Spatial:** points, zones, grid, marker
**Streaming:** requestModel/AnimDict/AnimSet/AudioBank/NamedPtfxAsset/ScaleformMovie/StreamedTextureDict/WeaponAsset, streamingRequest
**UI primitives:** notify, showContext, registerContext, showMenu, registerMenu, inputDialog, alertDialog, progressBar, progressCircle, textUI, radialMenu, skillCheck (covered separately — not in this guide)
**Input:** addCommand, addKeybind, disableControls
**Data:** array, table, math, string, class
**i18n & logging:** locale, logger, print
**Misc:** cron, dui, scaleform, timer, waitFor, playAnim, getFilesInDirectory, require

When in doubt, **check if ox_lib already does it** before writing the wheel.

---

## Appendix B — Quick checklist before merging a feature

- [ ] No `while true do Wait(0)` outside of pure rendering threads.
- [ ] All `RegisterNetEvent` handlers validate `source` and inputs.
- [ ] All money/item/job mutations are server-side only.
- [ ] All SQL uses `?` placeholders.
- [ ] All cross-network request/response uses `lib.callback`, not event pairs.
- [ ] All distance gates over fixed points use `lib.points`.
- [ ] All UI strings go through `locale()`.
- [ ] All security-relevant events go through `lib.logger`.
- [ ] `fxmanifest.lua` declares deps, has `lua54 'yes'`, includes `@ox_lib/init.lua` shared.
- [ ] Resource resmon idle < 0.10 ms, active < 1.00 ms.
- [ ] Routing bucket cleanup on `playerDropped` if the resource sets one.
- [ ] No `print()` left in for non-debug paths.

---

## Sources

- Cfx.re official server security: https://docs.fivem.net/docs/developers/server-security/
- State bags official doc: https://docs.fivem.net/docs/scripting-manual/networking/state-bags/
- ox_lib repo + sources: https://github.com/overextended/ox_lib
- Effective FiveM Lua (Manason): https://manason.github.io/effective-fivem-lua/
- Munafio thread management guide: https://redm.munafio.com/blog/redm-fivem-script-optimization-the-complete-guide-to-thread-management
- QBCore performance docs: https://qbcore.net/docs/performance/server-optimization
- Qbox docs: https://docs.qbox.re/
