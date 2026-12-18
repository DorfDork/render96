local r96lib = require("/lib/r96lib")
require("/constants")

local _abs = math.abs

YOSHI_RIDE_ACTIONS = T{
    ACT_R96_YOSHI_RIDE_IDLE,
    ACT_R96_YOSHI_RIDE_WALK,
    ACT_R96_YOSHI_RIDE_JUMP,
    ACT_R96_YOSHI_RIDE_FLUTTER,
    ACT_R96_YOSHI_RIDE_FALL,
}

-- The rider gets off of Yoshi to open a door which makes Yoshi follow the rider
YOSHI_DOOR_ACTIONS = T{
    ACT_PULLING_DOOR,
    ACT_PUSHING_DOOR,
    ACT_ENTERING_STAR_DOOR,
    ACT_UNLOCKING_KEY_DOOR,
    ACT_UNLOCKING_STAR_DOOR,
}

-- Stays on Yoshi during dialog
YOSHI_DIALOG_ACTIONS = T{
    ACT_READING_AUTOMATIC_DIALOG,
    ACT_READING_NPC_DIALOG,
    ACT_WAITING_FOR_DIALOG,
}

local YOSHI_CARRY_TIMEOUT  = 300
local YOSHI_SUBMERGE_DEPTH = 100

local YOSHI_SPAWN_HATCHED = 1
local YOSHI_SPAWN_CARRIED = 2

-- Riding height per character
local YOSHI_SEAT_OFFSETS = {
    [CT_MARIO]   = -27,
    [CT_LUIGI]   = -20,
    [CT_TOAD]    = 70,
    [CT_WALUIGI] = -120,
    [CT_WARIO]   = -5,
}

-- Egg spawn per area
local YOSHI_EGG_SPOTS = {
    [LEVEL_BOB] = { [1] = { -6027,   128,  5592 } },
    [LEVEL_CCM] = { [1] = {  -904,  2560, -2346 } },
    [LEVEL_WF]  = { [1] = {  3003,   256,  4543 } },
    [LEVEL_BBH] = { [1] = {   700,  -204,  4080 } },
    [LEVEL_LLL] = { [1] = { -3471,   154,  6272 } },
    [LEVEL_SSL] = { [1] = {  5790,    51,  2890 } },
    [LEVEL_SL]  = { [1] = {  4556,  1024,  2795 } },
    [LEVEL_TTM] = { [1] = {   358, -4332,  5692 } },
    [LEVEL_THI] = { [1] = { -3403,   512,   832 }, [2] = { -942, 154, 202 } },
    [LEVEL_RR]  = { [1] = {  2946, -1833,  2107 } },
    [LEVEL_HMC] = { [1] = { -7404,  2161,  6973 } },
    [LEVEL_TTC] = { [1] = {  1702, -4822,  -871 } },
    [LEVEL_CASTLE_GROUNDS] = { [1] = { -1054, 3174, -4382 } },
}

local sMountCooldown = 0
local sYoshiAnims = {}
local sCarry = { level = -1, area = -1, frames = 0, pending = false }
local sEggTimer = 0

-------------
-- Helpers --
-------------

---@param o Object
---@return MarioState?
function yoshi_get_rider(o)
    if o.oYoshiRider < 0 then return nil end
    local index = network_local_index_from_global(o.oYoshiRider)
    if index < 0 or index >= MAX_PLAYERS or not gNetworkPlayers[index].connected then return nil end
    local m = gMarioStates[index]
    if is_player_active(m) == 0 then return nil end
    return m
end

---@param m MarioState
---@return Object?
function yoshi_get_ridden(m)
    local globalIndex = network_global_index_from_local(m.playerIndex)
    local o = obj_get_first_with_behavior_id(id_bhvRender96YoshiRideable)
    while o ~= nil do
        if o.oAction == R96_YOSHI_ACT_RIDDEN and o.oYoshiRider == globalIndex then
            return o
        end
        o = obj_get_next_with_same_behavior_id(o)
    end
    return nil
end

---@param o Object
---@param accel integer
function yoshi_set_anim_speed(o, accel)
    local info = o.header.gfx.animInfo
    if info.animAccel ~= accel then
        info.animAccel = accel
        info.animFrameAccelAssist = info.animFrame << 16
    end
