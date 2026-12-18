local r96lib = require("/lib/r96lib")
require("/constants")

local _sqrt = math.sqrt

------------------------
-- Behavior functions --
------------------------

local WARIO_GREETING = 0
local WARIO_BITE = 1
local WARIO_LOL = 2
local WARIO_DEATH = 3

-- Lip sync per voice clip
local WARIO_MOUTH_FUN   = { 0.00, 3, 0.36, 1, 0.48, 2, 0.76, 0, 1.00, 1, 1.16, 3, 1.28, 0, 1.88, 1, 2.08, 3, 2.40, 2, 2.56, 0, 2.96, 1, 3.08, 2, 3.24, 1, 3.40, 2, 3.48, 1, 3.60, 2, 3.76, 3, 3.84, 0, 4.40, 1, 4.96, 3 }
local WARIO_MOUTH_BITE  = { 0.00, 3, 0.40, 1, 0.64, 0, 0.88, 2, 1.00, 1, 1.48, 0, 1.72, 2, 1.96, 1, 2.68, 0, 2.84, 2, 2.96, 1, 3.68, 0, 3.84, 2, 3.96, 1, 4.56, 3, 4.68, 1, 4.84, 0, 5.08, 2, 5.32, 1, 5.84, 0, 6.00, 2, 6.12, 1, 6.72, 3 }
local WARIO_MOUTH_LAUGH = { 0.00, 1, 0.40, 2, 0.60, 0, 0.88, 1, 1.00, 0, 1.12, 1, 1.16, 0, 1.28, 1, 1.36, 0, 1.48, 1, 1.52, 0, 1.64, 1, 1.72, 0, 1.84, 1, 1.88, 0, 2.00, 1, 2.04, 0, 2.16, 1, 2.24, 0, 2.36, 1, 2.44, 0, 2.56, 1, 2.64, 0, 3.08, 1, 3.52, 3 }
local WARIO_MOUTH_YELL  = { 0.00, 1, 0.56, 0, 1.40, 1, 1.76, 0, 2.88, 1, 3.16, 0, 4.56, 3 }

local WARIO_HEAD_ANIMS = {
    [WARIO_GREETING] = ANIM_R96_WARIO_HEAD_FUN,
    [WARIO_BITE] = ANIM_R96_WARIO_HEAD_BITE,
    [WARIO_LOL] = ANIM_R96_WARIO_HEAD_FUN,
    [WARIO_DEATH] = ANIM_R96_WARIO_HEAD_DIE,
}

local function wario_head_mouth(timeline, seconds)
    local state = timeline[2]
    for i = 1, #timeline, 2 do
        if timeline[i] > seconds then break end
        state = timeline[i + 1]
    end
    return state
end

---@param o Object
local function wario_head_update_mouth(o)
    local timer = o.oAction == o.oPrevAction and o.oTimer or 0
    if o.oAction == WARIO_GREETING then
        o.oAnimState = wario_head_mouth(WARIO_MOUTH_FUN, timer / 30)
    elseif o.oAction == WARIO_LOL then
        o.oAnimState = wario_head_mouth(WARIO_MOUTH_LAUGH, timer / 30)
    elseif o.oAction == WARIO_BITE then
        o.oAnimState = wario_head_mouth(WARIO_MOUTH_BITE, (o.oWarioHeadBiteTimer / 30) % 6.89)
        o.oWarioHeadBiteTimer = o.oWarioHeadBiteTimer + 1
    elseif o.oAction == WARIO_DEATH then
        o.oAnimState = wario_head_mouth(WARIO_MOUTH_YELL, timer / 30)
    else
        o.oAnimState = 3
    end
end

---@param o Object
local function bhv_wario_head_init(o)
    -- set flags
    o.oFlags = (OBJ_FLAG_COMPUTE_ANGLE_TO_MARIO | OBJ_FLAG_COMPUTE_DIST_TO_MARIO | OBJ_FLAG_SET_FACE_YAW_TO_MOVE_YAW | OBJ_FLAG_UPDATE_GFX_POS_AND_ANGLE)

    -- hitbox
    o.oInteractType = INTERACT_SHOCK
    o.oIntangibleTimer = 0
    o.hitboxRadius = 0
    o.hitboxHeight = 0
    o.hurtboxRadius = 50
    o.hurtboxHeight = 60
    o.oDamageOrCoinValue = 4
    o.oWarioHeadBool = 0
    o.oWarioHeadBiteTimer = 0
    o.oAction = -1
end

