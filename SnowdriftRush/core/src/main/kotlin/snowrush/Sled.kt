package snowrush

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

object Tune {
    const val DT = 1f / 60f
    const val G = 22f
    const val MAX_SPEED = 42f          // m/s on snow (~150 km/h)
    const val TURBO_MAX_SPEED = 53f
    const val ACCEL = 17f
    const val TURBO_ACCEL = 15f
    const val BRAKE = 30f
    const val TURN_RATE = 1.7f
    const val TURBO_USE = 0.30f         // meter per second
    const val FLIP_RATE = 10f
    const val ROLL_RATE = 10f
    const val SPIN_RATE = 9f
    const val TWO_PI = (2.0 * PI).toFloat()
    const val PI_F = PI.toFloat()
    const val SLED_RADIUS = 1.35f
}

fun wrapPi(a: Float): Float {
    var r = a % Tune.TWO_PI
    if (r > Tune.PI_F) r -= Tune.TWO_PI
    if (r < -Tune.PI_F) r += Tune.TWO_PI
    return r
}

fun approach(v: Float, target: Float, maxStep: Float): Float =
    if (v < target) min(target, v + maxStep) else max(target, v - maxStep)

interface SledEvents {
    fun onLand(s: Sled, impact: Float) {}
    fun onCrash(s: Sled) {}
    fun onTrick(s: Sled, points: Int, flips: Int, rolls: Int) {}
    fun onWall(s: Sled, speed: Float) {}
    fun onTurboStart(s: Sled) {}
    fun onDrift(s: Sled, points: Int, seconds: Float) {}
}

/** The two rideable machines. Multipliers are relative to the classic snowmobile. */
enum class Vehicle(
    val label: String, val desc: String, val accel: Float, val vmax: Float, val turn: Float,
    val grip: Float, val iceGrip: Float, val deepDrag: Float, val trick: Float, val lean: Float, val crashTol: Float,
) {
    SLED("СНІГОХІД", "ШВИДКИЙ І СТАБІЛЬНИЙ", 1f, 1f, 1f, 1f, 1f, 1f, 1f, 1f, 1f),
    BIKE("СНІГОЦИКЛ", "МАНЕВРЕНИЙ, ЛЕГКИЙ, ШВИДКІ ТРЮКИ", 1.12f, 0.96f, 1.3f, 1.12f, 0.8f, 0.75f, 1.25f, 2.2f, 0.88f),
}

class Sled(val id: Int, val name: String, val isPlayer: Boolean, val bodyColor: Int, val suitColor: Int) {
    // ---- kinematics ----
    var x = 0f; var y = 0f; var z = 0f
    var vx = 0f; var vy = 0f; var vz = 0f
    var heading = 0f
    var pitch = 0f; var roll = 0f
    var onGround = true
    var airTime = 0f
    var steerVisual = 0f
    val pos = TrackPos()
    private val tmp = TrackPos()

    // ---- inputs (set by player UI or AI) ----
    var steer = 0f
    var throttle = 0f
    var brake = 0f
    var turbo = false
    var trick1 = false
    var trick2 = false
    var frozen = false
    var type = Vehicle.SLED
    var up = Upgrades.STOCK     // garage tuning (player only)
    var crashCount = 0
    var out = false        // eliminated (elimination mode)
    var outOrder = 0
    var topSpeed = 0f
    var finishedDriving = false   // autopilot after the flag: no reverse gear