end

---@param o Object
local function yoshi_despawn(o)
    if get_network_player_smallest_global().localIndex ~= 0 then return end
    spawn_mist_particles_with_sound(SOUND_OBJ_DYING_ENEMY1)
    obj_mark_for_deletion(o)
    network_send_object(o, true)
end

---@param m MarioState
local function yoshi_rider_is_hurt(m)
    return m.hurtCounter > 0 or (m.action & ACT_FLAG_INVULNERABLE) ~= 0 or m.health <= 0xFF
end

---@param m MarioState
---@param o Object
---@param airborne boolean
local function yoshi_mount(m, o, airborne)
    m.pos.x = o.oPosX
    m.pos.z = o.oPosZ
    m.faceAngle.y = o.oFaceAngleYaw
    m.riddenObj = o
    m.usedObj = o
    m.interactObj = o
    set_mario_action(m, airborne and ACT_R96_YOSHI_RIDE_FALL or ACT_R96_YOSHI_RIDE_IDLE, 0)
end

-----------
-- Yoshi --
-----------

-- Mount animation
---@param o Object
local function yoshi_start_mount_anim(o)
    sYoshiAnims[o] = { air = false, fluttered = false, oneShot = ANIM_R96_YOSHI_RIDEABLE_IDLE_TRANSITION, oneShotTimer = 12 }
end

---@param o Object
local function bhv_yoshi_rideable_render96_init(o)
    o.oFlags = OBJ_FLAG_SET_FACE_YAW_TO_MOVE_YAW | OBJ_FLAG_UPDATE_GFX_POS_AND_ANGLE
    o.oAnimations = gObjectAnimations.yoshi_seg5_anims_05024100
    cur_obj_init_animation(0)
    o.oGravity = -2.5
    o.oFriction = 0.99
    o.oBuoyancy = 1.4
    o.activeFlags = o.activeFlags | ACTIVE_FLAG_UNK9
    o.hitboxRadius = 50
    o.hitboxHeight = 40
    o.oYoshiBlinkTimer = 0
    o.oYoshiIdleTimer = 0
    o.oYoshiRider = -1
    o.oAction = R96_YOSHI_ACT_IDLE

    local spawnType = o.oBehParams2ndByte
    if spawnType == YOSHI_SPAWN_HATCHED then
        spawn_mist_particles()
        play_sound(SOUND_GENERAL_YOSHI_TALK, o.header.gfx.cameraToObject)
    elseif spawnType == YOSHI_SPAWN_CARRIED then
        o.oAction = R96_YOSHI_ACT_RIDDEN
        o.oYoshiRider = (o.oBehParams >> 8) & 0xFF
        yoshi_start_mount_anim(o)
        spawn_mist_particles()
    end

    network_init_object(o, true, { "oYoshiRider", "oYoshiIdleTimer" })
end

---@param o Object
local function yoshi_update_blink(o)
    if o.oYoshiBlinkTimer ~= 0 then
        o.oYoshiBlinkTimer = o.oYoshiBlinkTimer - 1
    else
        o.oYoshiBlinkTimer = random_linear_offset(30, 60)
    end
    o.oAnimState = (o.oYoshiBlinkTimer <= 4) and 1 or 0
end

---@param o Object
local function yoshi_try_mount(o)
    local m = gMarioStates[0]
    if sMountCooldown > 0 or YOSHI_RIDE_ACTIONS[m.action] or m.riddenObj ~= nil then return end
    if (m.action & ACT_FLAG_AIR) == 0 or (m.action & (ACT_FLAG_SWIMMING_OR_FLYING | ACT_FLAG_INTANGIBLE)) ~= 0 then return end
    if m.vel.y > 0 then return end

    local dx, dz = m.pos.x - o.oPosX, m.pos.z - o.oPosZ
    local dy = m.pos.y - o.oPosY
    if dx * dx + dz * dz > 85 * 85 or dy < 0 or dy > 160 then return end

    o.oAction = R96_YOSHI_ACT_RIDDEN
    o.oYoshiRider = network_global_index_from_local(0)
    o.oYoshiIdleTimer = 0
    o.oForwardVel = 0
    network_send_object(o, true)
    play_sound(SOUND_GENERAL_YOSHI_TALK, o.header.gfx.cameraToObject)
    yoshi_start_mount_anim(o)
    yoshi_mount(m, o, true)
