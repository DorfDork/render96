local r96lib = require("/lib/r96lib")
local o2oint = require("/lib/o2oint")
require("/constants")

local _abs  = math.abs
local _max  = math.max
local _min  = math.min
local _sqrt = math.sqrt
local _floor = math.floor

local YOSHI_TONGUE_RANGE = 1100

local TEX_YOSHI_TARGET = get_texture_info("yoshi_target")

local sTongues = {}
local sBulletBursts = {}

local yoshi_coin_pop

------------------
-- Swallowables --
------------------

local function loot_coins(o)
    local coins = o.oNumLootCoins
    if coins < 0 then return 5, true end
    return coins, false
end

local EXCLAMATION_BOX_CAPS  = {
    [0] = { flag = MARIO_WING_CAP,   time = 1800, music = SEQ_EVENT_POWERUP,   model = "WING" },
    [1] = { flag = MARIO_METAL_CAP,  time = 600,  music = SEQ_EVENT_METAL_CAP, model = "METAL" },
    [2] = { flag = MARIO_VANISH_CAP, time = 600,  music = SEQ_EVENT_POWERUP,   model = "PLAIN", opacity = 100 },
}

local CAP_MODELS = {
    [CT_MARIO]   = { WING = E_MODEL_MARIOS_WING_CAP,   METAL = E_MODEL_MARIOS_METAL_CAP,   PLAIN = E_MODEL_MARIOS_CAP },
    [CT_LUIGI]   = { WING = E_MODEL_LUIGIS_WING_CAP,   METAL = E_MODEL_LUIGIS_METAL_CAP,   PLAIN = E_MODEL_LUIGIS_CAP },
    [CT_TOAD]    = { WING = E_MODEL_TOADS_WING_CAP,    METAL = E_MODEL_TOADS_METAL_CAP,    PLAIN = E_MODEL_TOADS_CAP },
    [CT_WALUIGI] = { WING = E_MODEL_WALUIGIS_WING_CAP, METAL = E_MODEL_WALUIGIS_METAL_CAP, PLAIN = E_MODEL_WALUIGIS_CAP },
    [CT_WARIO]   = { WING = E_MODEL_WARIOS_WING_CAP,   METAL = E_MODEL_WARIOS_METAL_CAP,   PLAIN = E_MODEL_WARIOS_CAP },
}
local EXCLAMATION_BOX_COINS = { [4] = 1, [5] = 3, [6] = 10 }
local EXCLAMATION_BOX_STARS = { [8] = 0, [10] = 1, [11] = 2, [12] = 3, [13] = 4, [14] = 5 }

---@param m MarioState
local function cap_models(m)
    return CAP_MODELS[m.character.type] or CAP_MODELS[CT_MARIO]
end

---@param m MarioState
---@param cap table
local function yoshi_give_cap(m, cap)
    yoshi_coin_pop(m, 1, cap_models(m)[cap.model], cap.opacity)
    m.flags = (m.flags & ~MARIO_CAP_IN_HAND) | MARIO_CAP_ON_HEAD | cap.flag
    if cap.time > m.capTimer then m.capTimer = cap.time end
    play_sound(SOUND_MENU_STAR_SOUND, m.marioObj.header.gfx.cameraToObject)
    play_character_sound(m, CHAR_SOUND_HERE_WE_GO)
    play_cap_music((4 << 8) | cap.music)
end

---@param cap table
local function cap_reward(cap)
    return function (m) yoshi_give_cap(m, cap) end
end

---@param m MarioState
local function yoshi_give_normal_cap(m)
    yoshi_coin_pop(m, 1, cap_models(m).PLAIN)
    m.flags = (m.flags & ~MARIO_CAP_IN_HAND) | MARIO_NORMAL_CAP | MARIO_CAP_ON_HEAD
    save_file_clear_flags(SAVE_FLAG_CAP_ON_GROUND | SAVE_FLAG_CAP_ON_KLEPTO | SAVE_FLAG_CAP_ON_UKIKI | SAVE_FLAG_CAP_ON_MR_BLIZZARD)
    play_sound(SOUND_MENU_STAR_SOUND, m.marioObj.header.gfx.cameraToObject)
end

---@param m MarioState
local function yoshi_give_1up(m)
    yoshi_coin_pop(m, 1, E_MODEL_1UP)
    m.numLives = m.numLives + 1
    play_sound(SOUND_GENERAL_COLLECT_1UP, m.marioObj.header.gfx.cameraToObject)
end

---@param o Object
local function exclamation_box_reward(o)
    local id = o.oBehParams2ndByte
    if EXCLAMATION_BOX_CAPS[id] ~= nil then
        return cap_reward(EXCLAMATION_BOX_CAPS[id])
    elseif id == 7 or id == 9 then
        return yoshi_give_1up
    elseif EXCLAMATION_BOX_STARS[id] ~= nil then
        local star = EXCLAMATION_BOX_STARS[id]
        return function (m) bhv_spawn_star_no_level_exit(m.marioObj, star, 1) end
    elseif id == 3 then
        local item = {
            bhv       = id_bhvKoopaShell,
            model     = E_MODEL_KOOPA_SHELL,
            behParams = 0,
            spawnX    = o.oPosX,
            spawnY    = o.oPosY,
            spawnZ    = o.oPosZ,
            parent    = 0,
            subtype   = 0,
        }
        return function (m) yoshi_mouth_fill(m, item) end
    end
    return nil
end

---@param o Object
local function yoshi_kill(o)
    if o.oHealth < 0 then
        o.header.gfx.node.flags = o.header.gfx.node.flags | GRAPH_RENDER_INVISIBLE
        o.oIntangibleTimer = -1
    else
        obj_mark_for_deletion(o)
    end
end

---@param o Object
local function boo_inside_coin(o)
    local coin = obj_get_first_with_behavior_id(id_bhvCoinInsideBoo)
    while coin ~= nil do
        if coin.parentObj == o then return coin end
        coin = obj_get_next_with_same_behavior_id(coin)
    end
    return nil
end

-- Blue coin in Big Boo's Haunt
---@param o Object
local function boo_coins(o)
    if boo_inside_coin(o) == nil then return 0, false end
    if gNetworkPlayers[0].currLevelNum == LEVEL_BBH then return 5, true end
    return 1, false
end

---@param o Object
local function boo_swallow(o)
    local coin = boo_inside_coin(o)
    if coin ~= nil then obj_mark_for_deletion(coin) end
    o.header.gfx.node.flags = o.header.gfx.node.flags & ~GRAPH_RENDER_ACTIVE
    o.oIntangibleTimer = -1
    o.oAction = 3
    o.oPrevAction = 3
    o.oTimer = 31
end