    // ---- state ----
    var turboMeter = 0.25f
    var turboActive = false
    var crashTimer = 0f
    var invuln = 0f
    var flipAcc = 0f
    var rollAcc = 0f
    var trickScore = 0
    var bestCombo = 0
    var surface = Surface.SNOW
    var slideAmount = 0f   // 0..1, for spray / skid effects
    var powder = 0f        // 0..1 how deep in loose snow the sled is (visual sink + spray)
    private var crashSpinP = 0f
    private var crashSpinR = 0f
    var stuckTime = 0f
    var fallTime = 0f
    // extra tricks: spin (both trick buttons) and superman (brake in the air)
    var spinVis = 0f
    var spinAcc = 0f
    var superT = 0f
    var superPose = 0f
    var comboMult = 1
    var comboTimer = 0f
    var lastTrickName = ""
    var compress = 0f      // suspension squat (visual), set by landings
    var standVis = 0f      // rider standing up in the air (visual)
    // controlled drift: the tail swings out in hard turns, the line stays under control
    var drift = 0f         // 0..1 how far into a drift
    var driftYaw = 0f      // body yaw relative to the direction of travel (visual, rad)
    var driftTime = 0f     // seconds of the current drift
    private var hardSteer = 0f

    // ---- race bookkeeping ----
    var lapCount = -1
    var prevS = 0f
    var lapStart = 0f
    var bestLap = Float.MAX_VALUE
    var lastLap = 0f
    var finished = false
    var finishTime = 0f
    var progress = 0f
    var rank = 1

    val speed get() = sqrt(vx * vx + vz * vz)
    val forwardSpeed get() = vx * cos(heading) + vz * sin(heading)
    val crashed get() = crashTimer > 0f

    fun place(track: Track, s: Float, d: Float, headingOffset: Float = 0f) {
        x = track.xAt(s, d); z = track.zAt(s, d)
        heading = track.headingAt(s) + headingOffset
        vx = 0f; vz = 0f; vy = 0f
        pos.valid = false
        y = track.heightAt(x, z, pos)
        onGround = true; airTime = 0f
        pitch = 0f; roll = 0f
        crashTimer = 0f; flipAcc = 0f; rollAcc = 0f
        invuln = 1f
        prevS = pos.s
    }

    private fun groundHeight(track: Track, px: Float, pz: Float): Float {
        tmp.idx = pos.idx; tmp.valid = true
        return track.heightAt(px, pz, tmp)
    }