end

---@param o Object
local function yoshi_try_adopt(o)
    for i = 1, MAX_PLAYERS - 1 do
        local m = gMarioStates[i]
        if gNetworkPlayers[i].connected and is_player_active(m) ~= 0 and YOSHI_RIDE_ACTIONS[m.action] then
            local dx, dz = m.pos.x - o.oPosX, m.pos.z - o.oPosZ
            if dx * dx + dz * dz < 120 * 120 and _abs(m.pos.y - o.oPosY) < 120 and yoshi_get_ridden(m) == nil then
                o.oAction = R96_YOSHI_ACT_RIDDEN
                o.oYoshiRider = network_global_index_from_local(i)
                yoshi_start_mount_anim(o)
                o.oYoshiIdleTimer = 0
                return true
            end
        end
    end
    return false
end

---@param o Object
---@param rider MarioState?
local function yoshi_release(o, rider)
    -- Removes the Yoshi left behind after a pipe
    if rider ~= nil and rider.playerIndex == 0 and rider.action == ACT_DISAPPEARED then
        rider.riddenObj = nil
        obj_mark_for_deletion(o)
        network_send_object(o, true)
        return
    end

    local hurt = rider ~= nil and yoshi_rider_is_hurt(rider)
    sYoshiAnims[o] = nil
    o.oYoshiRider = -1
    o.oYoshiIdleTimer = 0
    o.oFaceAnglePitch = 0
    o.oFaceAngleRoll = 0
    yoshi_set_anim_speed(o, 0)
    if hurt then
        o.oAction = R96_YOSHI_ACT_RUN_AWAY
        o.oMoveAngleYaw = rider.faceAngle.y
        o.oForwardVel = 30
        o.oVelY = 30
        play_sound(SOUND_GENERAL_YOSHI_TALK, o.header.gfx.cameraToObject)
    else
        o.oAction = R96_YOSHI_ACT_IDLE
        o.oForwardVel = 0
    end
    if rider ~= nil and rider.playerIndex == 0 then
        if rider.riddenObj == o then rider.riddenObj = nil end
        sMountCooldown = 20
        network_send_object(o, true)
    end
end

---@param o Object
local function yoshi_move(o)
    cur_obj_update_floor_and_walls()
    cur_obj_move_standard(-78)
    if obj_is_on_deadly_floor(o) or o.oPosY + YOSHI_SUBMERGE_DEPTH < find_water_level(o.oPosX, o.oPosZ) then
        yoshi_despawn(o)
        return false
    end
    return true
end

---@param o Object
local function yoshi_push_local_player(o)
    local m = gMarioStates[0]
    if (m.action & ACT_FLAG_AIR) == 0 and not YOSHI_RIDE_ACTIONS[m.action] then
        push_mario_out_of_object(m, o, 2)
    end
end

---@param o Object
local function yoshi_act_idle(o)
    if yoshi_try_adopt(o) then return end
    r96lib.play_anim(o, ANIM_R96_YOSHI_RIDEABLE_IDLE)
    o.oForwardVel = 0
    if not yoshi_move(o) then return end
    yoshi_push_local_player(o)
    yoshi_try_mount(o)
end

---@param o Object
local function yoshi_act_run_away(o)
    if yoshi_try_adopt(o) then return end
    r96lib.play_anim(o, ANIM_R96_YOSHI_RIDEABLE_RUN)
    cur_obj_play_sound_at_anim_range(3, 9, SOUND_GENERAL_YOSHI_WALK)
    o.oForwardVel = 30
    if (o.oMoveFlags & OBJ_MOVE_HIT_WALL) ~= 0 then
        o.oMoveAngleYaw = o.oWallAngle
    elseif (o.oMoveFlags & OBJ_MOVE_HIT_EDGE) ~= 0 then
        o.oMoveAngleYaw = o.oMoveAngleYaw + 0x8000
    end
    if not yoshi_move(o) then return end
    yoshi_push_local_player(o)

    if o.oTimer >= 90 then
        o.oAction = R96_YOSHI_ACT_IDLE
    end
    yoshi_try_mount(o)
end

