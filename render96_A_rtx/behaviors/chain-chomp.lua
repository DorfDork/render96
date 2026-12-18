local r96lib = require("/lib/r96lib")
local charSelect = require("/lib/char-select")
require("/constants")

local CHAIN_CHOMP_RELEASED_WARIO = CHAIN_CHOMP_RELEASED_END_CUTSCENE + 1

local CHAIN_CHOMP_SMASH = { id_bhvMessagePanel, id_bhvSignOnWall, id_bhvTree, id_bhvBowlingBall, id_bhvFreeBowlingBall, id_bhvPitBowlingBall }

------------------------
-- Behavior functions --
------------------------

local CHAIN_CHOMP_BITE_FRAMES = { 0, 1, 2, 4, 6, 8, 6, 4, 2, 0, 2, 4, 6, 8, 6, 4, 2, 1, 0 }

---@param m MarioState?
local function is_wario(m)
    return m ~= nil and charSelect.character_get_current_number(m.playerIndex) == CT_WARIO
end

---@param o Object
local function chain_chomp_restore_normal_chain_lengths(o)
    o.oChainChompMaxDistFromPivotPerChainPart = approach_f32(o.oChainChompMaxDistFromPivotPerChainPart, 750 / 5, 4, 4)
    o.oChainChompMaxDistBetweenChainParts = o.oChainChompMaxDistFromPivotPerChainPart
end

---@param o Object
local function chain_chomp_sub_act_turn(o)
    o.oGravity = -4
    chain_chomp_restore_normal_chain_lengths(o)
    obj_move_pitch_approach(0, 0x100)

    local player = nearest_player_to_object(o)
    local angleToPlayer = (player and obj_angle_to_object(o, player)) or 0

    if (o.oMoveFlags & OBJ_MOVE_MASK_ON_GROUND) ~= 0 then
        cur_obj_rotate_yaw_toward(angleToPlayer, 0x400)
        if abs_angle_diff(angleToPlayer, o.oMoveAngleYaw) < 0x800 and player and dist_between_objects(o, player) < 3000 then
            if o.oTimer > 30 then
                if cur_obj_check_anim_frame(0) ~= 0 then
                    cur_obj_reverse_animation()
                    if o.oTimer > 40 then
                        cur_obj_play_sound_2(SOUND_GENERAL_CHAIN_CHOMP2)
                        o.oSubAction = CHAIN_CHOMP_SUB_ACT_LUNGE
                        o.oChainChompMaxDistFromPivotPerChainPart = 900 / 5
                        o.oForwardVel = 140
                        o.oVelY = 20
                        o.oGravity = -4
                        o.oChainChompTargetPitch = obj_get_pitch_from_vel()
                    end
                else
                    o.oTimer = o.oTimer - 1
                end
            else
                o.oForwardVel = 0
            end
        else
            cur_obj_play_sound_2(SOUND_GENERAL_CHAIN_CHOMP1)
            o.oForwardVel = 10
            o.oVelY = 20
        end
    else
        cur_obj_rotate_yaw_toward(angleToPlayer, 0x190)
        o.oTimer = 0
    end
end

---@param o Object
local function chain_chomp_sub_act_lunge(o)
    obj_face_pitch_approach(o.oChainChompTargetPitch, 0x400)

    if o.oForwardVel ~= 0 then
        if o.oChainChompRestrictedByChain ~= 0 then
            o.oForwardVel = 0
            o.oVelY = 0
            o.oChainChompUnk104 = 30
        else
            o.oForwardVel = approach_f32(o.oForwardVel, 0, 3, 3)
        end

        o.oChainChompMaxDistBetweenChainParts = math.min(900 - o.oChainChompDistToPivot, 220) / 220 * o.oChainChompMaxDistFromPivotPerChainPart
        o.oTimer = 0
    else
        cur_obj_rotate_yaw_toward(atan2s(o.oChainChompSegments.posZ, o.oChainChompSegments.posX), 0x1000)

        if o.oChainChompUnk104 ~= 0 then
            o.oChainChompUnk104 = approach_f32(o.oChainChompUnk104, 0, 0.8, 0.8)
        else
            o.oSubAction = CHAIN_CHOMP_SUB_ACT_TURN
        end

        o.oChainChompMaxDistBetweenChainParts = o.oChainChompUnk104
        if get_global_timer() % 2 ~= 0 then
            o.oChainChompMaxDistBetweenChainParts = -o.oChainChompUnk104
        end
    end

    if o.oTimer < 30 then
        cur_obj_reverse_animation()
    end