    fun update(dt: Float, track: Track, ev: SledEvents?) {
        if (crashTimer > 0f) {
            crashTimer -= dt
            if (crashTimer <= 0f) { invuln = 1.2f; flipAcc = 0f; rollAcc = 0f }
        }
        if (invuln > 0f) invuln -= dt
        val ctrl = crashTimer <= 0f && !frozen
        val thr = if (ctrl) throttle else 0f
        val brk = if (ctrl) brake else 0f
        val st = if (ctrl) steer else 0f
        val wasTurbo = turboActive
        turboActive = ctrl && turbo && turboMeter > 0.001f
        if (turboActive) {
            turboMeter = max(0f, turboMeter - Tune.TURBO_USE * up.turboUse * dt)
            if (!wasTurbo) ev?.onTurboStart(this)
        }

        val c = cos(heading); val sn = sin(heading)
        // ---- horizontal dynamics ----
        if (onGround) {
            surface = track.surfaceAt(pos.s, pos.d)
            if (comboTimer > 0f) { comboTimer -= dt; if (comboTimer <= 0f) comboMult = 1 }
            compress = approach(compress, 0f, 1.1f * dt)
            powder += ((if (surface == Surface.DEEP) 1f else 0f) - powder) * min(1f, 6f * dt)
            var grip = 4.5f; var accelK = 1f; var brakeK = 1f; var steerK = 1f; var vmaxK = 1f; var dragK = 0f
            when (surface) {
                Surface.SNOW -> {}
                Surface.ICE -> { grip = 1.0f; accelK = 0.55f; brakeK = 0.3f; steerK = 0.7f }
                Surface.DEEP -> { grip = 6f; accelK = 1.0f; vmaxK = 0.55f; steerK = 1.0f; dragK = 0.9f }
            }
            var vf = vx * c + vz * sn
            var vl = -vx * sn + vz * c
            grip *= type.grip * up.grip
            if (surface == Surface.ICE) grip *= type.iceGrip
            dragK *= type.deepDrag
            val vmax = (if (turboActive) Tune.TURBO_MAX_SPEED else Tune.MAX_SPEED) * vmaxK * type.vmax * up.vmax
            if (thr > 0f) {
                val k = max(0f, 1f - max(0f, vf) / vmax)
                vf += (Tune.ACCEL * accelK * type.accel * up.accel + (if (turboActive) Tune.TURBO_ACCEL else 0f)) * thr * k * dt
            } else if (turboActive) {
                val k = max(0f, 1f - max(0f, vf) / vmax)
                vf += Tune.TURBO_ACCEL * 0.8f * k * dt
            }
            if (vf > vmax) vf = max(vmax, vf - 20f * dt)
            if (brk > 0f) {
                if (vf > 0.5f) vf = max(0f, vf - Tune.BRAKE * brakeK * brk * dt)
                else if (thr <= 0f && isPlayer && !finishedDriving) vf = max(-6f, vf - 8f * dt)
            }
            // rolling resistance + air drag + deep snow drag
            val res = (1.0f + 0.0007f * vf * vf) * dt
            vf = if (vf > 0f) max(0f, vf - res) else min(0f, vf + res)
            vf -= vf * dragK * dt
            // lateral grip (drift when braking while turning)
            var g = grip
            if (brk > 0.3f && abs(vf) > 8f && abs(st) > 0.2f) g *= 0.45f
            vl *= exp(-g * dt)
            slideAmount = min(1f, abs(vl) / 7f)
            // drift: steering hard at speed for a moment (or braking into the turn) swings the tail out
            hardSteer = if (abs(st) > 0.55f && vf > 13f && crashTimer <= 0f) hardSteer + dt else 0f
            val wantDrift = hardSteer > 0.18f || (brk > 0.3f && vf > 10f && abs(st) > 0.3f)
            drift = approach(drift, if (wantDrift) 1f else 0f, (if (wantDrift) 3.5f else 3.2f) * dt)
            val maxAngle = (if (surface == Surface.ICE) 0.75f else if (surface == Surface.DEEP) 0.35f else 0.55f) * (if (type == Vehicle.BIKE) 0.8f else 1f)
            driftYaw += (st * maxAngle * drift - driftYaw) * min(1f, 5f * dt)
            if (drift > 0.5f) driftTime += dt
            else if (driftTime > 0f) {
                if (driftTime > 0.9f && isPlayer) ev?.onDrift(this, (driftTime * 110f).toInt() / 10 * 10, driftTime)
                driftTime = 0f
            }
            if (drift > 0.3f) turboMeter = min(1f, turboMeter + 0.09f * drift * dt)
            slideAmount = max(slideAmount, drift * 0.5f)
            // steering (a drifting machine rotates a little tighter)
            val sf = max(0.4f, min(1f, abs(vf) / 5f)) * (1f / (1f + abs(vf) / 25f)) * (1f + 0.22f * drift)
            heading += st * Tune.TURN_RATE * steerK * type.turn * sf * (if (vf < 0f) -1f else 1f) * dt
            vf -= vf * 0.06f * drift * dt   // scrubbing sideways costs a little speed
            // slope acceleration
            val e = 0.8f
            var gx = (groundHeight(track, x + e, z) - groundHeight(track, x - e, z)) / (2f * e)
            var gz = (groundHeight(track, x, z + e) - groundHeight(track, x, z - e)) / (2f * e)
            val gl = sqrt(gx * gx + gz * gz)
            if (gl > 0.6f) { gx *= 0.6f / gl; gz *= 0.6f / gl }
            // re-compose velocity with the (possibly changed) heading
            val c2 = cos(heading); val s2 = sin(heading)
            vx = vf * c2 - vl * s2
            vz = vf * s2 + vl * c2
            vx -= Tune.G * 0.5f * gx * dt
            vz -= Tune.G * 0.5f * gz * dt
            // visual attitude
            val slopeAlong = atan(gx * c2 + gz * s2)
            val slopeSide = atan(-gx * s2 + gz * c2)
            val lean = st * 0.30f * type.lean * min(1f, speed / 15f) + (vl / 25f)
            if (crashTimer > 0f) {
                pitch += crashSpinP * dt; roll += crashSpinR * dt
                vx *= exp(-2.2f * dt); vz *= exp(-2.2f * dt)
            } else {
                pitch += wrapPi(slopeAlong - pitch) * min(1f, 8f * dt)
                roll += wrapPi((-slopeSide + lean) - roll) * min(1f, 8f * dt)
            }
            steerVisual += (st - steerVisual) * min(1f, 12f * dt)
        } else {
            airTime += dt
            slideAmount = 0f
            // small hops keep the drift going; a real jump unwinds it
            if (airTime > 0.35f) { drift = approach(drift, 0f, 2f * dt); driftYaw *= exp(-3f * dt); hardSteer = 0f }
            heading += st * 0.35f * dt
            vy -= Tune.G * dt
            val vh = sqrt(vx * vx + vz * vz)
            val base = atan2(vy, max(0.1f, vh))
            if (crashTimer > 0f) {
                pitch += crashSpinP * dt; roll += crashSpinR * dt
            } else {
                val both = trick1 && trick2 && ctrl
                if (both) {
                    spinVis += Tune.SPIN_RATE * type.trick * up.trick * dt; spinAcc += Tune.SPIN_RATE * type.trick * up.trick * dt
                } else {
                    spinVis = approach(spinVis, Tune.TWO_PI * Math.round(spinVis / Tune.TWO_PI), 5f * dt)
                }
                if (isPlayer && ctrl && !both && brake > 0.5f) { superT += dt; superPose = approach(superPose, 1f, 5f * dt) }
                else superPose = approach(superPose, 0f, 4f * dt)
                if (trick1 && ctrl && !both) {
                    pitch += Tune.FLIP_RATE * type.trick * up.trick * dt; flipAcc += Tune.FLIP_RATE * type.trick * up.trick * dt
                } else {
                    val tgt = base + Tune.TWO_PI * Math.round((pitch - base) / Tune.TWO_PI)
                    pitch = approach(pitch, tgt, 4.5f * dt)
                }
                if (trick2 && ctrl && !both) {
                    roll += Tune.ROLL_RATE * type.trick * up.trick * dt; rollAcc += Tune.ROLL_RATE * type.trick * up.trick * dt
                } else {
                    val tgt = Tune.TWO_PI * Math.round(roll / Tune.TWO_PI)
                    roll = approach(roll, tgt, 4.5f * dt)
                }
            }
        }

        // ---- integrate ----
        val oldY = y
        val oldX = x; val oldZ = z
        x += vx * dt
        z += vz * dt

        // ---- walls and ground contact ----
        track.project(x, z, pos)
        collideWalls(track, ev)
        collideRocks(track, ev)
        collideTrees(track, ev)
        var gNew = track.heightAt(x, z, pos)
        if (onGround && gNew - oldY > 0.6f) {
            // a vertical step: bonk into it instead of being launched
            val sp = speed
            x = oldX; z = oldZ
            vx *= 0.2f; vz *= 0.2f
            track.project(x, z, pos)
            gNew = track.heightAt(x, z, pos)
            if (sp > 6f) ev?.onWall(this, sp * 0.5f)
        }
        if (onGround) {
            val yb = oldY + vy * dt - 0.5f * Tune.G * dt * dt
            if (yb > gNew + 0.04f) {
                // ground fell away faster than gravity: take off
                onGround = false
                airTime = 0f
                y = yb
                vy -= Tune.G * dt
            } else {
                y = gNew
                vy = ((gNew - oldY) / dt).coerceIn(-14f, 14f)
            }
        } else {
            y += vy * dt
            if (y <= gNew) land(track, gNew, ev)
        }
        // safety: never sink under the ground
        if (y < gNew - 0.5f) { y = gNew }
        if (onGround) y = gNew

        val offRoad = abs(pos.d) > track.halfWidth(pos.s) + 0.5f
        standVis += ((if (!onGround && airTime > 0.15f && crashTimer <= 0f) 1f else 0f) - standVis) * min(1f, 6f * dt)
        if (speed > topSpeed && onGround) topSpeed = speed
        stuckTime = if ((speed < 1.5f || (offRoad && speed < 8f)) && !frozen && crashTimer <= 0f) stuckTime + dt else 0f
    }

