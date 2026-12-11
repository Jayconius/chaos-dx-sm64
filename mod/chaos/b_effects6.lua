-- Chaos effects, batch 6: 20 Helps (the 11 quick ones and the 9 "more work" ones from IDEAS-new-effects.md).
-- Every effect here has `batch = 6` so the test build (e_testonly.lua) can switch everything else off.
-- Hook order reminder: onBeforeMario (controls) -> Mario moves (onBeforePhys before each step) -> onMario.

local C = Chaos

local function is_local(m) return m.playerIndex == 0 end
local function in_air(m) return (m.action & ACT_FLAG_AIR) ~= 0 end
local function swimming(m) return (m.action & ACT_FLAG_SWIMMING) ~= 0 end
local function grounded(m) return not in_air(m) and not swimming(m) end

-- objects that count as enemies (same list as the other effect files)
local ENEMY_INTERACT = INTERACT_BOUNCE_TOP | INTERACT_BOUNCE_TOP2 | INTERACT_HIT_FROM_BELOW | INTERACT_KOOPA
    | INTERACT_DAMAGE | INTERACT_SHOCK | INTERACT_FLAME | INTERACT_SNUFIT_BULLET
local function is_enemy(o) return (o.oInteractType & ENEMY_INTERACT) ~= 0 end

-- bosses are never deleted or blasted by a Help (they have their own fights)
local BOSS_BEHAVIORS = { id_bhvBowser, id_bhvKingBobomb, id_bhvWhompKingBoss, id_bhvBigBully,
    id_bhvBigBullyWithMinions, id_bhvBigChillBully, id_bhvEyerokBoss, id_bhvEyerokHand, id_bhvWigglerHead,
    id_bhvWigglerBody, id_bhvGhostHuntBigBoo, id_bhvMerryGoRoundBigBoo, id_bhvBalconyBigBoo, id_bhvKoopa }
local function is_boss(o)
    for _, b in ipairs(BOSS_BEHAVIORS) do
        if obj_has_behavior_id(o, b) ~= 0 then return true end
    end
    return o.header.gfx.scale.x > 2.5   -- the Mega Goomba boss is a giant Goomba
end

-- Shrink Ray and Slow-Mo also take Bob-ombs, rolling balls and the like: anything in the moving-object lists
-- that isn't a player or a boss. (The game files Bob-ombs as pick-up objects, not enemies.)
local MOVER_LISTS = { OBJ_LIST_PUSHABLE, OBJ_LIST_GENACTOR, OBJ_LIST_DESTRUCTIVE }
local function for_each_mover(fn)
    for _, list in ipairs(MOVER_LISTS) do
        local o = obj_get_first(list)
        while o ~= nil do
            local nxt = obj_get_next(o)
            if obj_has_behavior_id(o, id_bhvMario) == 0 and not is_boss(o) then fn(o) end
            o = nxt
        end
    end
end
local function is_mover(o)
    for _, list in ipairs(MOVER_LISTS) do
        if get_object_list_from_behavior(o.behavior) == list then
            return obj_has_behavior_id(o, id_bhvMario) == 0 and not is_boss(o)
        end
    end
    return false
end

local function for_each_enemy_near(m, radius, fn)
    for _, list in ipairs({ OBJ_LIST_PUSHABLE, OBJ_LIST_GENACTOR, OBJ_LIST_DESTRUCTIVE }) do
        local o = obj_get_first(list)
        while o ~= nil do
            local nxt = obj_get_next(o)
            if is_enemy(o) then
                local dx, dy, dz = o.oPosX - m.pos.x, o.oPosY - m.pos.y, o.oPosZ - m.pos.z
                if dx * dx + dz * dz < radius * radius and math.abs(dy) < radius then fn(o) end
            end
            o = nxt
        end
    end
end

-- actions where an extra jump, floating or steering makes sense (normal jumps and falls)
local JUMPY = {}
for _, a in ipairs({ ACT_JUMP, ACT_DOUBLE_JUMP, ACT_TRIPLE_JUMP, ACT_FREEFALL, ACT_WALL_KICK_AIR, ACT_LONG_JUMP,
    ACT_TOP_OF_POLE_JUMP, ACT_SIDE_FLIP, ACT_BACKFLIP, ACT_SPECIAL_TRIPLE_JUMP }) do JUMPY[a] = true end

