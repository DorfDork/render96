local r96lib = require("/lib/r96lib")
require("/constants")

local _sqrt = math.sqrt
local _max  = math.max
local _min  = math.min
local _abs  = math.abs

local YOSHI_EGG_CURVE  = 0.6
local YOSHI_SPAT_BULLY = 1

for i = 0, MAX_PLAYERS - 1 do
    gPlayerSyncTable[i].yoshiEggs = 0
    gPlayerSyncTable[i].yoshiMouth = {}
end

local sFollowers = {}
local sSpat = {}
local sRespawns = {}

local YOSHI_MOUTH_ANIMS = {
    [id_bhvSmallBully]      = gObjectAnimations.bully_seg5_anims_0500470C,
    [id_bhvSmallChillBully] = gObjectAnimations.chilly_chief_seg6_anims_06003994,
    [id_bhvBobomb]          = gObjectAnimations.bobomb_seg8_anims_0802396C,
    [id_bhvChuckya]         = gObjectAnimations.chuckya_seg8_anims_0800C070,
    [id_bhvSmallPenguin]    = gObjectAnimations.penguin_seg5_anims_05008B74,
    [id_bhvUnused20E0]      = gObjectAnimations.penguin_seg5_anims_05008B74,
    [id_bhvUkiki]           = gObjectAnimations.ukiki_seg5_anims_05015784,
    [id_bhvMips]            = gObjectAnimations.mips_seg6_anims_06015634,
}

-----------
-- Mouth --
-----------

---@param o Object
local function yoshi_mouth_bhv(o)
    for bhv in pairs(YOSHI_MOUTH_ANIMS) do
        if obj_has_behavior_id(o, bhv) == 1 then return bhv end
    end
    return get_id_from_behavior(o.behavior)
end

---@param o Object
function yoshi_mouth_item(o)
    local x, y, z = obj_get_spawn(o)
    return {
        bhv       = yoshi_mouth_bhv(o),
        model     = obj_get_model_id_extended(o),
        behParams = o.oBehParams,
        spawnX    = x,
        spawnY    = y,
        spawnZ    = z,
        parent    = (o.parentObj ~= nil and o.parentObj ~= o) and o.parentObj.oSyncID or 0,
        subtype   = o.oBullySubtype,
    }
end

---@param to table
---@param from table
local function yoshi_mouth_copy(to, from)
    to.bhv, to.model, to.behParams = from.bhv, from.model, from.behParams
    to.spawnX, to.spawnY, to.spawnZ = from.spawnX, from.spawnY, from.spawnZ
    to.parent, to.subtype = from.parent, from.subtype
    return to
end

---@param info table
local function yoshi_mouth_is_bully(info)
    return info.bhv == id_bhvSmallBully or info.bhv == id_bhvSmallChillBully
end

---@param info table
local function yoshi_mouth_spawn(info, x, y, z, yaw, action)
    local bhv = info.bhv == id_bhvUnused20E0 and id_bhvSmallPenguin or info.bhv
    return spawn_sync_object(bhv, info.model, x, y, z, function (n)
        if bhv == id_bhvSmallPenguin then
            obj_set_home(n, x, y, z)
        else
            obj_set_home(n, info.spawnX, info.spawnY, info.spawnZ)
        end
        n.oSpawnX, n.oSpawnY, n.oSpawnZ, n.oSpawnSet = info.spawnX, info.spawnY, info.spawnZ, 1
        n.oBehParams = info.behParams
        n.oBehParams2ndByte = (info.behParams >> 16) & 0xFF
        n.oMoveAngleYaw, n.oFaceAngleYaw = yaw, yaw
        if action ~= nil then n.oAction = action end
        if yoshi_mouth_is_bully(info) then
            n.oBullySubtype = info.subtype
            local parent = info.parent ~= 0 and sync_object_get_object(info.parent) or nil
            if parent ~= nil then n.parentObj = parent end
        end
    end)