    private fun land(track: Track, g: Float, ev: SledEvents?) {
        val impact = -vy
        compress = min(0.32f, max(compress, impact / 32f))
        val real = airTime > 0.3f
        val c = cos(heading); val sn = sin(heading)
        val e = 0.8f
        val gx = (groundHeight(track, x + e, z) - groundHeight(track, x - e, z)) / (2f * e)
        val gz = (groundHeight(track, x, z + e) - groundHeight(track, x, z - e)) / (2f * e)
        val slopeAlong = atan(gx * c + gz * sn)
        val slopeSide = atan(-gx * sn + gz * c)
        y = g
        onGround = true
        if (real) {
            val ep = wrapPi(pitch - slopeAlong)
            val er = wrapPi(roll + slopeSide)
            pitch = slopeAlong + ep
            roll = -slopeSide + er
            val tol = if (isPlayer) type.crashTol * up.crashTol else 1f
            val es = wrapPi(spinVis)
            // landing still stretched out in a superman, or sideways from a spin, is a wipe-out
            val bad = (abs(ep) > 0.85f * tol || abs(er) > 0.95f * tol || abs(es) > 0.9f || superPose > 0.55f) && invuln <= 0f
            if (bad) {
                startCrash(ev)
            } else {
                val flips = floor(flipAcc / Tune.TWO_PI + 0.2f).toInt()
                val rolls = floor(rollAcc / Tune.TWO_PI + 0.2f).toInt()
                val spins = floor(spinAcc / Tune.TWO_PI + 0.2f).toInt()
                val supers = (superT / 0.5f).toInt().coerceAtMost(3)
                val n = flips + rolls + spins + supers
                if (n > 0) {
                    val base = 300 * flips + 250 * rolls + 350 * spins + 200 * supers
                    val pts = (base * (1f + 0.5f * (n - 1)) * comboMult).toInt()
                    val parts = ArrayList<String>()
                    if (flips > 0) parts.add(if (flips > 1) "ПОДВІЙНЕ САЛЬТО" else "САЛЬТО")
                    if (rolls > 0) parts.add(if (rolls > 1) "ПОДВІЙНА БОЧКА" else "БОЧКА")
                    if (spins > 0) parts.add(if (spins > 1) "ПОДВІЙНИЙ ГВИНТ" else "ГВИНТ")
                    if (supers > 0) parts.add("СУПЕРМЕН")
                    lastTrickName = parts.joinToString(" + ") + if (comboMult > 1) "  x$comboMult" else ""
                    trickScore += pts
                    if (pts > bestCombo) bestCombo = pts
                    turboMeter = min(1f, turboMeter + 0.3f * flips + 0.25f * rolls + 0.3f * spins + 0.15f * supers)
                    comboMult = (comboMult + 1).coerceAtMost(5)
                    comboTimer = 6f
                    ev?.onTrick(this, pts, flips, rolls)
                }
                ev?.onLand(this, impact)
            }
        } else if (impact > 6f) {
            ev?.onLand(this, impact * 0.5f)
        }
        flipAcc = 0f; rollAcc = 0f; spinAcc = 0f; spinVis = 0f; superT = 0f; superPose = 0f
        // vertical speed now follows the surface
        vy = 0f
    }

