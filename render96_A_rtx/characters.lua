------------------------
-- Character movesets --
------------------------

---@param m MarioState
function air_fluttering(m, magScale, accel, decel, maxSpeed)
    local targetX, targetZ, step = 0, 0, decel
    if (m.input & INPUT_NONZERO_ANALOG) ~= 0 then
        targetX = m.intendedMag * magScale * sins(m.intendedYaw)
        targetZ = m.intendedMag * magScale * coss(m.intendedYaw)
        step = accel
    end
    m.vel.x = approach_f32(m.vel.x, targetX, step, step)
    m.vel.z = approach_f32(m.vel.z, targetZ, step, step)

    local speed = math.sqrt(m.vel.x * m.vel.x + m.vel.z * m.vel.z)
    if speed > maxSpeed then
        m.vel.x = m.vel.x * maxSpeed / speed
        m.vel.z = m.vel.z * maxSpeed / speed
    end

    m.forwardVel = m.vel.x * sins(m.faceAngle.y) + m.vel.z * coss(m.faceAngle.y)

    m.slideVelX = m.vel.x
    m.slideVelZ = m.vel.z
end

require("/characters/mario")
require("/characters/luigi")
require("/characters/wario")
require("/characters/yoshi")
require("/characters/bananaman")
require("/characters/toad")