local YOSHI_SWALLOWABLES = {
    -- Small enemies
    { bhv = id_bhvGoomba, enemy = true,
        allow = function (o) return o.oGoombaSize ~= GOOMBA_SIZE_HUGE end,
        swallow = function (o)
            local p = o.parentObj
            if p ~= nil and p ~= o then
                local flag = o.oBehParams2ndByte & GOOMBA_BP_TRIPLET_FLAG_MASK
                set_object_respawn_info_bits(p, flag >> 2)
                p.oBehParams = p.oBehParams | (flag << 6)
            end
            yoshi_kill(o)
        end,
    },
    { bhv = id_bhvKoopa, enemy = true, allow = function (o)
        return o.oBehParams2ndByte ~= KOOPA_BP_KOOPA_THE_QUICK_BOB and o.oBehParams2ndByte ~= KOOPA_BP_KOOPA_THE_QUICK_THI
    end },
    { bhv = id_bhvBobomb, mouth = true },
    { bhv = id_bhvScuttlebug, enemy = true,
        swallow = function (o)
            if o.parentObj ~= nil and o.parentObj ~= o then o.parentObj.oScuttlebugSpawnerUnk88 = 1 end
            yoshi_kill(o)
        end,
    },
    { bhv = id_bhvSkeeter,  enemy = true },
    { bhv = id_bhvFlyGuy,   enemy = true },
    { bhv = id_bhvSnufit,   enemy = true, bullet = true },
    { bhv = id_bhvMrI, enemy = true,
        -- Spat out as its own shot
        bubble = function (o) return o.oBehParams2ndByte == 1 and id_bhvRender96MrIFireParticle or id_bhvRender96MrIParticle end,
        coins = function (o) if o.oBehParams2ndByte == 1 then return 0, false end return 5, true end,
        swallow = function (o)
            o.header.gfx.node.flags = o.header.gfx.node.flags & ~GRAPH_RENDER_ACTIVE
            o.oIntangibleTimer = -1
            o.oAction = R96_MR_I_ACT_DEAD
        end,
    },
    -- Spat back out
    { bhv = id_bhvRender96MrIParticle,     bubble = function () return id_bhvRender96MrIParticle end },
    { bhv = id_bhvRender96MrIFireParticle, bubble = function () return id_bhvRender96MrIFireParticle end },
    -- Amps normally don't die so instead they shock Yoshi and the rider
    { bhv = id_bhvCirclingAmp, shock = true },
    { bhv = id_bhvHomingAmp,   shock = true },
    { bhv = id_bhvFireSpitter, burn = true },
    { bhv = id_bhvMontyMole, enemy = true,
        swallow = r96lib.attack_object,
    },
    { bhv = id_bhvSmallBully,      mouth = true },
    { bhv = id_bhvSmallChillBully, mouth = true },
    { bhv = id_bhvSwoop,    enemy = true },
    { bhv = id_bhvSpindrift, enemy = true },
    { bhv = id_bhvBoo,           enemy = true, coins = boo_coins, swallow = boo_swallow },
    { bhv = id_bhvGhostHuntBoo,  enemy = true, coins = boo_coins, swallow = boo_swallow },
    { bhv = id_bhvMerryGoRoundBoo, enemy = true, coins = boo_coins, swallow = boo_swallow },
    { bhv = id_bhvMoneybag, enemy = true },
    { bhv = id_bhvSpiny,    enemy = true, spinyBall = true, coins = function () return 0, false end },
    { bhv = id_bhvEnemyLakitu, enemy = true,
        swallow = function (o)
            o.prevObj = nil
            yoshi_kill(o)
        end,
    },
    -- Yoshi's tongue acts like an attack like mario
    { bhv = id_bhvKlepto, hit = true },
    { bhv = id_bhvFlyingBookend, enemy = true },
    { bhv = id_bhvMrBlizzard, enemy = true,
        coins = function (o) return (o.oBehParams & 0xFF00) == 0 and o.oNumLootCoins or 0 end,
        swallow = function (o)
            set_object_respawn_info_bits(o, 1)
            -- Drops Mario's cap
            if o.oAnimState ~= 0 then
                local m = gMarioStates[0]
                m.cap = m.cap & ~SAVE_FLAG_CAP_ON_MR_BLIZZARD
                spawn_non_sync_object(id_bhvNormalCap, cap_models(m).PLAIN, o.oPosX, o.oPosY + 105, o.oPosZ, function (cap)
                    cap.globalPlayerIndex = o.globalPlayerIndex
                    cap.oMoveAngleYaw = o.oFaceAngleYaw
                    cap.oForwardVel = 10
                end)
                o.oAnimState = 0
            end
            o.prevObj = nil
            o.oMrBlizzardHeldObj = nil
            o.oIntangibleTimer = -1
            o.oMrBlizzardScale = 0
            o.oMrBlizzardDizziness = 0x4001
            o.oMrBlizzardChangeInDizziness = 0
            o.oAction = MR_BLIZZARD_ACT_DEATH
            o.oPrevAction = MR_BLIZZARD_ACT_DEATH
            o.oTimer = 31
        end,
    },
    { bhv = id_bhvRender96Blargg, enemy = true, flames = true,
        swallow = function (o)
            o.header.gfx.node.flags = o.header.gfx.node.flags & ~GRAPH_RENDER_ACTIVE
            o.oIntangibleTimer = -1
            o.oAction = R96_BLARGG_ACT_DEAD
        end,
    },
    { bhv = id_bhvPokeyBodyPart, enemy = true,
        coins = function (o) if o.oBehParams2ndByte == 0 then return 5, true end return 0, false end,
        swallow = function (o)
            local p = o.parentObj
            if p ~= nil and p ~= o then
                p.oPokeyNumAliveBodyParts = p.oPokeyNumAliveBodyParts - 1
                if o.oBehParams2ndByte == 0 then p.oPokeyHeadWasKilled = 1 end
                p.oPokeyAliveBodyPartFlags = p.oPokeyAliveBodyPartFlags & ~(1 << o.oBehParams2ndByte)
            end
            obj_mark_for_deletion(o)
        end,
    },
    -- Respawns after being eaten
    { bhv = id_bhvPiranhaPlant, enemy = true,
        coins = function (o) if o.oNumLootCoins >= 5 then return 5, true end return 0, false end,
        swallow = function (o)
            stop_secondary_music(50)
            o.oPiranhaPlantScale = 0
            obj_scale(o, 0)
            o.oIntangibleTimer = -1
            o.oAction = PIRANHA_PLANT_ACT_WAIT_TO_RESPAWN
        end,
    },
    { bhv = id_bhvFirePiranhaPlant, enemy = true,
        coins = function (o) return (o.oBehParams & 0xFF0000) ~= 0 and o.oNumLootCoins or 0, false end,
        swallow = function (o)
            if (o.oBehParams & 0xFF0000) ~= 0 then o.oHealth = 0 end
            o.oFirePiranhaPlantScale = 0
            o.oFirePiranhaPlantDeathSpinTimer = 0
            obj_scale(o, 0)
            o.oIntangibleTimer = -1
            o.oAction = FIRE_PIRANHA_PLANT_ACT_HIDE
        end,
    },
    -- Can't be eaten while holding Mario
    { bhv = id_bhvChuckya, mouth = true, allow = function (o) return o.oAction == 0 end },

    { bhv = id_bhvYellowCoin },
    { bhv = id_bhvMovingYellowCoin },
    { bhv = id_bhvSingleCoinGetsSpawned },
    { bhv = id_bhvCoinFormationSpawn },
    { bhv = id_bhvMovingBlueCoin },
    { bhv = id_bhvBlueCoinSliding },
    { bhv = id_bhvBlueCoinJumping },
    { bhv = id_bhvHiddenBlueCoin },
    { bhv = id_bhvRedCoin },
    { bhv = id_bhv1Up },
    { bhv = id_bhv1upWalking },
    { bhv = id_bhv1upRunningAway },
    { bhv = id_bhv1upSliding },
    { bhv = id_bhv1upJumpOnApproach },
    { bhv = id_bhvHidden1up },
    { bhv = id_bhvHidden1upInPole },
    { bhv = id_bhvStar },
    { bhv = id_bhvStarSpawnCoordinates },
    { bhv = id_bhvSpawnedStar },
    { bhv = id_bhvSpawnedStarNoLevelExit },
    { bhv = id_bhvLuigiKeys },
    { bhv = id_bhvSixGoldenCoin },

    { bhv = id_bhvKoopaShell, mouth = true, allow = function (o) return o.oAction ~= 1 end },

    -- Small NPCs stay in the mouth
    { bhv = id_bhvSmallPenguin, mouth = true },
    { bhv = id_bhvUnused20E0,   mouth = true },
    { bhv = id_bhvUkiki,        mouth = true },
    { bhv = id_bhvMips,         mouth = true },

    -- Caps
    { bhv = id_bhvNormalCap, eat = true, noEgg = true, reward = function () return yoshi_give_normal_cap end },
    { bhv = id_bhvWingCap,   eat = true, noEgg = true, reward = function () return cap_reward(EXCLAMATION_BOX_CAPS[0]) end },
    { bhv = id_bhvMetalCap,  eat = true, noEgg = true, reward = function () return cap_reward(EXCLAMATION_BOX_CAPS[1]) end },
    { bhv = id_bhvVanishCap, eat = true, noEgg = true, reward = function () return cap_reward(EXCLAMATION_BOX_CAPS[2]) end },

    { bhv = id_bhvWaterBomb,
        swallow = function (o)
            local p = o.parentObj
            if p ~= nil and obj_has_behavior_id(p, id_bhvWaterBombSpawner) == 1 then p.oWaterBombSpawnerBombActive = 0 end
            o.oAction = WATER_BOMB_ACT_EXPLODE
            obj_mark_for_deletion(o)
        end,
    },
    { bhv = id_bhvBowlingBall, eat = true },
    { bhv = id_bhvPitBowlingBall, eat = true },

    -- Signs
    { bhv = id_bhvMessagePanel, eat = true },
    { bhv = id_bhvSignOnWall, eat = true },

    -- Breakable boxes
    { bhv = id_bhvBreakableBox,      box = true },
    { bhv = id_bhvBreakableBoxSmall, box = true, coins = function () return 3 end },
    { bhv = id_bhvJumpingBox,        box = true },
    { bhv = id_bhvExclamationBox,    box = true,
        allow = function (o)
            local id = o.oBehParams2ndByte
            return o.oAction == 2 and (EXCLAMATION_BOX_COINS[id] ~= nil or exclamation_box_reward(o) ~= nil)
        end,
        coins = function (o) return EXCLAMATION_BOX_COINS[o.oBehParams2ndByte] or 0 end,
        reward = exclamation_box_reward,
        swallow = function (o)
            -- Only cap boxes respawn
            o.header.gfx.node.flags = o.header.gfx.node.flags & ~GRAPH_RENDER_ACTIVE
            if EXCLAMATION_BOX_CAPS[o.oBehParams2ndByte] ~= nil then
                o.oAction = 5
            else
                o.oAction = 6
                o.oIntangibleTimer = -1
            end
        end,
    },
}