    private fun startCrash(ev: SledEvents?) {
        crashTimer = 1.1f
        crashCount++
        vx *= 0.35f; vz *= 0.35f
        crashSpinP = 7f * (if (Math.random() < 0.5) 1f else -1f)
        crashSpinR = 5f * (if (Math.random() < 0.5) 1f else -1f)
        flipAcc = 0f; rollAcc = 0f; spinAcc = 0f; spinVis = 0f; superT = 0f; superPose = 0f
        comboMult = 1; comboTimer = 0f
        ev?.onCrash(this)
    }

    /** Called when a collision with rocks makes the sled wipe out. */
    fun wipeOut(ev: SledEvents?) {
        if (crashTimer <= 0f && invuln <= 0f) startCrash(ev)
    }

    private fun collideWalls(track: Track, ev: SledEvents?) {
        val wall = track.wallDist(pos.s)
        if (abs(pos.d) > wall) {
            val sign = if (pos.d > 0f) 1f else -1f
            val tx = track.tanX(pos.s); val tz = track.tanZ(pos.s)
            val nx = -tz * sign; val nz = tx * sign   // outward normal
            val over = abs(pos.d) - wall
            x -= nx * over; z -= nz * over
            val vn = vx * nx + vz * nz
            if (vn > 0f) {
                vx -= 1.25f * vn * nx; vz -= 1.25f * vn * nz
                vx *= 0.94f; vz *= 0.94f
                if (vn > 5f) ev?.onWall(this, vn)
            }
            pos.d = sign * wall
        }
    }