end

-----------------
-- Chain links --
-----------------

---@param chomp Object
---@param index integer
local function chain_chomp_find_part(chomp, index)
    local part = obj_get_first_with_behavior_id(id_bhvChainChompChainPart)
    while part do
        if part.parentObj == chomp and part.oBehParams2ndByte == index then return part end
        part = obj_get_next_with_same_behavior_id(part)
    end
end

---@param o Object
local function bhv_chain_link_init(o)
    o.oFlags = OBJ_FLAG_UPDATE_GFX_POS_AND_ANGLE
    o.oGraphYOffset = 20
end

---@param o Object
local function bhv_chain_link_loop(o)
    local chomp = o.parentObj
    if chomp == nil or chomp.activeFlags == ACTIVE_FLAG_DEACTIVATED or obj_has_behavior_id(chomp, id_bhvChainChomp) == 0 then
        obj_mark_for_deletion(o)
    end
end

id_bhvRender96ChainLink = r96lib.hook_behavior(nil, false, bhv_chain_link_init, bhv_chain_link_loop, OBJ_LIST_DEFAULT, "ChainLink")

---@param o Object
local function chain_link_set_visible(o, visible)
    if visible then
        o.header.gfx.node.flags = o.header.gfx.node.flags & ~GRAPH_RENDER_INVISIBLE
    else
        o.header.gfx.node.flags = o.header.gfx.node.flags | GRAPH_RENDER_INVISIBLE
    end
end

---@param m MarioState
local function wario_hands_pos(m)
    local hands = m.marioBodyState.heldObjLastPosition
    local hx, hy, hz = hands.x - m.pos.x, hands.y - m.pos.y, hands.z - m.pos.z
    if hx * hx + hy * hy + hz * hz <= 400 * 400 then return hands end
end

---@param handler Object
local function chain_chomp_hands_anchor(handler)
    local m = gMarioStates[handler.heldByPlayerIndex]
    local hands = wario_hands_pos(m)
    local mx, my, mz = m.pos.x - handler.oHomeX, m.pos.y - handler.oHomeY, m.pos.z - handler.oHomeZ
    handler.oHomeX, handler.oHomeY, handler.oHomeZ = m.pos.x, m.pos.y, m.pos.z
    if hands == nil then return nil end
    if mx * mx + my * my + mz * mz > 200 * 200 then mx, my, mz = 0, 0, 0 end
    return { x = hands.x + mx, y = hands.y + my, z = hands.z + mz }
end

---@param chomp Object
local function chain_chomp_update_links(chomp)
    local links = {}
    local link = obj_get_first_with_behavior_id(id_bhvRender96ChainLink)
    while link do
        if link.parentObj == chomp then links[link.oBehParams2ndByte] = link end
        link = obj_get_next_with_same_behavior_id(link)
    end

    local pivot = chomp.parentObj
    local objs = { pivot }
    for i = 1, 4 do objs[6 - i] = chain_chomp_find_part(chomp, i) end
    objs[6] = chomp
    local points = {}
    for i = 1, 6 do
        if objs[i] == nil then
            for _, l in pairs(links) do chain_link_set_visible(l, false) end
            return
        end
        points[i] = { x = objs[i].oPosX, y = objs[i].oPosY, z = objs[i].oPosZ }
    end

    local handler = pivot.usingObj
    local held = handler ~= nil and handler ~= pivot and handler.oHeldState == HELD_HELD
    if held then
        points[1] = chain_chomp_hands_anchor(handler) or points[1]
    end

    local seg, segStart = 1, 0
    local dx, dy, dz = points[2].x - points[1].x, points[2].y - points[1].y, points[2].z - points[1].z
    local segLen = math.sqrt(dx * dx + dy * dy + dz * dz)

    for k = 1, 14 do
        local dist = (held and k or k - 0.5) * 76
        while seg < 6 and dist > segStart + segLen do
            segStart = segStart + segLen
            seg = seg + 1
            if seg < 6 then
                local a, b = points[seg], points[seg + 1]
                dx, dy, dz = b.x - a.x, b.y - a.y, b.z - a.z
                segLen = math.sqrt(dx * dx + dy * dy + dz * dz)
            end
        end

        local l = links[k]
        if seg >= 6 then
            if l then chain_link_set_visible(l, false) end
        else
            local a = points[seg]
            local t = segLen > 0 and (dist - segStart) / segLen or 0
            local x, y, z = a.x + dx * t, a.y + dy * t, a.z + dz * t
            if l == nil then
                l = spawn_non_sync_object(id_bhvRender96ChainLink, E_MODEL_R96_CHAIN_LINK, x, y, z, function (n)
                    n.parentObj = chomp
                    n.oBehParams2ndByte = k
                end)
            end
            if l then
                l.oPosX, l.oPosY, l.oPosZ = x, y, z
                l.oFaceAngleYaw = atan2s(dz, dx)
                l.oFaceAnglePitch = -atan2s(math.sqrt(dx * dx + dz * dz), dy)
                l.oFaceAngleRoll = (k % 2) * 0x4000
                chain_link_set_visible(l, true)
            end
        end
    end