end

---@param m MarioState
function yoshi_mouth_full(m)
    return gPlayerSyncTable[m.playerIndex].yoshiMouth.bhv ~= nil
end

---@param m MarioState
---@param item table
function yoshi_mouth_fill(m, item)
    yoshi_mouth_copy(gPlayerSyncTable[m.playerIndex].yoshiMouth, item)
end

---@param m MarioState
local function yoshi_mouth_take(m)
    local mouth = gPlayerSyncTable[m.playerIndex].yoshiMouth
    if mouth.bhv == nil then return nil end
    local item = yoshi_mouth_copy({}, mouth)
    yoshi_mouth_copy(mouth, {})
    return item
end

---@param m MarioState
function yoshi_spit_homes(m)
    local bhv = gPlayerSyncTable[m.playerIndex].yoshiMouth.bhv
    if bhv ~= nil then return bhv ~= id_bhvRender96YoshiFlame end
    return gPlayerSyncTable[m.playerIndex].yoshiEggs > 0
end

---------------
-- Followers --
---------------

---@param o Object
local function bhv_yoshi_egg_follower_init(o)
    o.oFlags = OBJ_FLAG_UPDATE_GFX_POS_AND_ANGLE
    r96lib.play_anim(o, ANIM_R96_YOSHI_EGG_IDLE)
end

---@param o Object
local function bhv_yoshi_egg_follower(o)
    if get_global_timer() - o.oHomeX > 2 then obj_mark_for_deletion(o) end
end

id_bhvRender96YoshiEggFollower = r96lib.hook_behavior(nil, false, bhv_yoshi_egg_follower_init, bhv_yoshi_egg_follower, OBJ_LIST_UNIMPORTANT, "YoshiEggFollower")

---@param o Object?
local function yoshi_egg_follower_valid(o)
    return o ~= nil and (o.activeFlags & ACTIVE_FLAG_DEACTIVATED) == 0 and obj_has_behavior_id(o, id_bhvRender96YoshiEggFollower) == 1
end

---@param m MarioState
local function yoshi_egg_followers_update(m)
    local i = m.playerIndex
    local riding = YOSHI_RIDE_ACTIONS[m.action] and is_player_active(m) ~= 0
    local count = riding and gPlayerSyncTable[i].yoshiEggs or 0

    local followers = sFollowers[i] or {}
    for k = #followers, count + 1, -1 do
        if yoshi_egg_follower_valid(followers[k]) then obj_mark_for_deletion(followers[k]) end
        followers[k] = nil
    end
    sFollowers[i] = followers

    local lx, ly, lz = m.pos.x, m.pos.y, m.pos.z
    for k = 1, count do
        local o = followers[k]
        if not yoshi_egg_follower_valid(o) then
            local back = k * 135
            o = spawn_non_sync_object(id_bhvRender96YoshiEggFollower, E_MODEL_R96_YOSHI_EGG,
                m.pos.x - sins(m.faceAngle.y) * back, m.pos.y, m.pos.z - coss(m.faceAngle.y) * back, nil)
            followers[k] = o
        end
        if o ~= nil then
            o.oVelY = o.oVelY - 4.5
            o.oPosY = o.oPosY + o.oVelY
            local floor = find_floor_height(o.oPosX, o.oPosY + 100, o.oPosZ)
            if o.oPosY < floor then o.oPosY, o.oVelY = floor, 0 end

            local dx, dy, dz = o.oPosX - lx, o.oPosY - ly, o.oPosZ - lz
            local dist = _sqrt(dx * dx + dy * dy + dz * dz)
            if dist > 135 then
                local t = 135 / dist
                o.oPosX, o.oPosY, o.oPosZ = lx + dx * t, ly + dy * t, lz + dz * t
                o.oVelY = _max(o.oVelY, 0)
            end
            if dx * dx + dz * dz > 1 then o.oFaceAngleYaw = atan2s(-dz, -dx) end
            o.oHomeX = get_global_timer()
            lx, ly, lz = o.oPosX, o.oPosY, o.oPosZ
        end
    end