local hudPos, hudOut = { x = 0, y = 0, z = 0 }, { x = 0, y = 0, z = 0 }

-------------------------------------------------------------------------------------- EFFECTS ON EFFECTS
-- Weather, fog and darkness Hinders that Clear Skies ends (plus any effect that sets the weather)
local SKY_IDS = { blizzard = true, fog = true, darkness = true, spotlight = true, lightning_storm = true,
    wind_gusts = true, low_res = true, fire_storm = true, meteor_shower = true, bomb_rain = true }

local function is_boss_effect(def) return def.group == "boss" or string.sub(def.id, 1, 5) == "boss_" end

C.register({
    id = "cleanse", name = "Cleanse", kind = "help", duration = 0, scope = "world", batch = 6, defaultRarity = 3,
    onStart = function()
        local n = C.end_active_where(function(e) return e.def.kind == "hinder" and not is_boss_effect(e.def) end)
        djui_chat_message_create("\\#80ff80\\Cleanse ended " .. n .. " Hinder" .. (n == 1 and "" or "s") .. ".")
        play_sound(SOUND_GENERAL_HEART_SPIN, gGlobalSoundSource)
    end,
})

C.register({
    id = "clear_skies", name = "Clear Skies", kind = "help", duration = 0, scope = "world", batch = 6,
    defaultRarity = 4,
    onStart = function()
        local n = C.end_active_where(function(e)
            return e.def.kind == "hinder" and (SKY_IDS[e.id] or e.def.envfx ~= nil)
        end)
        djui_chat_message_create("\\#80ff80\\Clear Skies ended " .. n .. " weather effect" .. (n == 1 and "" or "s") .. ".")
        play_sound(SOUND_GENERAL_HEART_SPIN, gGlobalSoundSource)
    end,
})

C.register({
    id = "time_warp", name = "Time Warp", kind = "help", duration = 0, scope = "world", batch = 6, defaultRarity = 4,
    onStart = function()
        -- running Hinders lose half their time left, running Helps get 15 seconds more
        local cut, added = 0, 0
        C.each_active(function(e)
            if e.def.kind == "hinder" then
                if not is_boss_effect(e.def) then
                    e.frames = math.max(30, math.floor(e.frames / 2))
                    cut = cut + 1
                end
            else
                e.frames = e.frames + 15 * 30
                added = added + 1
            end
        end)
        djui_chat_message_create(string.format("\\#80ff80\\Time Warp: %d Hinder%s cut in half, %d Help%s +15 seconds.",
            cut, cut == 1 and "" or "s", added, added == 1 and "" or "s"))
        play_sound(SOUND_MENU_STAR_SOUND, gGlobalSoundSource)
    end,
})

-- Lucky Vote: the next vote shows only Helps (or, in Auto mode, the next effect is a Help). Only the host picks
-- effects, so only the host needs the flag. We wrap the core's pickers instead of changing them.
local function weighted_helps(n, rng, skip)
    local list, out = {}, {}
    for _, id in ipairs(C.order) do
        local def = C.effects[id]
        if def.kind == "help" and def.enabled and (def.weight or 1) > 0 and id ~= skip
            and not (def.group and C.blocked[def.group])
            and (def.minPlayers == nil or C.playerCount >= def.minPlayers) then
            table.insert(list, { id = id, w = def.weight or 1 })
        end
    end
    for _ = 1, n do
        local total = 0
        for _, c in ipairs(list) do total = total + c.w end
        if total <= 0 then break end
        local roll = rng() * total
        for i, c in ipairs(list) do
            roll = roll - c.w
            if roll <= 0 or i == #list then
                table.insert(out, c.id)
                table.remove(list, i)
                break
            end
        end
    end
    return out
end

local corePick, coreRoll = C.pick_options, C.roll
C.pick_options = function(n, rng)
    if C.luckyVote then
        local out = weighted_helps(n or C.settings.numOptions, rng or math.random, "lucky_vote")
        if #out >= 2 then
            C.luckyVote = false
            return out
        end
    end
    return corePick(n, rng)