---@param o Object
---@param rider MarioState
local function yoshi_set_ridden_animation(o, rider)
    local action = YOSHI_DIALOG_ACTIONS[rider.action] and ACT_R96_YOSHI_RIDE_IDLE or rider.action
    local tongueOut = yoshi_tongue_is_out(rider)
    local st = sYoshiAnims[o]
    if st == nil then
        st = { air = false, fluttered = false, oneShot = nil, oneShotTimer = 0 }
        sYoshiAnims[o] = st
    end

    local airborne = action == ACT_R96_YOSHI_RIDE_JUMP or action == ACT_R96_YOSHI_RIDE_FLUTTER or action == ACT_R96_YOSHI_RIDE_FALL
    if action == ACT_R96_YOSHI_RIDE_FLUTTER then st.fluttered = true end
    if st.air and not airborne then
        st.oneShot = st.fluttered and ANIM_R96_YOSHI_RIDEABLE_FLUTTER_LAND or ANIM_R96_YOSHI_RIDEABLE_JUMP_LAND
        st.oneShotTimer = 12
        st.fluttered = false
    end
    st.air = airborne
    if st.oneShotTimer > 0 then st.oneShotTimer = st.oneShotTimer - 1 end

    yoshi_set_anim_speed(o, (tongueOut or action == ACT_R96_YOSHI_RIDE_FLUTTER) and 0x20000 or 0)
    if tongueOut then
        r96lib.play_anim(o, ANIM_R96_YOSHI_RIDEABLE_EAT)
    elseif st.oneShotTimer > 0 and (action == ACT_R96_YOSHI_RIDE_IDLE or action == ACT_R96_YOSHI_RIDE_FALL) then
        r96lib.play_anim(o, st.oneShot)
    elseif action == ACT_R96_YOSHI_RIDE_IDLE then
        r96lib.play_anim(o, ANIM_R96_YOSHI_RIDEABLE_IDLE)
    elseif action == ACT_R96_YOSHI_RIDE_WALK then
        r96lib.play_anim(o, ANIM_R96_YOSHI_RIDEABLE_RUN)
        cur_obj_play_sound_at_anim_range(3, 9, SOUND_GENERAL_YOSHI_WALK)
    elseif action == ACT_R96_YOSHI_RIDE_JUMP and rider.vel.y >= -21 then
        r96lib.play_anim(o, ANIM_R96_YOSHI_RIDEABLE_JUMP)
        if o.header.gfx.animInfo.animFrame >= 4 then
            o.header.gfx.animInfo.animFrame = 4
        end
    elseif action == ACT_R96_YOSHI_RIDE_FLUTTER then
        r96lib.play_anim(o, ANIM_R96_YOSHI_RIDEABLE_FLUTTER)
        o.oAnimState = 1
    elseif st.fluttered then
        r96lib.play_anim(o, ANIM_R96_YOSHI_RIDEABLE_FLUTTER_FALL)
    else
        r96lib.play_anim(o, ANIM_R96_YOSHI_RIDEABLE_JUMP_FALL)
    end
    if tongueOut then
        o.oAnimState = 2
    elseif yoshi_mouth_full(rider) then
        o.oAnimState = 3
    end
end