-- Held in the mouth until spat out
for _, entry in ipairs(YOSHI_SWALLOWABLES) do
    if entry.mouth then
        local allow = entry.allow
        entry.noEgg = true
        entry.allow = function (o) return o.oSyncID ~= 0 and (allow == nil or allow(o)) end
        entry.swallow = function (o) obj_mark_for_deletion(o) end
        entry.coins = function () return 0, false end
        entry.reward = function (o)
            local item = yoshi_mouth_item(o)
            return function (m) yoshi_mouth_fill(m, item) end
        end
    elseif entry.flames then
        entry.noEgg = true
        entry.reward = function () return function (m) yoshi_mouth_fill(m, { bhv = id_bhvRender96YoshiFlame }) end end
    end
end

---@param o Object
local function yoshi_swallowable_entry(o)
    if o == nil or (o.activeFlags & ACTIVE_FLAG_DEACTIVATED) ~= 0 then return nil end
    for _, entry in ipairs(YOSHI_SWALLOWABLES) do
        if obj_has_behavior_id(o, entry.bhv) == 1 then return entry end
    end
    return nil
end

---@param o Object
local function yoshi_tongue_has(o)
    for _, tongue in pairs(sTongues) do
        if tongue.target == o or tongue.carry == o then return true end
    end
    return false
end

---@param o Object
---@param entry table
local function yoshi_can_swallow(o, entry)
    return (o.activeFlags & ACTIVE_FLAG_DEACTIVATED) == 0
        and (o.header.gfx.node.flags & GRAPH_RENDER_ACTIVE) ~= 0
        and (o.header.gfx.node.flags & GRAPH_RENDER_INVISIBLE) == 0
        and o.oIntangibleTimer == 0
        and o.oHeldState == HELD_FREE
        and not yoshi_tongue_has(o)
        and (entry.allow == nil or entry.allow(o))
end

---@param o Object
function yoshi_target_center(o)
    return o.oPosX, o.oPosY + _max(o.hitboxHeight * 0.5 - o.hitboxDownOffset, 20), o.oPosZ
end

-----------
-- Mouth --
-----------

---@param m MarioState
function yoshi_mouth(m)
    local yaw = m.faceAngle.y
    return m.pos.x + sins(yaw) * 75, m.pos.y + 110, m.pos.z + coss(yaw) * 75
end

---------------
-- Targeting --
---------------

local function yoshi_line_of_sight(x0, y0, z0, x1, y1, z1)
    local dx, dy, dz = x1 - x0, y1 - y0, z1 - z0
    local hit = collision_find_surface_on_ray(x0, y0, z0, dx, dy, dz, 3)
    if hit == nil or hit.surface == nil then return true end
    local hx, hy, hz = hit.hitPos.x - x0, hit.hitPos.y - y0, hit.hitPos.z - z0
    return hx * hx + hy * hy + hz * hz >= (dx * dx + dy * dy + dz * dz) - 60 * 60
end

---@param m MarioState
---@return Object?
function yoshi_tongue_find_target(m)
    local mx, my, mz = yoshi_mouth(m)
    local yaw = m.faceAngle.y
    local bestObj, bestScore = nil, math.huge

    for _, entry in ipairs(YOSHI_SWALLOWABLES) do
        local o = obj_get_first_with_behavior_id(entry.bhv)
        while o ~= nil do
            if yoshi_can_swallow(o, entry) then
                local tx, ty, tz = yoshi_target_center(o)
                local dx, dy, dz = tx - m.pos.x, ty - m.pos.y, tz - m.pos.z
                local distXZ = _sqrt(dx * dx + dz * dz)
                local angle = _abs(math.s16(atan2s(dz, dx) - yaw))
                if distXZ <= YOSHI_TONGUE_RANGE and _abs(dy) <= 400 and (angle <= 0x3000 or distXZ < 80) then
                    local score = distXZ + angle / 0x40
                    if score < bestScore and yoshi_line_of_sight(mx, my, mz, tx, ty, tz) then
                        bestObj, bestScore = o, score
                    end
                end
            end
            o = obj_get_next_with_same_behavior_id(o)
        end
    end

    return bestObj
end

-----------
-- Coins --
-----------