end
C.roll = function(rng)
    if C.luckyVote then
        local out = weighted_helps(1, rng or math.random, "lucky_vote")
        if #out == 1 then
            C.luckyVote = false
            return out[1]
        end
    end
    return coreRoll(rng)
end

C.register({
    id = "lucky_vote", name = "Lucky Vote", kind = "help", duration = 0, scope = "world", batch = 6,
    defaultRarity = 3,
    onStart = function()
        if network_is_server() then C.luckyVote = true end
        djui_chat_message_create("\\#80ff80\\Lucky Vote: the next pick is Helps only!")
    end,
})

------------------------------------------------------------------------------------------------ MARIO
C.register({
    id = "cap_extender", name = "Cap Extender", kind = "help", duration = 40, batch = 6, defaultRarity = 4,
    label = function() return "caps last twice as long" end,
    onMario = function(m)
        -- the cap timer counts down every frame; adding one back every other frame halves the speed
        if is_local(m) and m.capTimer > 1 and get_global_timer() % 2 == 0 then m.capTimer = m.capTimer + 1 end
    end,
})

C.register({
    id = "gills", name = "Gills", kind = "help", duration = 40, group = "water", batch = 6, defaultRarity = 5,
    label = function() return "breathe underwater" end,
    onMario = function(m)
        if not is_local(m) then return end
        -- give back exactly what the game takes underwater (1 a frame, 3 in icy water)
        if swimming(m) and (m.action & ACT_FLAG_INTANGIBLE) == 0 and m.health >= 0x100 then
            local snow = m.area ~= nil and (m.area.terrainType & TERRAIN_MASK) == TERRAIN_SNOW
            if snow or m.pos.y < m.waterLevel - 140 then
                m.health = math.min(0x880, m.health + (snow and 3 or 1))
            end
        end
    end,
})

C.register({
    id = "air_control", name = "Air Control", kind = "help", duration = 25, batch = 6, defaultRarity = 5,
    label = function() return "steer freely in the air" end,
    onBeforePhys = function(m)
        if not is_local(m) or not JUMPY[m.action] or m.action == ACT_BACKFLIP or m.action == ACT_SIDE_FLIP then return end
        if m.intendedMag <= 0 then return end
        m.faceAngle.y = approach_s16_symmetric(m.faceAngle.y, m.intendedYaw, 0xA00)
        local want = m.intendedMag * 0.9
        if m.forwardVel < want then m.forwardVel = math.min(want, m.forwardVel + 2) end
        m.vel.x = sins(m.faceAngle.y) * m.forwardVel
        m.vel.z = coss(m.faceAngle.y) * m.forwardVel
        m.slideVelX, m.slideVelZ = m.vel.x, m.vel.z
    end,
})

C.register({
    id = "double_jump", name = "Double Jump", kind = "help", duration = 25, group = "jump", batch = 6,
    defaultRarity = 5,
    label = function() return "press A in mid-air" end,
    onBeforeMario = function(m, entry)
        if not is_local(m) then return end
        if not in_air(m) then entry.used = false; return end
        if entry.used or not JUMPY[m.action] then return end
        if (m.controller.buttonPressed & A_BUTTON) ~= 0 then
            entry.used = true
            m.flags = m.flags & ~MARIO_MARIO_SOUND_PLAYED   -- so the jump makes its voice again
            set_mario_action(m, ACT_DOUBLE_JUMP, 0)
            m.vel.y = math.max(m.vel.y, 52)
            set_mario_particle_flags(m, PARTICLE_MIST_CIRCLE, 0)
        end
    end,
})

C.register({
    id = "flutter_jump", name = "Flutter Jump", kind = "help", duration = 25, batch = 6, defaultRarity = 5,
    label = function() return "hold A while falling to float" end,
    onMario = function(m, entry)
        if is_local(m) and not in_air(m) then entry.flutter = 0 end
    end,
    onBeforePhys = function(m, entry)
        if not is_local(m) or not JUMPY[m.action] then return end
        entry.flutter = entry.flutter or 0
        -- about 2.5 seconds of floating per jump, so it can't hover forever
        if (m.controller.buttonDown & A_BUTTON) ~= 0 and m.vel.y < -5 and entry.flutter < 75 then
            entry.flutter = entry.flutter + 1
            m.vel.y = -5
            if entry.flutter % 6 == 0 then set_mario_particle_flags(m, PARTICLE_SPARKLES, 0) end
        end
    end,
})