end

---@param m MarioState
function yoshi_egg_add(m)
    local s = gPlayerSyncTable[m.playerIndex]
    s.yoshiEggs = _min(s.yoshiEggs + 1, 3)
end

-- What's still in the mouth gets off with the rider
---@param m MarioState
function yoshi_egg_clear(m)
    local item = yoshi_mouth_take(m)
    if item ~= nil and item.bhv ~= id_bhvRender96YoshiFlame and m.playerIndex == 0 then
        local yaw = m.faceAngle.y
        yoshi_mouth_spawn(item, m.pos.x + sins(yaw) * 100, m.pos.y, m.pos.z + coss(yaw) * 100, yaw)
    end
    gPlayerSyncTable[m.playerIndex].yoshiEggs = 0
end

---------------
-- Shot eggs --
---------------

---@param o Object
local function bhv_yoshi_egg_init(o)
    o.oFlags = OBJ_FLAG_UPDATE_GFX_POS_AND_ANGLE
    o.oIntangibleTimer = 0
    if o.oBehParams == YOSHI_SPAT_BULLY then
        -- Shoves players like a bully does
        obj_set_hitbox(o, {
            interactType      = INTERACT_BULLY,
            downOffset        = 0,
            damageOrCoinValue = 1,
            health            = 0,
            numLootCoins      = 0,
            radius            = 73,
            height            = 123,
            hurtboxRadius     = 63,
            hurtboxHeight     = 113,
        })
        return
    end
    obj_set_hitbox(o, {
        interactType      = INTERACT_DAMAGE,
        downOffset        = 60,
        damageOrCoinValue = 2,
        health            = 0,
        numLootCoins      = 0,
        radius            = 100,
        height            = 120,
        hurtboxRadius     = 100,
        hurtboxHeight     = 120,
    })
end

---@param o Object
local function yoshi_spat_bully_shove(o)
    local info = sSpat[o]
    if info == nil then return end
    info.shoved = info.shoved or {}
    for _, other in ipairs(r96lib.get_touching_objects(o)) do
        if obj_is_bully(other) and not info.shoved[other] then
            info.shoved[other] = true
            yoshi_shove_bully(o, other)
        end
    end
end

-- A spat object lands where it falls
---@param o Object
---@param info table
local function yoshi_mouth_land(o, info)
    o.oPosY = o.oPosY + 100
    local floor = cur_obj_update_floor_height_and_get_floor()
    o.oPosY = o.oFloorHeight
    local x, y, z, yaw = o.oPosX, o.oFloorHeight, o.oPosZ, o.oMoveAngleYaw
    local isLocal = network_local_index_from_global(o.globalPlayerIndex) == 0
    local deadly = surface_is_deadly(floor)
    local dead = floor == nil or deadly
    local lost = dead or find_water_level(x, z) > y
    local bhv = info.bhv
    local returns = bhv == id_bhvUkiki or bhv == id_bhvSmallPenguin or bhv == id_bhvUnused20E0 or bhv == id_bhvMips
    spawn_mist_particles()
    if isLocal and bhv == id_bhvBobomb then
        local key = info.spawnX .. "," .. info.spawnY .. "," .. info.spawnZ
        sRespawns[key] = sRespawns[key] or { bhv = bhv, model = info.model, behParams = 0x100, spawnX = info.spawnX, spawnY = info.spawnY, spawnZ = info.spawnZ }
    end
    if dead and bhv == id_bhvUnused20E0 then
        local mother = tuxies_mother_chase(o)
        if mother ~= nil and isLocal then network_send_object(mother, true) end
    end
    if lost and returns then
        -- Goes back to where it originally spawned at when the actor falls off the map or dies
        if isLocal then yoshi_mouth_spawn(info, info.spawnX, info.spawnY, info.spawnZ, yaw) end
    elseif bhv == id_bhvChuckya and floor ~= nil then
        obj_spawn_loot_yellow_coins(o, 5, 20)
        spawn_mist_particles_with_sound(SOUND_OBJ_CHUCKYA_DEATH)
    elseif deadly then
        -- Lands on the lava or death barrier and dies there on its own
        if isLocal then yoshi_mouth_spawn(info, x, y, z, yaw) end
    elseif lost then
        return
    elseif bhv == id_bhvBobomb then
        if isLocal then yoshi_mouth_spawn(info, x, y, z, yaw, BOBOMB_ACT_EXPLODE) end
    elseif isLocal then
        yoshi_mouth_spawn(info, x, y, z, yaw)
    end