end

---@param o Object
---@param gate Object
local function chain_chomp_touches_gate(o, gate)
    local dx, dz = o.oPosX - gate.oPosX, o.oPosZ - gate.oPosZ
    local yaw = gate.oFaceAngleYaw
    local along = dx * coss(yaw) - dz * sins(yaw)
    local through = dx * sins(yaw) + dz * coss(yaw)
    local dy = o.oPosY - gate.oPosY
    return math.abs(along) < 512 + 100 and math.abs(through) < o.oWallHitboxRadius + 50 and dy > -200 and dy < 640
end

---@param o Object
local function bhv_chain_chomp_render96_loop(o)
    local frame = o.header.gfx.animInfo.animFrame
    o.oSwitchState2 = CHAIN_CHOMP_BITE_FRAMES[frame] or 0

    chain_chomp_update_links(o)

    if o.oChainChompReleaseStatus ~= CHAIN_CHOMP_RELEASED_WARIO then return end

    obj_attack_collided_from_other_object(o)

    if o.oSubAction == CHAIN_CHOMP_SUB_ACT_TURN then
        chain_chomp_sub_act_turn(o)
    elseif o.oSubAction == CHAIN_CHOMP_SUB_ACT_LUNGE then
        chain_chomp_sub_act_lunge(o)
    end

    cur_obj_become_tangible()
    local gate = o.oChainChompHitGate == 0 and obj_get_nearest_object_with_behavior_id(o, id_bhvChainChompGate)
    if gate then gate.oCollisionDistance = 10000 end

    if o.oSubAction == CHAIN_CHOMP_SUB_ACT_LUNGE then
        -- Only a thrown chomp breaks the gate
        if gate and o.oChainChompThrown ~= 0 and chain_chomp_touches_gate(o, gate) then
            o.oChainChompHitGate = 1
        end
        if o.oMoveFlags & OBJ_MOVE_HIT_WALL ~= 0 then
            o.oForwardVel = 0
        end
    end
    if o.oSubAction ~= CHAIN_CHOMP_SUB_ACT_LUNGE or o.oForwardVel == 0 then
        o.oChainChompThrown = 0
    end
end

id_bhvRender96ChainChomp = r96lib.hook_behavior(id_bhvChainChomp, false, nil, bhv_chain_chomp_render96_loop)

---@param post Object
function chain_chomp_render96_check_release(post)
    local chomp = obj_get_nearest_object_with_behavior_id(post, id_bhvChainChomp)
    if not chomp or obj_get_nearest_object_with_behavior_id(chomp, id_bhvWoodenPost) ~= post then return end
    if chomp.oChainChompReleaseStatus ~= CHAIN_CHOMP_RELEASED_TRIGGER_CUTSCENE then return end
    if not is_wario(nearest_mario_state_to_object(post)) then return end

    chomp.oChainChompReleaseStatus = CHAIN_CHOMP_RELEASED_WARIO
    chomp.oWallHitboxRadius = 200
    chomp.oDragStrength = 5
    chomp.oGravity = -4
    chomp.oAction = CHAIN_CHOMP_ACT_MOVE
    chomp.oChainChompHitGate = 0
