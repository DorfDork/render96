local r96lib = require("/lib/r96lib")
local charSelect = require("/lib/char-select")
require("/constants")

local WARDROBE_ACT_IDLE    = 0
local WARDROBE_ACT_OPENING = 1
local WARDROBE_ACT_OPEN    = 2
local WARDROBE_ACT_CLOSING = 3

local sWardrobe = nil
local sMenuSeen = false

---@param o Object
local function wardrobe_face_away_from_wall(o)
    local bestDist, bestYaw = math.huge, nil
    for yaw = 0, 0xF000, 0x1000 do
        local dx, dz = sins(yaw) * 1000, coss(yaw) * 1000
        local hit = collision_find_surface_on_ray(o.oPosX, o.oPosY + 100, o.oPosZ, dx, 0, dz)
        if hit ~= nil and hit.surface ~= nil then
            local hx, hz = hit.hitPos.x - o.oPosX, hit.hitPos.z - o.oPosZ
            local dist = hx * hx + hz * hz
            local normal = hit.surface.normal
            if dist < bestDist and (normal.x ~= 0 or normal.z ~= 0) then
                bestDist, bestYaw = dist, atan2s(normal.z, normal.x)
            end
        end
    end
    if bestYaw ~= nil then
        o.oFaceAngleYaw = bestYaw
        o.oMoveAngleYaw = bestYaw
    end
end

---@param o Object
local function bhv_wardrobe_init(o)
    o.oFlags = OBJ_FLAG_UPDATE_GFX_POS_AND_ANGLE
    obj_set_hitbox(o, {
        interactType  = INTERACT_TEXT,
        downOffset    = 0,
        radius        = 120,
        height        = 300,
        hurtboxRadius = 120,
        hurtboxHeight = 300,
    })
    wardrobe_face_away_from_wall(o)
    r96lib.play_anim(o, ANIM_R96_WARDROBE_IDLE)
end

local function wardrobe_menu_done()
    local open = charSelect.is_menu_open()
    if open and not sMenuSeen then
        local m = gMarioStates[0]
        m.faceAngle.y = obj_angle_to_object(sWardrobe, m.marioObj)
        sMenuSeen = true
    end
    return (sMenuSeen and not open) or (not sMenuSeen and sWardrobe.oTimer > 30)
end

---@param o Object
local function bhv_wardrobe_loop(o)
    if o.oAction == WARDROBE_ACT_IDLE then
        r96lib.play_anim(o, ANIM_R96_WARDROBE_IDLE)
    elseif o.oAction == WARDROBE_ACT_OPENING then
        r96lib.play_anim(o, ANIM_R96_WARDROBE_OPEN)
        if o.oTimer >= 25 then
            sMenuSeen = false
            set_mario_action(gMarioStates[0], ACT_IDLE, 0)
            charSelect.set_menu_open(true)
            o.oAction = WARDROBE_ACT_OPEN
        end
    elseif o.oAction == WARDROBE_ACT_OPEN then
        if sWardrobe ~= o or wardrobe_menu_done() then o.oAction = WARDROBE_ACT_CLOSING end
    elseif o.oAction == WARDROBE_ACT_CLOSING then
        if o.oTimer < 7 then return end
        r96lib.play_anim(o, ANIM_R96_WARDROBE_CLOSE)
        if o.oTimer >= 19 then
            if sWardrobe == o then sWardrobe = nil end
            o.oAction = WARDROBE_ACT_IDLE
        end
    end
end

id_bhvRender96Wardrobe = r96lib.hook_behavior(nil, false, bhv_wardrobe_init, bhv_wardrobe_loop, OBJ_LIST_GENACTOR, "Wardrobe")

---@param m MarioState
local function wardrobe_before_mario_update(m)
    if m.playerIndex ~= 0 or sWardrobe ~= nil or charSelect.set_menu_open == nil then return end
    if m.controller.buttonPressed & B_BUTTON == 0 or m.action & (ACT_FLAG_STATIONARY | ACT_FLAG_MOVING) == 0 then return end

    local o = obj_get_nearest_object_with_behavior_id(m.marioObj, id_bhvRender96Wardrobe)
    if o == nil or o.oAction ~= WARDROBE_ACT_IDLE or dist_between_objects(m.marioObj, o) > 250 then return end
    if math.abs(math.s16(obj_angle_to_object(m.marioObj, o) - m.faceAngle.y)) > 0x3000 then return end

    m.controller.buttonPressed = m.controller.buttonPressed & ~B_BUTTON
    m.input = m.input & ~INPUT_B_PRESSED
    set_mario_action(m, ACT_IDLE, 0)
    sWardrobe = o
    o.oAction = WARDROBE_ACT_OPENING
end

hook_event(HOOK_BEFORE_MARIO_UPDATE, wardrobe_before_mario_update)
hook_event(HOOK_ON_LEVEL_INIT, function () sWardrobe = nil end)

charSelect.hook_allow_menu_open(function () return sWardrobe ~= nil end)