end

---@param o Object
local function yoshi_egg_break(o)
    local info = sSpat[o]
    if info ~= nil then
        sSpat[o] = nil
        yoshi_mouth_land(o, info)
        obj_mark_for_deletion(o)
        return
    end
    spawn_mist_particles_with_sound(SOUND_GENERAL_BREAK_BOX)
    obj_spawn_particles(o.oPosX, o.oPosY, o.oPosZ, 30, E_MODEL_DIRT_ANIMATION, 3.0, 4, 25, 18)
    obj_mark_for_deletion(o)
end

---@param o Object
local function yoshi_egg_touches_player(o)
    for i = 0, MAX_PLAYERS - 1 do
        local m = gMarioStates[i]
        if is_player_active(m) ~= 0 and gNetworkPlayers[i].globalIndex ~= o.globalPlayerIndex
            and obj_check_hitbox_overlap(o, m.marioObj) then
            return true
        end
    end
    return false
end

---@param o Object
---@return Object?
local function yoshi_egg_touches_actor(o)
    for _, other in ipairs(r96lib.get_touching_objects(o)) do
        if obj_has_behavior_id(other, id_bhvRender96YoshiShotEgg) == 0
            and not (obj_has_behavior_id(other, id_bhvRender96YoshiRideable) == 1 and yoshi_get_rider(other) ~= nil)
            and not (o.oBehParams == YOSHI_SPAT_BULLY and obj_is_bully(other))
            and (sSpat[o] == nil or r96lib.is_attackable(other)) then
            return other
        end
    end
    return nil
end

---@param o Object
local function bhv_yoshi_egg(o)
    if o.oAction == 1 then
        yoshi_egg_break(o)
        return
    end

    local vx, vy, vz
    local target = o.usingObj
    local t = 0
    if target ~= nil and (target.activeFlags & ACTIVE_FLAG_DEACTIVATED) == 0 then
        t = _min((o.oTimer + 1) / _max((o.oVelY - o.oHomeY) / YOSHI_EGG_CURVE / 60, 6), 1)
        local tx, ty, tz = yoshi_target_center(target)
        vx = yoshi_bezier(o.oHomeX, o.oVelX, tx, t) - o.oPosX
        vy = yoshi_bezier(o.oHomeY, o.oVelY, ty, t) - o.oPosY
        vz = yoshi_bezier(o.oHomeZ, o.oVelZ, tz, t) - o.oPosZ
        o.oMoveAngleYaw = atan2s(vz, vx)
        o.oMoveAnglePitch = atan2s(_sqrt(vx * vx + vz * vz), vy)
    else
        -- Drops when its target is gone
        if o.usingObj ~= nil then
            o.oVelY = 60 * sins(o.oMoveAnglePitch)
            o.usingObj = nil
        end
        local h = 90 * coss(o.oMoveAnglePitch)
        vx, vy, vz = h * sins(o.oMoveAngleYaw), o.oVelY, h * coss(o.oMoveAngleYaw)
        o.oVelY = o.oVelY - 4.5
    end
    local hit = collision_find_surface_on_ray(o.oPosX, o.oPosY, o.oPosZ, vx, vy, vz)
    if hit ~= nil and hit.surface ~= nil then
        o.oPosX, o.oPosY, o.oPosZ = hit.hitPos.x, hit.hitPos.y, hit.hitPos.z
        if hit.surface.object ~= nil then r96lib.attack_object(hit.surface.object) end
        yoshi_egg_break(o)
        return
    end
    spawn_non_sync_object(id_bhvWhitePuffSmoke, E_MODEL_SMOKE, o.oPosX, o.oPosY, o.oPosZ, nil)
    o.oPosX, o.oPosY, o.oPosZ = o.oPosX + vx, o.oPosY + vy, o.oPosZ + vz

    local bully = o.oBehParams == YOSHI_SPAT_BULLY
    if bully then
        o.oForwardVel = 3392.0 / o.hitboxRadius
        yoshi_spat_bully_shove(o)
    end

    -- A thrown bully keeps going after shoving players and bullies
    if not bully and yoshi_egg_touches_player(o) then
        o.oAction = 1
        return
    end
    local actor = yoshi_egg_touches_actor(o)
    if actor ~= nil then r96lib.attack_object(actor) end
    if (not bully and yoshi_spit_hit(o)) or actor ~= nil or o.oTimer > 90 or t >= 1 then
        yoshi_egg_break(o)
    end