end

--------------------
-- Chain grabbing --
--------------------

---@param o Object
local function bhv_chain_chomp_part_render96_loop(o)
    if o.oBehParams2ndByte ~= CHAIN_CHOMP_CHAIN_PART_BP_PIVOT then
        o.header.gfx.node.flags = o.header.gfx.node.flags | GRAPH_RENDER_INVISIBLE
        return
    end

    local grabHandler = o.usingObj
    if grabHandler == nil or grabHandler == o then
        o.usingObj = nil
        grabHandler = nil

        local other = obj_get_first_with_behavior_id(id_bhvRender96ChainChompGrabHandler)
        while other do
            if other.usingObj == o then
                grabHandler = other
                break
            end
            other = obj_get_next_with_same_behavior_id(other)
        end

        if grabHandler == nil then
            if o.parentObj.oChainChompReleaseStatus ~= CHAIN_CHOMP_RELEASED_WARIO then return end
            local m = nearest_mario_state_to_object(o)
            if not m or m.playerIndex ~= 0 then return end
            grabHandler = spawn_sync_object(id_bhvRender96ChainChompGrabHandler, E_MODEL_R96_CHAIN_LINK, o.oPosX, o.oPosY, o.oPosZ, nil)
            if not grabHandler then return end
            grabHandler.usingObj = o
        end
        o.usingObj = grabHandler
    end

    if grabHandler.oHeldState ~= HELD_FREE then
        obj_copy_pos(o, grabHandler)
    end
end

id_bhvRender96ChainChompChainPart = r96lib.hook_behavior(id_bhvChainChompChainPart, false, nil, bhv_chain_chomp_part_render96_loop)

---@param o Object
local function chain_chomp_smashes(o)
    for _, bhv in ipairs(CHAIN_CHOMP_SMASH) do
        if obj_has_behavior_id(o, bhv) ~= 0 then return true end
    end
    return false
end

---@param chomp Object
---@param handler Object
local function chain_chomp_attack_touched(chomp, handler)
    for _, other in ipairs(r96lib.get_touching_objects(chomp)) do
        if obj_has_behavior_id(other, id_bhvKingBobomb) ~= 0 then
            -- Throws King Bob-omb like a player would
            if other.oHeldState == HELD_FREE and (other.oAction == 1 or other.oAction == 2) then
                other.oMoveAngleYaw = obj_angle_to_object(chomp, other)
                other.oHeldState = HELD_THROWN
            end
        elseif chain_chomp_smashes(other) then
            spawn_non_sync_object(id_bhvMistParticleSpawner, E_MODEL_MIST, other.oPosX, other.oPosY, other.oPosZ, nil)
            obj_spawn_particles(other.oPosX, other.oPosY + 100, other.oPosZ, 30, E_MODEL_DIRT_ANIMATION, 3.0, 4, 25, 18)
            play_sound(SOUND_GENERAL_BREAK_BOX, other.header.gfx.cameraToObject)
            obj_mark_for_deletion(other)
        elseif other ~= handler then
            r96lib.attack_object(other)
        end
    end
end

---@param o Object
local function bhv_chain_chomp_grab_handler_init(o)
    obj_set_hitbox(o, {
        interactType  = INTERACT_GRABBABLE,
        radius        = 50,
        height        = 100,
        hurtboxRadius = 50,
        hurtboxHeight = 100,
    })
    o.oFlags = o.oFlags | OBJ_FLAG_HOLDABLE
    o.header.gfx.node.flags = o.header.gfx.node.flags | GRAPH_RENDER_INVISIBLE

    network_init_object(o, true, {})
end