---@param o Object
local function bhv_wario_head_loop(o)
    local m = nearest_mario_state_to_object(o)
    local player = m.marioObj
    local angleToPlayer = obj_angle_to_object(o, player)

    if o.oWarioHeadBool == 0 then
        o.header.gfx.node.flags = o.header.gfx.node.flags | GRAPH_RENDER_INVISIBLE
        cur_obj_become_intangible()
    end

    -- Grows in before chasing
    if o.oWarioHeadBool == 0 and m.pos.x >= 2000 then
        o.header.gfx.node.flags = o.header.gfx.node.flags & ~GRAPH_RENDER_INVISIBLE
        o.oWarioHeadBool = 1
        cur_obj_scale(0)
        o.oPosY = -800
        audio_stream_play(AUDIO_R96_WARIO_HEAD_FUN, false, 2)
        play_secondary_music(SEQ_EVENT_ENDLESS_STAIRS, 0, 255, 1000)
        o.oAction = WARIO_GREETING
    end
    if o.oAction == WARIO_GREETING and o.oPrevAction == WARIO_GREETING then
        cur_obj_scale(math.min(o.oTimer / 30, 1))
        o.oMoveAngleYaw = angleToPlayer
        -- Chases after his intro line
        if o.oTimer >= 156 then
            cur_obj_become_tangible()
            audio_stream_set_looping(AUDIO_R96_WARIO_HEAD_BITE, true)
            audio_stream_play(AUDIO_R96_WARIO_HEAD_BITE, true, 2)
            o.oWarioHeadBiteTimer = 0
            o.oAction = WARIO_BITE
        end
    end

    -- Stops to laugh when he hits Mario
    if o.oAction == WARIO_BITE and o.oInteractStatus & INT_STATUS_ATTACKED_MARIO ~= 0 then
        audio_stream_pause(AUDIO_R96_WARIO_HEAD_BITE)
        audio_stream_play(AUDIO_R96_WARIO_HEAD_LAUGH, true, 2)
        o.oAction = WARIO_LOL
    elseif o.oAction == WARIO_LOL and o.oTimer >= 108 then
        audio_stream_play(AUDIO_R96_WARIO_HEAD_BITE, false, 2)
        o.oAction = WARIO_BITE
    end

    if o.oAction == WARIO_BITE and m.pos.x >= 604 then
        local dx = player.header.gfx.pos.x - o.oPosX
        local dy = (player.header.gfx.pos.y + 50.0) - o.oPosY
        local dz = player.header.gfx.pos.z - o.oPosZ

        local targetPitch = atan2s(_sqrt((dx * dx) + (dz * dz)), dy)

        obj_turn_toward_object(o, player, 16, 0x1000)
        o.oMoveAnglePitch = approach_s16_symmetric(o.oMoveAnglePitch, targetPitch, 0x1000)
        o.oVelY = sins(o.oMoveAnglePitch) * 30.0
        o.oForwardVel = coss(o.oMoveAnglePitch) * 30.0
        o.oFaceAngleYaw =  angleToPlayer + 0x8000
        -- Flies through walls and floors
        o.oPosX = o.oPosX + o.oForwardVel * sins(o.oMoveAngleYaw)
        o.oPosY = o.oPosY + o.oVelY
        o.oPosZ = o.oPosZ + o.oForwardVel * coss(o.oMoveAngleYaw)
    end

    -- Explodes and shrinks away once Mario reaches the door
    if o.oWarioHeadBool == 1 and m.pos.x < 604 and o.oAction ~= WARIO_DEATH then
        cur_obj_become_intangible()
        audio_stream_stop(AUDIO_R96_WARIO_HEAD_BITE)
        audio_stream_stop(AUDIO_R96_WARIO_HEAD_LAUGH)
        stop_secondary_music(500)
        audio_stream_play(AUDIO_R96_WARIO_HEAD_YELL, false, 2)
        o.oForwardVel, o.oVelY = 0, 0
        o.oAction = WARIO_DEATH
    end
    if o.oAction == WARIO_DEATH and o.oPrevAction == WARIO_DEATH then
        if o.oTimer % 10 == 0 and o.oTimer < 100 then
            spawn_non_sync_object(id_bhvExplosion, E_MODEL_EXPLOSION,
                o.oPosX + math.random(-120, 120), o.oPosY + math.random(-60, 100), o.oPosZ + math.random(-120, 120),
                function (e) e.parentObj = o end)
        end
        -- Tumbles
        if o.oTimer % 10 == 0 then
            o.oAngleVelYaw   = math.random(-0x1800, 0x1800)
            o.oAngleVelPitch = math.random(-0x1800, 0x1800)
            o.oAngleVelRoll  = math.random(-0x1800, 0x1800)
        end
        o.oMoveAngleYaw   = o.oMoveAngleYaw + o.oAngleVelYaw
        o.oFaceAnglePitch = o.oFaceAnglePitch + o.oAngleVelPitch
        o.oFaceAngleRoll  = o.oFaceAngleRoll + o.oAngleVelRoll

        if o.oTimer == 0 then o.oWarioHeadDeathScale = o.header.gfx.scale.x end
        local scale = o.oWarioHeadDeathScale * (1 - o.oTimer / 131)
        cur_obj_scale(math.max(scale, 0))
        if scale <= 0 then obj_mark_for_deletion(o) end
    end
    local anim = WARIO_HEAD_ANIMS[o.oAction]
    if anim then r96lib.play_anim(o, anim) end
    wario_head_update_mouth(o)
   o.oInteractStatus = 0
end

id_bhvWarioHead = r96lib.hook_behavior(nil, false, bhv_wario_head_init, bhv_wario_head_loop, OBJ_LIST_GENACTOR, "WarioHead")

-----------
-- Hooks --
-----------

-- Coming out of the DDD painting doesn't spawn him
local sArmed = false

---@param m MarioState
local function wario_head_spawner(m)
    if m.playerIndex ~= 0 then return end
    local np = gNetworkPlayers[0]
    if np.currLevelNum ~= LEVEL_CASTLE or np.currAreaIndex ~= 3 then
        if sArmed ~= nil then
            audio_stream_stop(AUDIO_R96_WARIO_HEAD_BITE)
            stop_secondary_music(500)
        end
        sArmed = nil
        return
    end
    if m.pos.x < 307 then
        sArmed = true
    elseif sArmed and m.pos.x > 407 and math.abs(m.pos.z - 1997) < 300 then
        sArmed = false
        if math.random(1000) == 1 and obj_get_first_with_behavior_id(id_bhvWarioHead) == nil then
            spawn_non_sync_object(id_bhvWarioHead, E_MODEL_R96_WARIO_HEAD, 5935, -1074, 1997, nil)
        end
    end
end

hook_event(HOOK_MARIO_UPDATE, wario_head_spawner)
hook_event(HOOK_ALLOW_INTERACT, function (m, o)
    if obj_has_behavior_id(o, id_bhvExplosion) == 1 and obj_has_behavior_id(o.parentObj, id_bhvWarioHead) == 1 then return false end
end)