end

id_bhvRender96YoshiShotEgg = r96lib.hook_behavior(nil, false, bhv_yoshi_egg_init, bhv_yoshi_egg, OBJ_LIST_LEVEL, "YoshiShotEgg")

---@param m MarioState
---@param owner integer
---@param target Object?
---@param info table?
local function yoshi_egg_spawn(m, owner, target, x, y, z, yaw, info)
    local model = info ~= nil and info.model or E_MODEL_R96_YOSHI_EGG
    local egg = spawn_non_sync_object(id_bhvRender96YoshiShotEgg, model, x, y, z, function (o)
        o.oMoveAngleYaw = yaw
        o.oMoveAnglePitch = 0
        o.globalPlayerIndex = owner
        o.usingObj = target
        if info == nil then
            r96lib.play_anim(o, ANIM_R96_YOSHI_EGG_IDLE)
        else
            if yoshi_mouth_is_bully(info) then o.oBehParams = YOSHI_SPAT_BULLY end
            o.oFaceAngleYaw = yaw
            local anims = YOSHI_MOUTH_ANIMS[info.bhv]
            if anims ~= nil then
                o.oAnimations = anims
                obj_init_animation(o, 0)
            end
        end
        if target ~= nil then
            local tx, ty, tz = yoshi_target_center(target)
            local dx, dy, dz = tx - x, ty - y, tz - z
            local dist = _sqrt(dx * dx + dy * dy + dz * dz)
            o.oHomeX, o.oHomeY, o.oHomeZ = x, y, z
            o.oVelX = x + sins(yaw) * dist * YOSHI_EGG_CURVE
            o.oVelY = y + dist * YOSHI_EGG_CURVE
            o.oVelZ = z + coss(yaw) * dist * YOSHI_EGG_CURVE
        else
            o.oVelY = 40
        end
    end)
    if egg ~= nil and info ~= nil then sSpat[egg] = info end
    play_sound(SOUND_OBJ_SNUFIT_SHOOT, m.marioObj.header.gfx.cameraToObject)
end