local function yoshi_check_coin_star(m, before)
    local course = gNetworkPlayers[0].currCourseNum
    local required = gLevelValues.coinsRequiredForCoinStar
    if course >= COURSE_BOB and course <= COURSE_RR and before < required and gMarioStates[0].numCoins >= required then
        bhv_spawn_star_no_level_exit(m.marioObj, 6, 0)
    end
end

---@param m MarioState
---@param count integer
---@param model integer?
---@param opacity integer?
function yoshi_coin_pop(m, count, model, opacity)
    model = model or E_MODEL_YELLOW_COIN
    local billboard = model == E_MODEL_YELLOW_COIN or model == E_MODEL_BLUE_COIN or model == E_MODEL_RED_COIN
    for i = 1, _min(count, 10) do
        local yaw = (i - 1) * 0x10000 // _min(count, 10)
        local spread = (count > 1) and 30 or 0
        spawn_non_sync_object(id_bhvRender96YoshiCoinPop, model,
            m.pos.x + sins(yaw) * spread, m.pos.y + 120, m.pos.z + coss(yaw) * spread, function (o)
                if billboard then obj_set_billboard(o) end
                o.oFaceAngleYaw = m.faceAngle.y
                o.oOpacity = opacity or 255
            end)
    end
end

---@param m MarioState
---@param coins integer
---@param blue boolean?
local function yoshi_give_coins(m, coins, blue)
    if coins <= 0 then return end
    if blue then
        yoshi_coin_pop(m, 1, E_MODEL_BLUE_COIN)
    else
        yoshi_coin_pop(m, coins)
    end
    local before = m.numCoins
    m.numCoins = m.numCoins + coins
    m.healCounter = m.healCounter + 4 * coins
    play_sound(SOUND_GENERAL_COIN, m.marioObj.header.gfx.cameraToObject)
    if coins >= 2 then queue_rumble_data_mario(m, 5, 80) end
    yoshi_check_coin_star(m, before)

    local np = gNetworkPlayers[0]
    network_send(true, {
        r96YoshiCoins = coins,
        globalIndex = np.globalIndex,
        numCoins = m.numCoins,
        level = np.currLevelNum,
        area = np.currAreaIndex,
    })
end

------------
-- Tongue --
------------

function yoshi_bezier(p0, p1, p2, t)
    local a = (1 - t) * (1 - t)
    local b = 2 * (1 - t) * t
    local c = t * t
    return a * p0 + b * p1 + c * p2
end

---@param m MarioState
---@return boolean
function yoshi_tongue_is_out(m)
    local tongue = sTongues[m.playerIndex]
    if tongue == nil then return false end
    if (tongue.controller.activeFlags & ACTIVE_FLAG_DEACTIVATED) ~= 0 then
        sTongues[m.playerIndex] = nil
        return false
    end
    return true
end

---@param m MarioState
---@param setup fun(o: Object, owner: integer)
local function yoshi_spit(m, bhv, model, turn, setup)
    local x, y, z = yoshi_mouth(m)
    local owner = gNetworkPlayers[m.playerIndex].globalIndex
    spawn_non_sync_object(bhv, model, x, y, z, function (o)
        o.oMoveAngleYaw = m.faceAngle.y + turn
        o.oFaceAngleYaw = o.oMoveAngleYaw
        setup(o, owner)
    end)
end

---@param m MarioState
function yoshi_spit_flames(m)
    for _, turn in ipairs({ 0, 0x2000, -0x2000 }) do
        yoshi_spit(m, id_bhvRender96YoshiFlame, E_MODEL_RED_FLAME, turn, function (o, owner) o.globalPlayerIndex = owner end)
    end
    play_sound(SOUND_AIR_BOWSER_SPIT_FIRE, m.marioObj.header.gfx.cameraToObject)
end

---@param m MarioState
local function yoshi_spit_bullet(m)
    yoshi_spit(m, id_bhvSnufitBalls, E_MODEL_BOWLING_BALL, 0, function (o, owner)
        o.oMoveAnglePitch = 0
        o.oBehParams = owner + 1
    end)
    play_sound(SOUND_OBJ_SNUFIT_SHOOT, m.marioObj.header.gfx.cameraToObject)
end

-- Spits a spiny ball
---@param m MarioState
local function yoshi_spit_spiny_ball(m)
    yoshi_spit(m, id_bhvRender96YoshiSpinyBall, E_MODEL_SPINY_BALL, 0, function (o, owner) o.globalPlayerIndex = owner end)
    play_sound(SOUND_OBJ_SNUFIT_SHOOT, m.marioObj.header.gfx.cameraToObject)
end

---@param m MarioState
---@param bhv integer
local function yoshi_spit_bubble(m, bhv)
    local model = bhv == id_bhvRender96MrIFireParticle and E_MODEL_BLUE_FLAME or E_MODEL_PURPLE_MARBLE
    yoshi_spit(m, bhv, model, 0, function (o, owner)
        o.oForwardVel = 25
        o.oVelX = 25 * sins(o.oMoveAngleYaw)
        o.oVelY = 0
        o.oVelZ = 25 * coss(o.oMoveAngleYaw)
        o.oBehParams = owner + 1
    end)
    play_sound(SOUND_OBJ_MRI_SHOOT, m.marioObj.header.gfx.cameraToObject)
end

---@param m MarioState
local function yoshi_bullet_burst_update(m)
    local burst = sBulletBursts[m.playerIndex]
    if burst == nil then return end
    burst.timer = burst.timer - 1
    if burst.timer > 0 then return end
    yoshi_spit_bullet(m)
    burst.left = burst.left - 1
    burst.timer = 3
    if burst.left <= 0 then sBulletBursts[m.playerIndex] = nil end
end

---@param tongue table
local function yoshi_tongue_remove(tongue)
    if tongue.dummy ~= nil then obj_mark_for_deletion(tongue.dummy) end
    obj_mark_for_deletion(tongue.controller)
    if sTongues[tongue.playerIndex] == tongue then sTongues[tongue.playerIndex] = nil end
end

---@param m MarioState
---@param o Object
local function yoshi_shock_rider(m, o)
    if (m.flags & MARIO_VANISH_CAP) ~= 0 then return end
    o.oInteractStatus = INT_STATUS_INTERACTED | INT_STATUS_ATTACKED_MARIO
    m.interactObj = o
    local damage = _max(o.oDamageOrCoinValue, 1)
    if (m.flags & MARIO_CAP_ON_HEAD) == 0 then damage = damage + (damage + 1) // 2 end
    if (m.flags & MARIO_METAL_CAP) ~= 0 then damage = 0 end
    m.hurtCounter = m.hurtCounter + 4 * damage
    play_character_sound(m, CHAR_SOUND_ATTACKED)
    queue_rumble_data_mario(m, 70, 60)
    update_mario_sound_and_camera(m)
    drop_and_set_mario_action(m, ACT_SHOCKED, (m.action & ACT_FLAG_AIR) == 0 and 1 or 0)
end