---@param o Object
local function yoshi_act_ridden(o)
    local rider = yoshi_get_rider(o)

    if rider == nil or not (YOSHI_RIDE_ACTIONS[rider.action] or YOSHI_DOOR_ACTIONS[rider.action] or YOSHI_DIALOG_ACTIONS[rider.action]) then
        if rider == nil or rider.playerIndex == 0 or o.oYoshiIdleTimer >= 4 then
            yoshi_release(o, rider)
        else
            o.oYoshiIdleTimer = o.oYoshiIdleTimer + 1
        end
        return
    end
    o.oYoshiIdleTimer = 0

    -- Yoshi follows the rider through doors
    if YOSHI_DOOR_ACTIONS[rider.action] then
        local dx, dz = rider.pos.x - o.oPosX, rider.pos.z - o.oPosZ
        local dist = math.sqrt(dx * dx + dz * dz)
        if dist > 90 then
            local step = (dist - 90) / dist
            o.oPosX, o.oPosZ = o.oPosX + dx * step, o.oPosZ + dz * step
            o.oMoveAngleYaw = atan2s(dz, dx)
            o.oFaceAngleYaw = o.oMoveAngleYaw
            r96lib.play_anim(o, ANIM_R96_YOSHI_RIDEABLE_RUN)
        else
            r96lib.play_anim(o, ANIM_R96_YOSHI_RIDEABLE_IDLE)
        end
        o.oPosY = rider.pos.y
        o.oVelX, o.oVelY, o.oVelZ, o.oForwardVel = 0, 0, 0, 0
        yoshi_set_anim_speed(o, 0)
        yoshi_start_mount_anim(o)
        return
    end

    o.oPosX, o.oPosY, o.oPosZ = rider.pos.x, rider.pos.y, rider.pos.z
    if o.oPosY + YOSHI_SUBMERGE_DEPTH < find_water_level(o.oPosX, o.oPosZ) then
        yoshi_despawn(o)
        return
    end
    o.oVelX, o.oVelY, o.oVelZ = 0, 0, 0
    o.oForwardVel = 0
    rider.marioObj.header.gfx.pos.y = rider.pos.y + (YOSHI_SEAT_OFFSETS[rider.character.type] or 0)
    o.oMoveAngleYaw = rider.faceAngle.y
    o.oFaceAngleYaw = rider.faceAngle.y
    o.oFaceAnglePitch = 0
    o.oFaceAngleRoll = 0
    yoshi_set_ridden_animation(o, rider)
end

---@param o Object
local function bhv_yoshi_rideable_render96_loop(o)
    yoshi_update_blink(o)
    o.oInteractStatus = 0

    if o.oAction ~= R96_YOSHI_ACT_RIDDEN then
        o.oYoshiIdleTimer = o.oYoshiIdleTimer + 1
        if o.oYoshiIdleTimer >= 600 then
            yoshi_despawn(o)
            return
        end
    end

    if o.oAction == R96_YOSHI_ACT_RIDDEN then
        yoshi_act_ridden(o)
    elseif o.oAction == R96_YOSHI_ACT_RUN_AWAY then
        yoshi_act_run_away(o)
    else
        yoshi_act_idle(o)
    end
end

id_bhvRender96YoshiRideable = r96lib.hook_behavior(nil, true, bhv_yoshi_rideable_render96_init, bhv_yoshi_rideable_render96_loop, OBJ_LIST_PUSHABLE, "YoshiRideable")

---------
-- Egg --
---------

---@param o Object
local function bhv_yoshi_egg_render96_init(o)
    o.oFlags = OBJ_FLAG_UPDATE_GFX_POS_AND_ANGLE
    o.oGravity = -3
    o.oFriction = 1
    o.oBuoyancy = 1.4
    o.hitboxRadius = 64
    o.hitboxHeight = 96
    o.oIntangibleTimer = 0
    r96lib.play_anim(o, ANIM_R96_YOSHI_EGG_IDLE)
    network_init_object(o, true, nil)
end

---@param o Object
local function yoshi_egg_hatch(o)
    local m = gMarioStates[0]
    spawn_sync_object(id_bhvRender96YoshiRideable, E_MODEL_R96_YOSHI_RIDEABLE, o.oPosX, o.oPosY, o.oPosZ, function (yoshi)
        yoshi.oBehParams = YOSHI_SPAWN_HATCHED << 16
        yoshi.oBehParams2ndByte = YOSHI_SPAWN_HATCHED
        yoshi.oMoveAngleYaw = obj_angle_to_object(o, m.marioObj)
        yoshi.oFaceAngleYaw = yoshi.oMoveAngleYaw
    end)
    play_sound(SOUND_GENERAL_YOSHI_TALK, m.marioObj.header.gfx.cameraToObject)
    spawn_triangle_break_particles(20, 138, 0.6, 0)
    obj_mark_for_deletion(o)
    network_send_object(o, true)
end

---@param o Object
local function bhv_yoshi_egg_render96_loop(o)
    cur_obj_update_floor_and_walls()
    cur_obj_move_standard(-78)
    o.oForwardVel = 0

    local m = gMarioStates[0]
    if is_player_active(m) ~= 0 and (m.action & ACT_FLAG_INTANGIBLE) == 0 and obj_check_hitbox_overlap(o, m.marioObj) then
        yoshi_egg_hatch(o)
    end