C.register({
    id = "double_coins", name = "Double Coins", kind = "help", duration = 30, group = "coins", batch = 6,
    defaultRarity = 5,
    label = function() return "every coin counts twice" end,
    onStart = function(entry) entry.last = nil end,
    onMario = function(m, entry)
        if not is_local(m) then return end
        if entry.last ~= nil and m.numCoins > entry.last then
            m.numCoins = math.min(999, m.numCoins + (m.numCoins - entry.last))
        end
        entry.last = m.numCoins
    end,
})

-- Checkpoint: for its whole time, falling into a pit or touching lava puts you back where you last stood
-- safely (Safety Net only saves you once, from pits).
C.register({
    id = "checkpoint", name = "Checkpoint", kind = "help", duration = 30, group = "fall", batch = 6,
    defaultRarity = 4,
    label = function() return "pits and lava send you back" end,
    onMario = function(m, entry)
        if not is_local(m) then return end
        local floor = m.floor
        if grounded(m) and floor ~= nil and floor.type ~= SURFACE_DEATH_PLANE and floor.type ~= SURFACE_BURNING
            and floor.type ~= SURFACE_INSTANT_QUICKSAND and m.action ~= ACT_LAVA_BOOST then
            entry.safe = { x = m.pos.x, y = m.pos.y, z = m.pos.z }
            return
        end
        if entry.safe == nil then return end
        local pit = in_air(m) and (floor == nil or floor.type == SURFACE_DEATH_PLANE) and m.pos.y < entry.safe.y - 500
        if pit or m.action == ACT_LAVA_BOOST then
            m.pos.x, m.pos.y, m.pos.z = entry.safe.x, entry.safe.y + 100, entry.safe.z
            m.vel.x, m.vel.y, m.vel.z = 0, 0, 0
            m.forwardVel = 0
            m.peakHeight = m.pos.y
            set_mario_action(m, ACT_FREEFALL, 0)
            play_sound(SOUND_GENERAL_HEART_SPIN, gGlobalSoundSource)
        end
    end,
})

C.register({
    id = "stay_after_star", name = "Stay After Star", kind = "help", duration = 90, scope = "world", batch = 6,
    defaultRarity = 4,
    label = function() return "stars don't kick you out" end,
    onStart = function(entry)
        entry.old = gServerSettings.stayInLevelAfterStar
        if entry.old == STAR_LEAVE_LEVEL then gServerSettings.stayInLevelAfterStar = STAR_STAY_IN_LEVEL end
    end,
    onEnd = function(entry)
        if entry.old ~= nil then gServerSettings.stayInLevelAfterStar = entry.old end
    end,
})

C.register({
    id = "teleport_star", name = "Teleport to Nearest Star", kind = "help", duration = 0, batch = 6,
    defaultRarity = 2,
    onMario = function(m)
        if not is_local(m) then return end
        local best, bestD = nil, math.huge
        for _, bhv in ipairs({ id_bhvStar, id_bhvSpawnedStar, id_bhvSpawnedStarNoLevelExit }) do
            local o = obj_get_first_with_behavior_id(bhv)
            while o ~= nil do
                local dx, dy, dz = o.oPosX - m.pos.x, o.oPosY - m.pos.y, o.oPosZ - m.pos.z
                local d = dx * dx + dy * dy + dz * dz
                if d < bestD then best, bestD = o, d end
                o = obj_get_next_with_same_behavior_id(o)
            end
        end
        if best == nil then
            djui_chat_message_create("\\#80ff80\\No star in this area to teleport to.")
            return
        end
        -- land a little in front of the star, not on it, so you still have to grab it
        local yaw = atan2s(m.pos.z - best.oPosZ, m.pos.x - best.oPosX)
        local x, z = best.oPosX + sins(yaw) * 250, best.oPosZ + coss(yaw) * 250
        if find_floor_height(x, best.oPosY + 200, z) < -10000 then x, z = best.oPosX, best.oPosZ end
        m.pos.x, m.pos.y, m.pos.z = x, best.oPosY + 100, z
        m.vel.x, m.vel.y, m.vel.z = 0, 0, 0
        m.forwardVel = 0
        m.peakHeight = m.pos.y
        set_mario_action(m, ACT_FREEFALL, 0)
        play_sound(SOUND_MENU_ENTER_PIPE, gGlobalSoundSource)
    end,
})