---@param m MarioState
---@param o Object
local function yoshi_burn_rider(m, o)
    if (m.flags & (MARIO_METAL_CAP | MARIO_VANISH_CAP)) ~= 0 then return end
    queue_rumble_data_mario(m, 5, 80)
    o.oInteractStatus = INT_STATUS_INTERACTED
    m.interactObj = o
    if (m.action & (ACT_FLAG_SWIMMING | ACT_FLAG_METAL_WATER)) ~= 0 or m.waterLevel - m.pos.y > 50 then
        play_sound(SOUND_GENERAL_FLAME_OUT, m.marioObj.header.gfx.cameraToObject)
        return
    end
    m.marioObj.oMarioBurnTimer = 0
    update_mario_sound_and_camera(m)
    play_character_sound(m, CHAR_SOUND_ON_FIRE)
    local action = ((m.action & ACT_FLAG_AIR) ~= 0 and m.vel.y <= 0) and ACT_BURNING_FALL or ACT_BURNING_JUMP
    drop_and_set_mario_action(m, action, 1)
end

---@param tongue table
---@param o Object
local function yoshi_tongue_swallow(tongue, o)
    local entry = yoshi_swallowable_entry(o)
    if entry == nil then return end

    if entry.shock or entry.burn or entry.hit then
        if tongue.isLocal and entry.shock then
            yoshi_shock_rider(gMarioStates[tongue.playerIndex], o)
        elseif tongue.isLocal and entry.burn then
            yoshi_burn_rider(gMarioStates[tongue.playerIndex], o)
        elseif tongue.isLocal then
            r96lib.attack_object(o)
        end
        tongue.target = nil
        return
    end

    if not (entry.eat or entry.enemy or entry.box or entry.swallow ~= nil or entry.bubble ~= nil) then
        tongue.carry = o
        tongue.target = nil
        return
    end

    local dummy = spawn_non_sync_object(id_bhvRender96YoshiSwallowed, obj_get_model_id_extended(o), o.oPosX, o.oPosY, o.oPosZ, function (d)
        d.oFaceAngleYaw = o.oFaceAngleYaw
        d.oAnimState = o.oAnimState
        d.oGraphYOffset = o.oGraphYOffset
        if o.oAnimations ~= nil then
            d.oAnimations = o.oAnimations
            obj_init_animation(d, 0)
        end
        if (o.header.gfx.node.flags & GRAPH_RENDER_BILLBOARD) ~= 0 then obj_set_billboard(d) end
        vec3f_copy(d.header.gfx.scale, o.header.gfx.scale)
    end)
    if dummy ~= nil then
        tongue.dummy = dummy
        tongue.dummyScale = o.header.gfx.scale.x
    end

    if tongue.isLocal then
        tongue.coins, tongue.blueCoin = (entry.coins or loot_coins)(o)
        tongue.reward = entry.reward ~= nil and entry.reward(o) or nil
    end

    o.oNumLootCoins = 0
    tongue.entry = entry
    tongue.deathSound = entry.enemy and o.oDeathSound or nil
    tongue.bubble = entry.bubble and entry.bubble(o) or nil
    if entry.swallow ~= nil then
        entry.swallow(o, tongue.playerIndex)
    elseif entry.enemy then
        yoshi_kill(o)
    else
        obj_mark_for_deletion(o)
    end
    if tongue.isLocal and o.oSyncID ~= 0 then
        network_send_object(o, true)
    end
    tongue.target = nil
end

---@param m MarioState
---@param target Object?
---@param lockX number?
---@param lockY number?
---@param lockZ number?
local function yoshi_tongue_spawn(m, target, lockX, lockY, lockZ)
    local mx, my, mz = yoshi_mouth(m)
    local controller = spawn_non_sync_object(id_bhvRender96YoshiTongue, E_MODEL_R96_YOSHI_TONGUE, mx, my, mz, function (o)
        o.oBehParams2ndByte = m.playerIndex
        o.oFlags = OBJ_FLAG_UPDATE_GFX_POS_AND_ANGLE
        o.header.gfx.node.flags = o.header.gfx.node.flags & ~GRAPH_RENDER_ACTIVE
    end)
    if controller == nil then return nil end

    local tongue = {
        playerIndex = m.playerIndex,
        isLocal = m.playerIndex == 0,
        controller = controller,
        action = R96_YOSHI_TONGUE_ACT_EXTENDING,
        progress = 0,
        timer = 0,
        target = target,
        lockX = lockX, lockY = lockY, lockZ = lockZ,
        coins = 0,
    }
    if target ~= nil then
        tongue.lockX, tongue.lockY, tongue.lockZ = yoshi_target_center(target)
    end

    sTongues[m.playerIndex] = tongue
    play_sound(SOUND_GENERAL_SWISH_AIR_2, m.marioObj.header.gfx.cameraToObject)
    return tongue
end

---@param m MarioState
function yoshi_tongue_start(m)
    if m.playerIndex ~= 0 or yoshi_tongue_is_out(m) or yoshi_mouth_full(m) then return end

    local target = yoshi_tongue_find_target(m)
    local lockX, lockY, lockZ
    if target == nil then
        local mx, my, mz = yoshi_mouth(m)
        lockX = mx + sins(m.faceAngle.y) * 700
        lockY = my
        lockZ = mz + coss(m.faceAngle.y) * 700
    end

    local tongue = yoshi_tongue_spawn(m, target, lockX, lockY, lockZ)
    if tongue == nil then return end

    network_send(true, {
        r96YoshiTongue = true,
        globalIndex = gNetworkPlayers[0].globalIndex,
        syncId = (target ~= nil) and target.oSyncID or 0,
        x = tongue.lockX, y = tongue.lockY, z = tongue.lockZ,
    })
end

local function yoshi_tongue_mesh_get()
    local src, count = vtx_get_from_name("yoshi_tongue_000_displaylist_mesh_layer_1_vtx_0")
    if src == nil then return nil end
    local bent = vtx_get_from_name("yoshi_tongue_bent_vtx")
    if bent ~= nil then return src, bent, count end
    bent = vtx_create("yoshi_tongue_bent_vtx", count)
    if bent == nil then return nil end
    vtx_copy(bent, src, count)

    local tris, length = gfx_get_from_name("yoshi_tongue_000_displaylist_mesh_layer_1_tri_0")
    if tris == nil then return nil end
    local offset = 0
    for i = 0, length - 1 do
        local cmd = gfx_get_command(tris, i)
        if gfx_get_op(cmd) == G_VTX then
            local n = gfx_get_vertex_count(cmd)
            gfx_set_command(cmd, "gsSPVertex(%v, %i, %i)", vtx_get_vertex(bent, offset), n, 0)
            offset = offset + n
        end
    end
    return src, bent, count
end

-- Bends the tongue along the curve
local function yoshi_tongue_bend(src, bent, count, u, x0, y0, z0, x1, y1, z1, x2, y2, z2)
    local scale = 10
    for i = 0, count - 1 do
        local s = vtx_get_vertex(src, i)
        local mx, my, mz = s.x, s.y, s.z
        local t = u * _min(_max((mz + 106) / 920, 0), 1)
        local past = _max(mz - 814, 0) / scale

        local tx = 2 * ((1 - t) * (x1 - x0) + t * (x2 - x1))
        local ty = 2 * ((1 - t) * (y1 - y0) + t * (y2 - y1))
        local tz = 2 * ((1 - t) * (z1 - z0) + t * (z2 - z1))
        local tl = _max(_sqrt(tx * tx + ty * ty + tz * tz), 0.001)
        tx, ty, tz = tx / tl, ty / tl, tz / tl

        local nx, nz = tz, -tx
        local nl = _sqrt(nx * nx + nz * nz)
        if nl < 0.001 then nx, nz, nl = 1, 0, 1 end
        nx, nz = nx / nl, nz / nl
        local bx, by, bz = ty * nz, tz * nx - tx * nz, -ty * nx

        local cx = yoshi_bezier(x0, x1, x2, t) - x0 + tx * past
        local cy = yoshi_bezier(y0, y1, y2, t) - y0 + ty * past
        local cz = yoshi_bezier(z0, z1, z2, t) - z0 + tz * past

        local v = vtx_get_vertex(bent, i)
        v.x = _floor(cx * scale + mx * nx + my * bx)
        v.y = _floor(cy * scale + my * by)
        v.z = _floor(cz * scale + mx * nz + my * bz)
        local snx, sny, snz = s.nx, s.ny, s.nz
        v.nx = _floor(snx * nx + sny * bx + snz * tx)
        v.ny = _floor(sny * by + snz * ty)
        v.nz = _floor(snx * nz + sny * bz + snz * tz)
    end