end

id_bhvRender96YoshiEgg = r96lib.hook_behavior(nil, true, bhv_yoshi_egg_render96_init, bhv_yoshi_egg_render96_loop, OBJ_LIST_GENACTOR, "YoshiEgg")

----------------
-- Egg spawns --
----------------

local function yoshi_egg_unlocked()
    if gNetworkPlayers[0].currLevelNum == LEVEL_CASTLE_GROUNDS then return gMarioStates[0].numStars >= 120 end
    local course = gNetworkPlayers[0].currCourseNum
    if course < COURSE_BOB or course > COURSE_RR then return false end
    local flags = save_file_get_star_flags(get_current_save_file_num() - 1, course - 1)
    return (flags & 0x7F) == 0x7F
end

-- Respawns the egg after it hatches
---@param m MarioState
local function yoshi_egg_update(m)
    if m.playerIndex ~= 0 then return end
    local np = gNetworkPlayers[0]
    local spots = YOSHI_EGG_SPOTS[np.currLevelNum]
    local spot = spots and spots[np.currAreaIndex]
    if spot == nil or not np.currAreaSyncValid or not yoshi_egg_unlocked() then return end

    if obj_get_first_with_behavior_id(id_bhvRender96YoshiEgg) ~= nil then
        sEggTimer = 120
        return
    end
    if sEggTimer > 0 then
        sEggTimer = sEggTimer - 1
        return
    end
    if get_network_player_smallest_global().localIndex == 0 then
        spawn_sync_object(id_bhvRender96YoshiEgg, E_MODEL_R96_YOSHI_EGG, spot[1], spot[2], spot[3], nil)
        sEggTimer = 120
    end
end

------------------
-- Area changes --
------------------

-- Follows the rider through pipes and doors
local function yoshi_carry_sync_valid()
    local np = gNetworkPlayers[0]
    sCarry.pending = sCarry.level == np.currLevelNum
        and sCarry.area ~= np.currAreaIndex
        and sCarry.frames < YOSHI_CARRY_TIMEOUT
    sCarry.frames = 0
    sCarry.level = -1
end

---@param m MarioState
local function yoshi_carry_update(m)
    if m.playerIndex ~= 0 then return end
    if sMountCooldown > 0 then sMountCooldown = sMountCooldown - 1 end

    local np = gNetworkPlayers[0]
    if YOSHI_RIDE_ACTIONS[m.action] and m.riddenObj ~= nil then
        sCarry.level = np.currLevelNum
        sCarry.area = np.currAreaIndex
        sCarry.frames = 0
    else
        sCarry.frames = sCarry.frames + 1
    end

    if not sCarry.pending then return end
    if sCarry.frames > YOSHI_CARRY_TIMEOUT or m.health <= 0xFF then
        sCarry.pending = false
        return
    end

    local group = m.action & ACT_GROUP_MASK
    if group == ACT_GROUP_CUTSCENE or group == ACT_GROUP_SUBMERGED or group == ACT_GROUP_AUTOMATIC
        or (m.action & ACT_FLAG_INTANGIBLE) ~= 0 or not np.currAreaSyncValid then
        return
    end

    sCarry.pending = false
    local airborne = (m.action & ACT_FLAG_AIR) ~= 0
    local yoshi = spawn_sync_object(id_bhvRender96YoshiRideable, E_MODEL_R96_YOSHI_RIDEABLE, m.pos.x, m.pos.y, m.pos.z, function (o)
        o.oBehParams = (YOSHI_SPAWN_CARRIED << 16) | (network_global_index_from_local(0) << 8)
        o.oBehParams2ndByte = YOSHI_SPAWN_CARRIED
        o.oMoveAngleYaw = m.faceAngle.y
        o.oFaceAngleYaw = m.faceAngle.y
    end)
    if yoshi ~= nil then
        yoshi_mount(m, yoshi, airborne)
    end
end

hook_event(HOOK_ON_SYNC_VALID, function ()
    yoshi_carry_sync_valid()
    sEggTimer = 0
end)
hook_event(HOOK_MARIO_UPDATE, yoshi_carry_update)
hook_event(HOOK_MARIO_UPDATE, yoshi_egg_update)