------------------------------------------------------------------------------------------------ ENEMIES
-- Slow-Mo Enemies: after everything has moved this frame, pull each enemy (and Bob-omb) back by half of the
-- distance it moved sideways, so it covers half the ground. Lowering its speed instead didn't work: most enemies
-- set their own speed again before moving. Height is left alone so jumps and falls still work.
local slowOn = false
local slowLast = {}
hook_event(HOOK_UPDATE, function()
    if not slowOn then return end
    local seen = {}
    for_each_mover(function(o)
        if o.oHeldState ~= HELD_FREE then return end   -- leave things Mario is carrying alone
        local p = slowLast[o]
        if p ~= nil and p.bhv == o.behavior then
            local dx, dz = o.oPosX - p.x, o.oPosZ - p.z
            if dx * dx + dz * dz < 200 * 200 then   -- not a teleport or respawn
                o.oPosX, o.oPosZ = p.x + dx * 0.5, p.z + dz * 0.5
            end
        end
        seen[o] = { x = o.oPosX, z = o.oPosZ, bhv = o.behavior }
    end)
    slowLast = seen
end)

C.register({
    id = "slow_mo_enemies", name = "Slow-Mo Enemies", kind = "help", duration = 20, scope = "world", batch = 6,
    defaultRarity = 5,
    onStart = function() slowLast = {}; slowOn = true end,
    onEnd = function() slowOn = false; slowLast = {} end,
})

-- Shrink Ray: every enemy (and Bob-omb) is tiny (hitbox too) until it ends. Like All Enemies Giant, sizes are set just before
-- each enemy is drawn, because many enemies set their own size every frame. Same group as Giant and Random
-- Sizes, so only one of them runs at a time.
local SHRINK = 0.35
local shrinkOn = false
local shrinkBase = {}   -- o -> saved hitbox and drawn size
local ALL_LISTS = { OBJ_LIST_DESTRUCTIVE, OBJ_LIST_GENACTOR, OBJ_LIST_PUSHABLE, OBJ_LIST_LEVEL, OBJ_LIST_DEFAULT,
    OBJ_LIST_SURFACE, OBJ_LIST_POLELIKE, OBJ_LIST_UNIMPORTANT }

local function shrink_field(rec, o, field)
    -- remember the enemy's own value unless it's the one we set last time
    if rec[field .. "Set"] ~= o[field] then rec[field] = o[field] end
    o[field] = rec[field] * SHRINK
    rec[field .. "Set"] = o[field]
end

hook_event(HOOK_UPDATE, function()
    if not shrinkOn then return end
    for _, list in ipairs(ALL_LISTS) do
        local o = obj_get_first(list)
        while o ~= nil do
            if o.hookRender == 0 and is_mover(o) then o.hookRender = 1 end   -- the render hook needs this
            o = obj_get_next(o)
        end
    end
end)

hook_event(HOOK_ON_OBJECT_RENDER, function(o)
    if not shrinkOn or not is_mover(o) then return end
    local rec = shrinkBase[o]
    if rec == nil or rec.bhv ~= o.behavior then rec = { bhv = o.behavior }; shrinkBase[o] = rec end
    shrink_field(rec, o, "hitboxRadius")
    shrink_field(rec, o, "hitboxHeight")
    local g = o.header.gfx.scale
    if rec.scaleSet ~= g.x then rec.sx, rec.sy, rec.sz = g.x, g.y, g.z end
    g.x, g.y, g.z = rec.sx * SHRINK, rec.sy * SHRINK, rec.sz * SHRINK
    rec.scaleSet = g.x
end)

local function restore_shrink()
    for o, rec in pairs(shrinkBase) do
        if o.activeFlags ~= 0 and o.behavior == rec.bhv then
            if rec.hitboxRadius ~= nil then o.hitboxRadius = rec.hitboxRadius end
            if rec.hitboxHeight ~= nil then o.hitboxHeight = rec.hitboxHeight end
            if rec.sx ~= nil then
                o.header.gfx.scale.x, o.header.gfx.scale.y, o.header.gfx.scale.z = rec.sx, rec.sy, rec.sz
            end
        end
    end
    shrinkBase = {}