end

---@param tongue table
---@param m MarioState
local function yoshi_tongue_place(tongue, m)
    local x0, y0, z0 = yoshi_mouth(m)
    local x2, y2, z2 = tongue.lockX, tongue.lockY, tongue.lockZ
    local dx, dy, dz = x2 - x0, y2 - y0, z2 - z0
    local dist = _sqrt(dx * dx + dy * dy + dz * dz)

    -- Arcs the tongue up to the target
    local reach = dist * 0.5
    local x1 = x0 + sins(m.faceAngle.y) * reach
    local y1 = y0 + dist * 0.35 + 20
    local z1 = z0 + coss(m.faceAngle.y) * reach

    local o = tongue.controller
    o.oPosX, o.oPosY, o.oPosZ = x0, y0, z0
    o.oFaceAngleYaw, o.oFaceAnglePitch, o.oFaceAngleRoll = 0, 0, 0
    o.header.gfx.scale.x, o.header.gfx.scale.y, o.header.gfx.scale.z = 1, 1, 1

    local u = tongue.progress
    local src, bent, count = yoshi_tongue_mesh_get()
    if u <= 0.001 or src == nil then
        o.header.gfx.node.flags = o.header.gfx.node.flags & ~GRAPH_RENDER_ACTIVE
    else
        o.header.gfx.node.flags = o.header.gfx.node.flags | GRAPH_RENDER_ACTIVE
        yoshi_tongue_bend(src, bent, count, u, x0, y0, z0, x1, y1, z1, x2, y2, z2)
    end

    if tongue.dummy ~= nil then
        local d = tongue.dummy
        d.oPosX = yoshi_bezier(x0, x1, x2, u)
        d.oPosY = yoshi_bezier(y0, y1, y2, u) - d.hitboxHeight * 0.5
        d.oPosZ = yoshi_bezier(z0, z1, z2, u)
        obj_scale(d, tongue.dummyScale * (0.4 + 0.6 * u))
    end

    local c = tongue.carry
    if c ~= nil and (c.activeFlags & ACTIVE_FLAG_DEACTIVATED) == 0 then
        c.oPosX = yoshi_bezier(x0, x1, x2, u)
        c.oPosY = yoshi_bezier(y0, y1, y2, u) - c.hitboxHeight * 0.5
        c.oPosZ = yoshi_bezier(z0, z1, z2, u)
        c.oVelX, c.oVelY, c.oVelZ, c.oForwardVel = 0, 0, 0, 0
        c.header.gfx.pos.x, c.header.gfx.pos.y, c.header.gfx.pos.z = c.oPosX, c.oPosY, c.oPosZ
        c.oHomeY = c.oPosY
    end
end

---@param tongue table
---@param m MarioState
local function yoshi_tongue_update(tongue, m)
    local riding = YOSHI_RIDE_ACTIONS[m.action]

    -- Follows the target
    local target = tongue.target
    if target ~= nil then
        if (target.activeFlags & ACTIVE_FLAG_DEACTIVATED) ~= 0 or (target.header.gfx.node.flags & GRAPH_RENDER_ACTIVE) == 0
            or dist_between_objects(m.marioObj, target) > YOSHI_TONGUE_RANGE then
            tongue.target = nil
        else
            tongue.lockX, tongue.lockY, tongue.lockZ = yoshi_target_center(target)
        end
    end

    if tongue.action == R96_YOSHI_TONGUE_ACT_EXTENDING then
        tongue.timer = tongue.timer + 1
        local s = _min(tongue.timer / 4, 1)
        tongue.progress = 1 - (1 - s) * (1 - s)
        if not riding then
            tongue.action = R96_YOSHI_TONGUE_ACT_RETRACTING
            tongue.timer = 0
        elseif s >= 1 then
            if tongue.target ~= nil then
                play_sound(SOUND_GENERAL_BOING1, m.marioObj.header.gfx.cameraToObject)
                if tongue.isLocal then queue_rumble_data_mario(m, 4, 40) end
                yoshi_tongue_swallow(tongue, tongue.target)
                tongue.action = R96_YOSHI_TONGUE_ACT_LATCHED
            else
                tongue.action = R96_YOSHI_TONGUE_ACT_RETRACTING
            end
            tongue.timer = 0
        end

    elseif tongue.action == R96_YOSHI_TONGUE_ACT_LATCHED then
        tongue.timer = tongue.timer + 1
        tongue.progress = 1
        if tongue.timer >= 2 then
            tongue.action = R96_YOSHI_TONGUE_ACT_RETRACTING
            tongue.timer = 0
        end

    else
        tongue.timer = tongue.timer + 1
        local s = _min(tongue.timer / 4, 1)
        tongue.progress = (1 - s) * (1 - s)
        if s >= 1 then
            if tongue.dummy ~= nil then
                play_sound(SOUND_GENERAL_YOSHI_TALK, m.marioObj.header.gfx.cameraToObject)
                if tongue.entry.bullet then sBulletBursts[m.playerIndex] = { left = 3, timer = 0 } end
                if tongue.entry.spinyBall then yoshi_spit_spiny_ball(m) end
                if tongue.bubble then yoshi_spit_bubble(m, tongue.bubble) end
                local sound = tongue.deathSound
                if sound ~= nil and sound < 0 then
                    spawn_mist_particles()
                elseif sound ~= nil then
                    spawn_mist_particles_with_sound(sound == 0 and SOUND_OBJ_DEFAULT_DEATH or sound)
                end
                if tongue.isLocal then
                    yoshi_give_coins(m, tongue.coins, tongue.blueCoin)
                    if tongue.reward ~= nil then tongue.reward(m) end
                    if not tongue.entry.noEgg then yoshi_egg_add(m) end
                end
            end
            local c = tongue.carry
            if c ~= nil and (c.activeFlags & ACTIVE_FLAG_DEACTIVATED) == 0 then
                c.oPosX, c.oPosY, c.oPosZ = m.pos.x, m.pos.y + 60, m.pos.z
                c.oHomeY = c.oPosY
                if tongue.isLocal then yoshi_coin_pop(m, 1, obj_get_model_id_extended(c)) end
            end
            yoshi_tongue_remove(tongue)
            return
        end
    end

    yoshi_tongue_place(tongue, m)
end

---@param o Object
local function bhv_yoshi_tongue(o)
    local tongue = sTongues[o.oBehParams2ndByte]
    if tongue == nil or tongue.controller ~= o then
        obj_mark_for_deletion(o)
        return
    end
    local m = gMarioStates[tongue.playerIndex]
    if is_player_active(m) == 0 then
        yoshi_tongue_remove(tongue)
        return
    end
    yoshi_tongue_update(tongue, m)