-- Homes on the reticle's target or the nearest player in front
---@param m MarioState
---@return Object?
function yoshi_egg_find_target(m)
    local target = yoshi_tongue_find_target(m)
    if target ~= nil then return target end

    local best, bestScore = nil, math.huge
    for i = 1, MAX_PLAYERS - 1 do
        local other = gMarioStates[i]
        if is_player_active(other) ~= 0 and is_player_in_local_area(other) ~= 0 and other.marioObj ~= nil then
            local dx, dy, dz = other.pos.x - m.pos.x, other.pos.y - m.pos.y, other.pos.z - m.pos.z
            local dist = _sqrt(dx * dx + dz * dz)
            local angle = _abs(math.s16(atan2s(dz, dx) - m.faceAngle.y))
            local score = dist + angle / 0x40
            if dist <= 3000 and _abs(dy) <= 800 and angle <= 0x3000 and score < bestScore then
                best, bestScore = other.marioObj, score
            end
        end
    end
    return best
end

---@param m MarioState
function yoshi_egg_try_shoot(m)
    local s = gPlayerSyncTable[m.playerIndex]
    local item = yoshi_mouth_take(m)
    if item == nil then
        if s.yoshiEggs <= 0 then return false end
        s.yoshiEggs = s.yoshiEggs - 1
    end

    local owner = gNetworkPlayers[m.playerIndex].globalIndex
    if item ~= nil and item.bhv == id_bhvRender96YoshiFlame then
        yoshi_spit_flames(m)
        network_send(false, { r96YoshiEgg = true, globalIndex = owner, flames = true })
        return true
    end

    local yaw = m.faceAngle.y
    local x, y, z = yoshi_mouth(m)
    local target = yoshi_egg_find_target(m)
    yoshi_egg_spawn(m, owner, target, x, y, z, yaw, item)

    local targetPlayer, targetSync = -1, 0
    if target ~= nil and get_id_from_behavior(target.behavior) == id_bhvMario then
        targetPlayer = target.globalPlayerIndex
    elseif target ~= nil then
        targetSync = target.oSyncID
    end
    network_send(false, yoshi_mouth_copy({
        r96YoshiEgg = true, globalIndex = owner, x = x, y = y, z = z, yaw = yaw,
        targetPlayer = targetPlayer, targetSync = targetSync,
    }, item or {}))
    return true
end

local function yoshi_egg_receive(p)
    if not p.r96YoshiEgg then return end
    local index = network_local_index_from_global(p.globalIndex)
    if index <= 0 or index >= MAX_PLAYERS then return end
    local m = gMarioStates[index]
    if is_player_in_local_area(m) == 0 then return end
    if p.flames then
        yoshi_spit_flames(m)
        return
    end

    local target = nil
    if p.targetPlayer >= 0 then
        local t = network_local_index_from_global(p.targetPlayer)
        if t >= 0 and t < MAX_PLAYERS then target = gMarioStates[t].marioObj end
    elseif p.targetSync ~= 0 then
        target = sync_object_get_object(p.targetSync)
    end
    yoshi_egg_spawn(m, p.globalIndex, target, p.x, p.y, p.z, p.yaw, p.bhv ~= nil and p or nil)
end

local function yoshi_respawn_update()
    for _, info in pairs(sRespawns) do
        local o = info.obj
        local gone = o == nil or (o.activeFlags & ACTIVE_FLAG_DEACTIVATED) ~= 0 or obj_has_behavior_id(o, id_bhvBobomb) == 0
        if gone and is_point_within_radius_of_any_player(info.spawnX, info.spawnY, info.spawnZ, 3000) == 0 then
            info.obj = yoshi_mouth_spawn(info, info.spawnX, info.spawnY, info.spawnZ, 0)
        end
    end
end

local function yoshi_egg_level_init()
    sFollowers = {}
    sSpat = {}
    sRespawns = {}
    gPlayerSyncTable[0].yoshiEggs = 0
    yoshi_mouth_copy(gPlayerSyncTable[0].yoshiMouth, {})
end

hook_event(HOOK_UPDATE, yoshi_respawn_update)
hook_event(HOOK_MARIO_UPDATE, yoshi_egg_followers_update)
hook_event(HOOK_ON_PACKET_RECEIVE, yoshi_egg_receive)
hook_event(HOOK_ON_LEVEL_INIT, yoshi_egg_level_init)