end

C.register({
    id = "shrink_ray", name = "Shrink Ray", kind = "help", duration = 20, scope = "world", group = "sizes",
    batch = 6, defaultRarity = 5,
    onStart = function() restore_shrink(); shrinkOn = true end,
    onEnd = function() shrinkOn = false; restore_shrink() end,
})

-- Smart Bomb: every enemy near each player is hit as if ground pounded (each enemy handles its own defeat,
-- like Power Pound). Bosses are left alone.
C.register({
    id = "smart_bomb", name = "Smart Bomb", kind = "help", duration = 0, batch = 6, defaultRarity = 3,
    onMario = function(m)
        if not is_local(m) then return end
        for_each_enemy_near(m, 2000, function(o)
            if not is_boss(o) then
                o.oInteractStatus = ATTACK_GROUND_POUND_OR_TWIRL | INT_STATUS_INTERACTED | INT_STATUS_WAS_ATTACKED
            end
        end)
        spawn_mist_particles_variable(0, 0, 400)
        set_environmental_camera_shake(SHAKE_ENV_EXPLOSION)
        play_sound(SOUND_GENERAL2_BOBOMB_EXPLOSION, gGlobalSoundSource)
    end,
})

-- Enemies to Coins: every enemy near any player pops into a coin. Every player's game does this for every
-- player at the same moment, so the enemies vanish for everyone. Each game spawns its own coins.
C.register({
    id = "enemies_to_coins", name = "Enemies to Coins", kind = "help", duration = 0, batch = 6, defaultRarity = 3,
    onMario = function(m)
        for_each_enemy_near(m, 1500, function(o)
            if not is_boss(o) and o.activeFlags ~= 0 then
                spawn_non_sync_object(id_bhvYellowCoin, E_MODEL_YELLOW_COIN, o.oPosX, o.oPosY + 60, o.oPosZ, nil)
                spawn_mist_particles_variable(0, 0, 50)
                obj_mark_for_deletion(o)
            end
        end)
        if is_local(m) then play_sound(SOUND_GENERAL_COIN_SPURT, gGlobalSoundSource) end
    end,
})

-- Fire Breath: press B to breathe a short burst of fire forwards. The flames are only for show (they never touch
-- players); enemies in front of you are hit as if punched. Mario still punches as normal.
local FLAME_LIFE = 14
local flames = {}   -- { obj, vx, vz, life }

hook_event(HOOK_UPDATE, function()
    for i = #flames, 1, -1 do
        local f = flames[i]
        f.life = f.life - 1
        if f.life <= 0 or f.obj.activeFlags == 0 then
            if f.obj.activeFlags ~= 0 then obj_mark_for_deletion(f.obj) end
            table.remove(flames, i)
        else
            f.obj.oPosX, f.obj.oPosZ = f.obj.oPosX + f.vx, f.obj.oPosZ + f.vz
            obj_scale(f.obj, 1.5 + (FLAME_LIFE - f.life) * 0.15)
        end
    end
end)

C.register({
    id = "fire_breath", name = "Fire Breath", kind = "help", duration = 25, group = "fire", batch = 6,
    defaultRarity = 4,
    label = function() return "press B to breathe fire" end,
    onBeforeMario = function(m, entry)
        if not is_local(m) then return end
        entry.cool = math.max(0, (entry.cool or 0) - 1)
        if entry.cool > 0 or (m.controller.buttonPressed & B_BUTTON) == 0 then return end
        entry.cool = 20
        local yaw = m.faceAngle.y
        local fx, fz = sins(yaw), coss(yaw)
        for k = 0, 2 do
            local spread = (k - 1) * 0x800
            local o = spawn_non_sync_object(id_bhvStaticObject, E_MODEL_RED_FLAME,
                m.pos.x + fx * 80, m.pos.y + 90, m.pos.z + fz * 80, nil)
            if o ~= nil then
                table.insert(flames, { obj = o, vx = sins(yaw + spread) * 45, vz = coss(yaw + spread) * 45,
                    life = FLAME_LIFE })
            end
        end
        play_sound(SOUND_AIR_BOWSER_SPIT_FIRE, gGlobalSoundSource)
        -- hit enemies in a cone in front, up to about 650 units away
        for_each_enemy_near(m, 650, function(o)
            local dx, dz = o.oPosX - m.pos.x, o.oPosZ - m.pos.z
            local d = math.sqrt(dx * dx + dz * dz)
            if d < 1 or (dx * fx + dz * fz) / d > 0.6 then
                if not is_boss(o) then
                    o.oInteractStatus = ATTACK_PUNCH | INT_STATUS_INTERACTED | INT_STATUS_WAS_ATTACKED
                end
            end
        end)
    end,
})