---@param o Object
local function bhv_chain_chomp_grab_handler_loop(o)
    if o.usingObj == nil or o.usingObj == o or o.usingObj.parentObj == nil then
        o.usingObj = nil
        local maxDist = 99999
        local pivot = obj_get_first_with_behavior_id(id_bhvChainChompChainPart)
        while pivot do
            if pivot.oBehParams2ndByte == CHAIN_CHOMP_CHAIN_PART_BP_PIVOT then
                local dist = dist_between_objects(o, pivot)
                if dist < maxDist then
                    o.usingObj = pivot
                    maxDist = dist
                end
            end
            pivot = obj_get_next_with_same_behavior_id(pivot)
        end
        if o.usingObj == nil then return end
    end

    local m = gMarioStates[o.heldByPlayerIndex]
    local chomp = o.usingObj.parentObj

    if m and o.oHeldState == HELD_HELD then
        if o.heldByPlayerIndex == 0 and m.marioObj.oTimer < 30 then return end

        cur_obj_become_intangible()

        local hands = wario_hands_pos(m)
        if hands then
            o.oPosX, o.oPosY, o.oPosZ = hands.x, hands.y, hands.z
        else
            obj_copy_pos(o, m.marioObj)
        end
        chomp.oChainChompReleaseStatus = CHAIN_CHOMP_NOT_RELEASED
        chomp.oSubAction = CHAIN_CHOMP_SUB_ACT_TURN
        chomp.oTimer = 0

        if m.action == ACT_R96_WARIO_SWING_FLING_START or m.action == ACT_R96_WARIO_SWING_FLING_HELD then
            -- Swings the chomp around Wario
            local yaw = m.faceAngle.y
            chomp.oPosX = m.pos.x + 700 * sins(yaw)
            chomp.oPosY = m.pos.y + 50
            chomp.oPosZ = m.pos.z + 700 * coss(yaw)
            chomp.oForwardVel = 0
            chomp.oVelY = 0
            chomp.oMoveAngleYaw = yaw
            chomp.oFaceAngleYaw = yaw
            vec3f_set(chomp.header.gfx.pos, chomp.oPosX, chomp.oPosY, chomp.oPosZ)

            for i = 1, 4 do
                local part = chain_chomp_find_part(chomp, i)
                if part then
                    local t = (5 - i) / 5
                    part.oPosX = o.oPosX + (chomp.oPosX - o.oPosX) * t
                    part.oPosY = o.oPosY + (chomp.oPosY - o.oPosY) * t
                    part.oPosZ = o.oPosZ + (chomp.oPosZ - o.oPosZ) * t
                end
            end
        else
            chomp.oMoveAngleYaw = obj_angle_to_object(m.marioObj, chomp)
            if chomp.oVelY < -50 and chomp.oPosY < m.floorHeight then
                chomp.oVelY = 50
            end
        end
    else
        cur_obj_become_tangible()
        chomp.oChainChompReleaseStatus = CHAIN_CHOMP_RELEASED_WARIO
        if o.oHeldState == HELD_THROWN then
            cur_obj_play_sound_2(SOUND_GENERAL_CHAIN_CHOMP2)
            chomp.oSubAction = CHAIN_CHOMP_SUB_ACT_LUNGE
            chomp.oChainChompMaxDistFromPivotPerChainPart = 900 / 5
            chomp.oMoveAngleYaw = o.oMoveAngleYaw
            chomp.oFaceAngleYaw = o.oMoveAngleYaw
            chomp.oForwardVel = 200
            chomp.oChainChompThrown = 1
            chomp.oVelY = 40
            chomp.oGravity = -4
            chomp.oChainChompTargetPitch = -0x1000
            chomp.oChainChompRestrictedByChain = 0
        end
        spawn_non_sync_object(id_bhvSparkleSpawn, E_MODEL_NONE, o.oPosX, o.oPosY, o.oPosZ, nil)

        o.oHeldState = HELD_FREE
        obj_copy_pos(o, o.usingObj)
    end
    chain_chomp_attack_touched(chomp, o)
    o.oInteractStatus = 0
end

id_bhvRender96ChainChompGrabHandler = r96lib.hook_behavior(nil, false, bhv_chain_chomp_grab_handler_init, bhv_chain_chomp_grab_handler_loop, OBJ_LIST_GENACTOR, "ChainChompGrabHandler")

---@param m MarioState
---@param o Object
hook_event(HOOK_ALLOW_INTERACT, function (m, o)
    if obj_has_behavior_id(o, id_bhvRender96ChainChompGrabHandler) ~= 0 and not is_wario(m) then return false end
end)