end

---@param o Object
local function bhv_yoshi_coin_pop_init(o)
    o.oFlags = OBJ_FLAG_UPDATE_GFX_POS_AND_ANGLE
    o.oIntangibleTimer = -1
    o.oVelY = 24
end

---@param o Object
local function bhv_yoshi_coin_pop(o)
    o.oPosY = o.oPosY + o.oVelY
    o.oVelY = o.oVelY * 0.85
    o.oAnimState = o.oAnimState + 1
    if o.oTimer >= 14 then obj_mark_for_deletion(o) end
end

---@param o Object
local function bhv_yoshi_swallowed_init(o)
    o.oFlags = OBJ_FLAG_UPDATE_GFX_POS_AND_ANGLE
    o.oIntangibleTimer = -1
end

---@param o Object
local function bhv_yoshi_swallowed(o)
    if o.oTimer > 90 then obj_mark_for_deletion(o) end
end

-- Knocks a bully back like bullies bumping into each other
---@param o Object
---@param bully Object
function yoshi_shove_bully(o, bully)
    bully.oMoveAngleYaw = obj_angle_to_object(o, bully)
    bully.oForwardVel = 3392.0 / bully.hitboxRadius
    bully.oInteractStatus = bully.oInteractStatus | ATTACK_PUNCH | INT_STATUS_WAS_ATTACKED | INT_STATUS_INTERACTED
end

-- Spat objects hurt enemies
local YOSHI_SPIT_INTERACTIONS = o2oint.Interactions({
    interactions = {
        {
            objectLists = { OBJ_LIST_GENACTOR, OBJ_LIST_PUSHABLE },
            targets = { id_bhvBobomb, obj_is_attackable },
            interact = function (_, enemy)
                enemy.oInteractStatus = enemy.oInteractStatus | ATTACK_PUNCH | INT_STATUS_WAS_ATTACKED | INT_STATUS_INTERACTED | INT_STATUS_TOUCHED_BOB_OMB
            end,
            ignoreIntangible = false,
        },
        {
            objectLists = { OBJ_LIST_GENACTOR },
            targets = { obj_is_bully },
            interact = yoshi_shove_bully,
            ignoreIntangible = false,
        },
    },
})

---@param o Object
local function bhv_yoshi_flame_init(o)
    o.oFlags = OBJ_FLAG_UPDATE_GFX_POS_AND_ANGLE
    obj_set_billboard(o)
    obj_set_hitbox(o, {
        interactType      = INTERACT_FLAME,
        downOffset        = 0,
        damageOrCoinValue = 1,
        health            = 0,
        numLootCoins      = 0,
        radius            = 40,
        height            = 40,
        hurtboxRadius     = 40,
        hurtboxHeight     = 40,
    })
    o.oIntangibleTimer = 0
    o.oGravity = 0 -- flies straight out of the mouth
    o.oForwardVel = 30
    o.oAnimState = random_u16()
    obj_scale(o, 4)
end

---@param o Object
local function bhv_yoshi_flame(o)
    cur_obj_update_floor_and_walls()
    cur_obj_move_standard(78)
    o.oForwardVel = o.oForwardVel * 0.95
    o.oAnimState = o.oAnimState + 1
    YOSHI_SPIT_INTERACTIONS:process_interactions(o)
    local left = 90 - o.oTimer
    if left < 15 then obj_scale(o, 4 * left / 15) end
    if left <= 0 or (o.oMoveFlags & OBJ_MOVE_MASK_IN_WATER) ~= 0 then obj_mark_for_deletion(o) end
end

---@param o Object
local function bhv_yoshi_spiny_ball_init(o)
    o.oFlags = OBJ_FLAG_UPDATE_GFX_POS_AND_ANGLE
    obj_set_hitbox(o, {
        interactType      = INTERACT_DAMAGE,
        downOffset        = 0,
        damageOrCoinValue = 2,
        health            = 0,
        numLootCoins      = 0,
        radius            = 50,
        height            = 50,
        hurtboxRadius     = 50,
        hurtboxHeight     = 50,
    })
    o.oIntangibleTimer = 0
    o.oGravity = -4
    o.oForwardVel = 25
    o.oVelY = 30
    o.oGraphYOffset = 15
end

---@param o Object
local function bhv_yoshi_spiny_ball(o)
    cur_obj_update_floor_and_walls()
    if (o.oMoveFlags & OBJ_MOVE_HIT_WALL) ~= 0 then o.oMoveAngleYaw = cur_obj_reflect_move_angle_off_wall() end
    cur_obj_move_standard(78)
    o.oFaceAnglePitch = o.oFaceAnglePitch - 0x2000
    YOSHI_SPIT_INTERACTIONS:process_interactions(o)

    if (o.oMoveFlags & OBJ_MOVE_MASK_ON_GROUND) ~= 0 then
        if o.globalPlayerIndex == gNetworkPlayers[0].globalIndex then
            local yaw = o.oMoveAngleYaw
            spawn_sync_object(id_bhvRender96YoshiSpiny, E_MODEL_SPINY, o.oPosX, o.oPosY, o.oPosZ, function (spiny)
                spiny.oMoveAngleYaw = yaw
                spiny.oFaceAngleYaw = yaw
            end)
        end
        cur_obj_play_sound_and_rumble_if_visible(SOUND_OBJ_SPINY_UNK59)
        obj_mark_for_deletion(o)
    elseif o.oTimer > 90 or (o.oMoveFlags & OBJ_MOVE_MASK_IN_WATER) ~= 0 then
        obj_mark_for_deletion(o)
    end
end

---@param o Object
local function bhv_yoshi_spiny_init(o)
    o.oFlags = OBJ_FLAG_UPDATE_GFX_POS_AND_ANGLE | OBJ_FLAG_SET_FACE_YAW_TO_MOVE_YAW
    o.oAnimations = gObjectAnimations.spiny_seg5_anims_05016EAC
    cur_obj_init_animation(0)
    obj_set_hitbox(o, {
        interactType      = INTERACT_SPINY_WALKING,
        downOffset        = 0,
        damageOrCoinValue = 2,
        health            = 0,
        numLootCoins      = 0,
        radius            = 80,
        height            = 50,
        hurtboxRadius     = 40,
        hurtboxHeight     = 40,
    })
    o.oIntangibleTimer = 0
    o.oGravity = -4
    o.oFriction = 1
    o.oBuoyancy = 1.4
    o.oWallHitboxRadius = 50
    o.oGraphYOffset = -17
    o.oSpinyTargetYaw = o.oMoveAngleYaw
    o.oSpinyTimeUntilTurn = random_linear_offset(100, 100)
    network_init_object(o, true, { "oSpinyTargetYaw", "oSpinyTimeUntilTurn" })
end