    fun collideRocks(track: Track, ev: SledEvents?) {
        for (c in track.cabins) {
            val dx = x - c.x; val dz = z - c.z
            if (abs(dx) > 8f || abs(dz) > 8f) continue
            val dist = sqrt(dx * dx + dz * dz)
            val minD = 4.3f + Tune.SLED_RADIUS
            if (dist < minD && dist > 0.001f) {
                val nx = dx / dist; val nz = dz / dist
                x += nx * (minD - dist); z += nz * (minD - dist)
                val vn = vx * nx + vz * nz
                if (vn < 0f) { vx -= 1.3f * vn * nx; vz -= 1.3f * vn * nz; vx *= 0.6f; vz *= 0.6f; if (-vn > 5f) ev?.onWall(this, -vn); if (-vn > 18f) wipeOut(ev) }
            }
        }
        for (r in track.rocks) {
            val dx = x - r.x; val dz = z - r.z
            if (abs(dx) > 6f || abs(dz) > 6f) continue
            val dist = sqrt(dx * dx + dz * dz)
            val minD = r.r + Tune.SLED_RADIUS
            if (dist < minD && dist > 0.001f) {
                val nx = dx / dist; val nz = dz / dist
                x += nx * (minD - dist); z += nz * (minD - dist)
                val vn = vx * nx + vz * nz
                if (vn < 0f) {
                    vx -= 1.4f * vn * nx; vz -= 1.4f * vn * nz
                    vx *= 0.75f; vz *= 0.75f
                    if (-vn > 5f) ev?.onWall(this, -vn)
                    if (-vn > 20f) wipeOut(ev)
                }
            }
        }
    }

    private fun collideTrees(track: Track, ev: SledEvents?) {
        val t = track.treeHit(x, z, Tune.SLED_RADIUS * 0.8f) ?: return
        val dx = x - t.x; val dz = z - t.z
        val dist = sqrt(dx * dx + dz * dz).coerceAtLeast(0.01f)
        val minD = t.trunk + Tune.SLED_RADIUS * 0.8f
        val nx = dx / dist; val nz = dz / dist
        x += nx * (minD - dist); z += nz * (minD - dist)
        val vn = vx * nx + vz * nz
        if (vn < 0f) {
            vx -= 1.3f * vn * nx; vz -= 1.3f * vn * nz
            vx *= 0.6f; vz *= 0.6f
            if (-vn > 4f) ev?.onWall(this, -vn)
            if (-vn > 16f) wipeOut(ev)
        }
    }

    /** Re-seat the sled on the track centre, used when stuck. */
    fun recover(track: Track) {
        val s = pos.s
        val hw = track.halfWidth(s)
        var d = pos.d.coerceIn(-hw + 2f, hw - 2f)
        if (track.inFork(s) && abs(d) < track.islandHalf(s) + 3f) d = (if (d < 0f) -1f else 1f) * (track.islandHalf(s) + 6f)
        place(track, s, d)
        heading = track.headingAt(s)
        vx = cos(heading) * 10f; vz = sin(heading) * 10f
        invuln = 1.5f
    }
}