------------------------------------------------------------------------------------------------ PICKUPS
C.register({
    id = "red_coin_radar", name = "Red Coin Radar", kind = "help", duration = 30, batch = 6, defaultRarity = 4,
    onMario = function(m, entry)
        if not is_local(m) then return end
        local list = {}
        local o = obj_get_first_with_behavior_id(id_bhvRedCoin)
        while o ~= nil do
            table.insert(list, { x = o.oPosX, y = o.oPosY, z = o.oPosZ,
                dist = math.floor(math.sqrt((o.oPosX - m.pos.x) ^ 2 + (o.oPosY - m.pos.y) ^ 2 + (o.oPosZ - m.pos.z) ^ 2) / 100) })
            o = obj_get_next_with_same_behavior_id(o)
        end
        entry.coins = list
    end,
    label = function(entry)
        local n = entry.coins and #entry.coins or 0
        if n == 0 then return "no red coins here" end
        return n .. " red coin" .. (n == 1 and "" or "s") .. " left"
    end,
    hud = function(entry)
        if entry.coins == nil then return end
        local pulse = 1 + 0.25 * math.sin(get_global_timer() / 5)
        for _, c in ipairs(entry.coins) do
            hudPos.x, hudPos.y, hudPos.z = c.x, c.y + 40, c.z
            if djui_hud_world_pos_to_screen_pos(hudPos, hudOut) then
                local s = 20 * pulse
                djui_hud_set_color(255, 60, 60, 230)
                djui_hud_render_rect(hudOut.x - s / 2, hudOut.y - 2, s, 4)
                djui_hud_render_rect(hudOut.x - 2, hudOut.y - s / 2, 4, s)
                djui_hud_print_text(c.dist .. "m", hudOut.x + 12, hudOut.y - 10, 0.8)
            end
        end
    end,
})

-- 1-Up Magnet: pulls every visible 1-Up in the level towards you, and drops one extra 1-Up nearby so there is
-- always at least one to catch.
local ONE_UPS = { id_bhv1Up, id_bhv1upWalking, id_bhv1upRunningAway, id_bhv1upSliding, id_bhv1upJumpOnApproach,
    id_bhvHidden1up, id_bhvHidden1upInPole }
C.register({
    id = "one_up_magnet", name = "1-Up Magnet", kind = "help", duration = 20, group = "coins", batch = 6,
    defaultRarity = 3,
    onMario = function(m, entry)
        if not is_local(m) then return end
        if not entry.dropped then
            entry.dropped = true
            local yaw = m.faceAngle.y
            spawn_non_sync_object(id_bhv1Up, E_MODEL_1UP, m.pos.x + sins(yaw) * 900, m.pos.y + 200,
                m.pos.z + coss(yaw) * 900, nil)
        end
        for _, bhv in ipairs(ONE_UPS) do
            local o = obj_get_first_with_behavior_id(bhv)
            while o ~= nil do
                if (o.header.gfx.node.flags & GRAPH_RENDER_INVISIBLE) == 0 then
                    local dx, dy, dz = m.pos.x - o.oPosX, m.pos.y + 60 - o.oPosY, m.pos.z - o.oPosZ
                    local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
                    if dist > 40 then
                        local pull = math.min(30, dist)
                        o.oPosX = o.oPosX + dx / dist * pull
                        o.oPosY = o.oPosY + dy / dist * pull
                        o.oPosZ = o.oPosZ + dz / dist * pull
                    end
                end
                o = obj_get_next_with_same_behavior_id(o)
            end
        end
    end,
})