---@param o Object
local function bhv_yoshi_spiny(o)
    cur_obj_update_floor_and_walls()
    if (o.oMoveFlags & OBJ_MOVE_MASK_ON_GROUND) ~= 0 then
        obj_forward_vel_approach(1, 0.2)
        if (o.oMoveFlags & (OBJ_MOVE_HIT_WALL | OBJ_MOVE_HIT_EDGE)) ~= 0 then
            o.oSpinyTargetYaw = o.oMoveAngleYaw + 0x8000
            o.oSpinyTimeUntilTurn = random_linear_offset(100, 100)
        elseif o.oSpinyTimeUntilTurn > 0 then
            o.oSpinyTimeUntilTurn = o.oSpinyTimeUntilTurn - 1
        else
            o.oSpinyTargetYaw = o.oMoveAngleYaw + random_sign() * 0x2000
            o.oSpinyTimeUntilTurn = random_linear_offset(100, 100)
        end
        cur_obj_rotate_yaw_toward(o.oSpinyTargetYaw, 0x80)
    end
    cur_obj_move_standard(-78)

    if (o.oInteractStatus & INT_STATUS_WAS_ATTACKED) ~= 0 then
        obj_die_if_health_non_positive()
        network_send_object(o, true)
    elseif is_point_within_radius_of_any_player(o.oPosX, o.oPosY, o.oPosZ, 2500) == 0 then
        obj_mark_for_deletion(o)
        network_send_object(o, true)
    end
    o.oInteractStatus = 0
end

---@param o Object
local function bhv_yoshi_spat_bullet(o)
    if o.oBehParams == 0 or o.oAction ~= 0 then return end
    if yoshi_spit_hit(o) then o.oAction = 1 end
end

---@param o Object
---@return boolean
function yoshi_spit_hit(o)
    return #YOSHI_SPIT_INTERACTIONS:process_interactions(o) > 0
end

---@param m MarioState
---@param o Object
local function yoshi_spit_allow_interact(m, o)
    local owner = gNetworkPlayers[m.playerIndex].globalIndex
    if (obj_has_behavior_id(o, id_bhvRender96YoshiFlame) == 1
        or obj_has_behavior_id(o, id_bhvRender96YoshiSpinyBall) == 1
        or obj_has_behavior_id(o, id_bhvRender96YoshiShotEgg) == 1)
        and o.globalPlayerIndex == owner then
        return false
    end
    if (obj_has_behavior_id(o, id_bhvSnufitBalls) == 1
        or obj_has_behavior_id(o, id_bhvRender96MrIParticle) == 1
        or obj_has_behavior_id(o, id_bhvRender96MrIFireParticle) == 1)
        and o.oBehParams == owner + 1 then
        return false
    end
end

id_bhvRender96YoshiTongue        = r96lib.hook_behavior(nil, false, nil, bhv_yoshi_tongue, OBJ_LIST_DEFAULT, "YoshiTongue")
id_bhvRender96YoshiCoinPop       = r96lib.hook_behavior(nil, false, bhv_yoshi_coin_pop_init, bhv_yoshi_coin_pop, OBJ_LIST_UNIMPORTANT, "YoshiCoinPop")
id_bhvRender96YoshiFlame         = r96lib.hook_behavior(nil, false, bhv_yoshi_flame_init, bhv_yoshi_flame, OBJ_LIST_LEVEL, "YoshiFlame")
id_bhvRender96YoshiSpinyBall     = r96lib.hook_behavior(nil, false, bhv_yoshi_spiny_ball_init, bhv_yoshi_spiny_ball, OBJ_LIST_LEVEL, "YoshiSpinyBall")
id_bhvRender96YoshiSpiny         = r96lib.hook_behavior(nil, true, bhv_yoshi_spiny_init, bhv_yoshi_spiny, OBJ_LIST_GENACTOR, "YoshiSpiny")
table.insert(YOSHI_SWALLOWABLES, { bhv = id_bhvRender96YoshiSpiny, enemy = true, spinyBall = true, coins = function () return 0, false end })
r96lib.hook_behavior(id_bhvSnufitBalls, false, nil, bhv_yoshi_spat_bullet)
hook_event(HOOK_ALLOW_INTERACT, yoshi_spit_allow_interact)
id_bhvRender96YoshiSwallowed     = r96lib.hook_behavior(nil, false, bhv_yoshi_swallowed_init, bhv_yoshi_swallowed, OBJ_LIST_DEFAULT, "YoshiSwallowed")

-------------
-- Network --
-------------

local function yoshi_tongue_receive(p)
    if p.r96YoshiTongue then
        local index = network_local_index_from_global(p.globalIndex)
        if index <= 0 or index >= MAX_PLAYERS then return end
        local m = gMarioStates[index]
        if is_player_in_local_area(m) == 0 or sTongues[index] ~= nil then return end

        local target = nil
        if p.syncId ~= 0 then
            target = sync_object_get_object(p.syncId)
            if target ~= nil and yoshi_swallowable_entry(target) == nil then target = nil end
        end
        if target ~= nil then
            target.oNumLootCoins = 0
        end
        yoshi_tongue_spawn(m, target, p.x, p.y, p.z)

    elseif p.r96YoshiCoins then
        local np = gNetworkPlayers[0]
        if p.level ~= np.currLevelNum or p.area ~= np.currAreaIndex then return end
        local index = network_local_index_from_global(p.globalIndex)
        if index <= 0 or index >= MAX_PLAYERS then return end
        local before = gMarioStates[0].numCoins
        gMarioStates[0].numCoins = _max(p.numCoins, before + p.r96YoshiCoins)
        yoshi_check_coin_star(gMarioStates[index], before)
    end
end

local function yoshi_tongue_clear()
    sTongues = {}
    sBulletBursts = {}
end

hook_event(HOOK_ON_PACKET_RECEIVE, yoshi_tongue_receive)
hook_event(HOOK_ON_SYNC_VALID, yoshi_tongue_clear)

-------------
-- Reticle --
-------------

local sReticleTarget = nil

---@param m MarioState
local function yoshi_reticle_update(m)
    if m.playerIndex ~= 0 then return end
    sReticleTarget = nil
    if not YOSHI_RIDE_ACTIONS[m.action] or yoshi_tongue_is_out(m) then return end
    -- Shows what an egg homes on
    if yoshi_spit_homes(m) then
        sReticleTarget = yoshi_egg_find_target(m)
    elseif not yoshi_mouth_full(m) then
        sReticleTarget = yoshi_tongue_find_target(m)
    end
end

local function yoshi_reticle_render()
    local o = sReticleTarget
    if o == nil or (o.activeFlags & ACTIVE_FLAG_DEACTIVATED) ~= 0 or TEX_YOSHI_TARGET == nil then return end

    djui_hud_set_resolution(RESOLUTION_N64)
    local x, y, z = yoshi_target_center(o)
    local out = { x = 0, y = 0, z = 0 }
    if not djui_hud_world_pos_to_screen_pos({ x = x, y = y, z = z }, out) then return end

    local timer = gMarioStates[0].marioObj.oTimer
    local scale = 0.02 * (11 + sins(timer * 0x800))
    local w = TEX_YOSHI_TARGET.width * scale
    local h = TEX_YOSHI_TARGET.height * scale

    djui_hud_set_rotation(timer * -1000, 0.5, 0.5)
    djui_hud_render_texture(TEX_YOSHI_TARGET, out.x - w / 2, out.y - h / 2, scale, scale)
    djui_hud_set_rotation(0, 0, 0)
end

hook_event(HOOK_MARIO_UPDATE, yoshi_reticle_update)
hook_event(HOOK_MARIO_UPDATE, yoshi_bullet_burst_update)
hook_event(HOOK_ON_HUD_RENDER_BEHIND, yoshi_reticle_render)
