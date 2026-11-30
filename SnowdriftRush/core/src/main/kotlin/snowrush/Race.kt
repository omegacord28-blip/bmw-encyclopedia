package snowrush

import java.util.Random
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/** Steers one AI sled along the track with its own pace, lane habits and occasional mistakes. */
class AiDriver(private val track: Track, private val sled: Sled, private val skill: Float, private val mistakes: Float, seed: Long) {
    private val rng = Random(seed)
    private var lane = 0f
    private var laneTarget = 0f
    private var laneTimer = rng.nextFloat() * 3f
    private var mistakeTimer = 4f + rng.nextFloat() * 10f
    private var mistakeLeft = 0f
    private var mistakeSteer = 0f
    private var mistakeBrake = false
    private var forkSide = if (sled.type == Vehicle.BIKE) 1f else if (rng.nextBoolean()) 1f else -1f
    private var turboTimer = 0f

    private fun maxSpeedForRadius(r: Float): Float {
        val reff = 0.85f * r
        return (-25f + sqrt(625f + 170f * reff)) / 2f
    }

    fun update(dt: Float, rubber: Float) {
        val sp = sled.speed
        val s = sled.pos.s
        laneTimer -= dt
        if (laneTimer <= 0f) {
            laneTarget = (rng.nextFloat() * 2f - 1f) * 4.5f
            laneTimer = 3f + rng.nextFloat() * 5f
            if (rng.nextFloat() < 0.15f && sled.type != Vehicle.BIKE) forkSide = -forkSide
        }
        lane += (laneTarget - lane) * min(1f, dt * 0.8f)

        val look = 9f + sp * 0.55f
        val sLook = s + look
        var targetD = lane
        val hwL = track.halfWidth(sLook)
        // fork: commit to a branch well before the island appears
        val fb = smooth((sLook - (track.forkS0 - 130f)) / 70f) * smooth((track.forkS1 + 5f - sLook) / 30f)
        if (fb > 0f) {
            val center = (Track.HW0 + Track.FORK_EXTRA + 8.5f) * 0.5f   // middle of a fully open branch
            targetD = lane * (1f - fb) + forkSide * center * fb
        }
        targetD = targetD.coerceIn(-(hwL - 2.5f), hwL - 2.5f)
        val tx = track.xAt(sLook, targetD); val tz = track.zAt(sLook, targetD)
        val want = atan2(tz - sled.z, tx - sled.x)
        val err = wrapPi(want - sled.heading)
        var steer = (err * 2.0f).coerceIn(-1f, 1f)

        // mistakes
        mistakeTimer -= dt
        if (mistakeLeft > 0f) {
            mistakeLeft -= dt
            steer = (steer + mistakeSteer).coerceIn(-1f, 1f)
        } else if (mistakeTimer <= 0f) {
            mistakeTimer = (6f + rng.nextFloat() * 16f) / max(0.2f, mistakes)
            mistakeLeft = 0.5f + rng.nextFloat() * 0.8f
            mistakeSteer = (if (rng.nextBoolean()) 1f else -1f) * (0.4f + rng.nextFloat() * 0.5f)
            mistakeBrake = rng.nextFloat() < 0.4f
        }

        // target speed from the sharpest curve ahead
        var kMax = 0f
        val span = 25f + sp * 1.6f
        var o = 0f
        while (o <= span) {
            kMax = max(kMax, abs(track.curvAt(s + o)))
            o += 8f
        }
        val r = if (kMax < 0.0006f) 2000f else 1f / kMax
        var vTarget = min(maxSpeedForRadius(r), Tune.MAX_SPEED * 0.97f) * skill * rubber
        when (sled.surface) {
            Surface.ICE -> vTarget *= 0.8f
            Surface.DEEP -> vTarget *= 0.6f
            else -> {}
        }
        if (track.forkEnv(s) > 0.3f && forkSide < 0f) vTarget = min(vTarget, 30f)  // ice branch: careful
        if (mistakeLeft > 0f && mistakeBrake) vTarget *= 0.7f

        sled.steer = steer
        sled.throttle = if (sp < vTarget) 1f else 0f
        sled.brake = if (sp > vTarget + 2.5f) ((sp - vTarget) / 8f).coerceIn(0.2f, 1f) else 0f
        sled.trick1 = false; sled.trick2 = false
        // short turbo bursts on straights once the meter is reasonably full
        sled.turboMeter = min(1f, sled.turboMeter + 0.035f * dt)
        if (turboTimer > 0f) {
            turboTimer -= dt
            sled.turbo = true
        } else {
            sled.turbo = false
            if (sled.turboMeter > 0.5f && kMax < 0.003f && sled.onGround && sp > 22f && sled.surface == Surface.SNOW &&
                rng.nextFloat() < 0.01f) turboTimer = 1.2f + rng.nextFloat() * 1.5f
        }
    }
}

class PlayerInput {
    var steer = 0f
    var throttle = 0f
    var brake = 0f
    var turbo = false
    var trick1 = false
    var trick2 = false
}

enum class RaceState { COUNTDOWN, RACING, FINISHED }

class ResultRow(val name: String, val place: Int, val time: Float, val finished: Boolean, val gap: Float, val bestLap: Float, val isPlayer: Boolean, val tricks: Int, val out: Boolean = false)

/** A coin or a turbo canister floating above the road. */
class Pickup(val kind: Int, val x: Float, val y: Float, val z: Float, val phase: Float) {
    var timer = 0f
    val active get() = timer <= 0f
    companion object { const val COIN = 0; const val TURBO = 1 }
}

/** Game modes. Solo modes have no AI riders. */
enum class Mode(val label: String, val desc: String, val solo: Boolean) {
    RACE("ГОНКА", "6 ГОНЩИКІВ, ХТО ПЕРШИЙ", false),
    TIME_TRIAL("НА ЧАС", "САМ ПРОТИ ПРИВИДА КОЛА", true),
    ELIMINATION("ВИБУВАННЯ", "КОЖНІ 30 С ОСТАННІЙ ВИЛІТАЄ", false),
    TRICK_ATTACK("ТРЮК-АТАКА", "2 ХВИЛИНИ: МАКСИМУМ ОЧОК", true);

    companion object {
        const val ELIM_INTERVAL = 30f
        const val TRICK_TIME = 120f
    }
}

interface RaceEvents : SledEvents {
    fun onCountdown(n: Int) {}
    fun onGo() {}
    fun onLap(s: Sled, lapTime: Float, lap: Int, best: Boolean) {}
    fun onFinish(s: Sled, place: Int) {}
    fun onFall(s: Sled) {}
    fun onEliminated(s: Sled, left: Int) {}
    fun onPickup(s: Sled, kind: Int) {}
}

/** Owns the six sleds and runs the whole race simulation with a fixed time step. */
class Race(
    val track: Track, val laps: Int = track.def.laps, val seed: Long = System.nanoTime(), var events: RaceEvents? = null,
    val playerVehicle: Vehicle = Vehicle.SLED,
    val difficulty: Int = 1,
    val mode: Mode = Mode.RACE,
) {
    private val skillMul = floatArrayOf(0.93f, 1.0f, 1.045f)[difficulty.coerceIn(0, 2)]
    private val bandLo = floatArrayOf(-0.09f, -0.05f, -0.03f)[difficulty.coerceIn(0, 2)]
    private val bandHi = floatArrayOf(0.04f, 0.06f, 0.08f)[difficulty.coerceIn(0, 2)]
    private val mistakeMul = floatArrayOf(1.5f, 1.0f, 0.6f)[difficulty.coerceIn(0, 2)]
    companion object {
        val NAMES = arrayOf("ТИ", "ВОВК", "ЛИСА", "ЯСЕН", "КРИГА", "БУРАН")
        val BODY = intArrayOf(0xE8401C, 0x2C6BE0, 0x2FA84F, 0xE8C21C, 0x8A3FD0, 0xE8E8F0)
        val SUIT = intArrayOf(0x1B1F2A, 0xF2F2F2, 0xF0A020, 0x2A2A8A, 0xE04080, 0x20A0A0)
        const val COUNTDOWN_TIME = 4.0f
        const val PLAYER_SLOT = 4
    }

    val rng = Random(seed)
    val sleds = ArrayList<Sled>()
    val fauna = Fauna(track, seed)
    private val recorder = GhostRecorder()
    val replay: ReplayRecorder
    /** Seconds until the next elimination (elimination mode). */
    var elimTimer = Mode.ELIM_INTERVAL
    private var outCount = 0
    /** Coins and turbo canisters along the road. */
    val pickups = ArrayList<Pickup>()
    /** Coins the player picked up in this race. */
    var coinsCollected = 0
    val active get() = sleds.count { !it.out }
    /** Ghost of the lap the player has just completed (set right before onLap). */
    var lastLapGhost: Ghost? = null
    /** Ghost to race against (best lap on this track), or null. */
    var ghost: Ghost? = null
    val drivers = ArrayList<AiDriver?>()
    val input = PlayerInput()
    var state = RaceState.COUNTDOWN
    var clock = 0f              // racing time (starts at GO)
    var countdown = COUNTDOWN_TIME
    private var lastCount = 99
    private var acc = 0f
    val player: Sled get() = sleds[0]
    var playerFinishedAt = -1f
    var newBestLap = false
    var newBestRace = false
    var resultTimer = 0f
    private var cooldownDriver: AiDriver? = null

    private val proxy = object : SledEvents {
        override fun onLand(s: Sled, impact: Float) { events?.onLand(s, impact) }
        override fun onCrash(s: Sled) { events?.onCrash(s) }
        override fun onTrick(s: Sled, points: Int, flips: Int, rolls: Int) { events?.onTrick(s, points, flips, rolls) }
        override fun onWall(s: Sled, speed: Float) { events?.onWall(s, speed) }
        override fun onTurboStart(s: Sled) { events?.onTurboStart(s) }
        override fun onDrift(s: Sled, points: Int, seconds: Float) { events?.onDrift(s, points, seconds) }
    }

    init {
        val skills = floatArrayOf(0.985f, 0.96f, 0.94f, 0.915f, 0.89f)
        // shuffle which AI gets which skill
        val order = (0 until 5).toMutableList()
        order.shuffle(rng)
        val n = if (mode.solo) 1 else 6
        for (i in 0 until n) {
            sleds.add(Sled(i, NAMES[i], i == 0, BODY[i], SUIT[i]).also { it.type = if (i == 0) playerVehicle else if (i == 2 || i == 4) Vehicle.BIKE else Vehicle.SLED })
        }
        // grid: two columns, rows of 8 m behind the line. Slot 0 = pole.
        val slotOf = IntArray(6)
        var next = 0
        for (i in 1 until 6) {
            if (next == PLAYER_SLOT) next++
            slotOf[i] = next++
        }
        slotOf[0] = PLAYER_SLOT
        for (i in 0 until n) {
            val slot = slotOf[i]
            val row = slot / 2
            val col = slot % 2
            val s = track.length - 7f - row * 8f
            val d = if (col == 0) -3.2f else 3.2f
            val sl = sleds[i]
            sl.place(track, s, d)
            sl.prevS = sl.pos.s
            sl.lapCount = -1
            if (i == 0) drivers.add(null)
            else drivers.add(AiDriver(track, sl, skills[order[i - 1]] * skillMul, (0.5f + rng.nextFloat() * 1.2f) * mistakeMul, seed + i * 97L))
        }
        for (sl in sleds) { sl.frozen = true }
        replay = ReplayRecorder(n)
        buildPickups()
    }

    /** Lines of five coins and single turbo canisters every ~100 m, never on the fork or the start straight. */
    private fun buildPickups() {
        val r = Random(track.def.id.hashCode().toLong() + 77L)
        var s = 110f
        var g = 0
        while (s < track.length - 70f) {
            val inFork = track.forkS0 >= 0f && s > track.forkS0 - 30f && s < track.forkS1 + 30f
            if (!inFork) {
                val hw = track.halfWidth(s) - 2.5f
                val d = (r.nextFloat() * 2f - 1f) * hw * 0.8f
                if (g % 3 == 2) {
                    add(Pickup.TURBO, s, d, r)
                } else {
                    for (k in 0 until 5) add(Pickup.COIN, s + k * 5f, d, r)
                }
                g++
            }
            s += 85f + r.nextFloat() * 35f
        }
    }

    private fun add(kind: Int, s: Float, d: Float, r: Random) {
        val x = track.xAt(s, d); val z = track.zAt(s, d)
        pickups.add(Pickup(kind, x, track.heightAt(x, z) + 1.05f, z, r.nextFloat() * 6.28f))
    }

    private fun collectPickups(dt: Float) {
        for (p in pickups) {
            if (!p.active) { p.timer -= dt; continue }
            for (sl in sleds) {
                if (sl.out || sl.crashed) continue
                if (p.kind == Pickup.COIN && !sl.isPlayer) continue
                val dx = sl.x - p.x; val dz = sl.z - p.z
                if (dx * dx + dz * dz > 2.1f * 2.1f || abs(sl.y + 0.6f - p.y) > 2.2f) continue
                if (p.kind == Pickup.COIN) { coinsCollected++; p.timer = 25f }
                else { sl.turboMeter = min(1f, sl.turboMeter + 0.4f); p.timer = 12f }
                events?.onPickup(sl, p.kind)
                break
            }
        }
    }

    /** Takes [sl] out of an elimination race and parks it at the roadside. */
    private fun eliminate(sl: Sled) {
        outCount++
        sl.out = true; sl.outOrder = outCount
        sl.frozen = true; sl.turboActive = false
        val s = sl.pos.s
        val side = if (sl.pos.d >= 0f) 1f else -1f
        sl.place(track, s, side * (track.halfWidth(s) + 2.6f))
        events?.onEliminated(sl, active)
        val p = sleds[0]
        if (sl === p || (active == 1 && !p.out)) {
            p.finished = true; p.finishedDriving = true; p.finishTime = clock
            state = RaceState.FINISHED; playerFinishedAt = clock; resultTimer = 0f
            updateRanks()
            events?.onFinish(p, p.rank)
        }
    }

    fun lapOf(s: Sled) = (s.lapCount + 1).coerceIn(1, laps)

    fun update(frameDt: Float) {
        acc += min(frameDt, 0.1f)
        while (acc >= Tune.DT) {
            acc -= Tune.DT
            step(Tune.DT)
        }
    }

    private fun step(dt: Float) {
        when (state) {
            RaceState.COUNTDOWN -> {
                countdown -= dt
                val n = kotlin.math.ceil(countdown - 1f).toInt()   // 3,2,1,0=GO
                if (n < lastCount && n >= 0) { lastCount = n; if (n > 0) events?.onCountdown(n) }
                if (countdown <= 1f && sleds[0].frozen) {
                    for (sl in sleds) sl.frozen = false
                    events?.onGo()
                    state = RaceState.RACING
                    clock = 0f
                }
            }
            RaceState.RACING -> {
                clock += dt
                if (mode == Mode.ELIMINATION) {
                    elimTimer -= dt
                    if (elimTimer <= 0f) {
                        elimTimer = Mode.ELIM_INTERVAL
                        sleds.filter { !it.out }.minByOrNull { it.progress }?.let { eliminate(it) }
                    }
                }
                if (mode == Mode.TRICK_ATTACK && clock >= Mode.TRICK_TIME) {
                    val p = sleds[0]
                    p.finished = true; p.finishedDriving = true; p.finishTime = clock
                    state = RaceState.FINISHED; playerFinishedAt = clock; resultTimer = 0f
                    events?.onFinish(p, 1)
                }
            }
            RaceState.FINISHED -> { clock += dt; resultTimer += dt }
        }
        if (state == RaceState.COUNTDOWN) {
            for (sl in sleds) { sl.throttle = 0f; sl.brake = 0f; sl.steer = 0f; sl.turbo = false }
        } else {
            val p = sleds[0]
            if (p.out) {
            } else if (!p.finished) {
                p.steer = input.steer; p.throttle = input.throttle; p.brake = input.brake
                p.turbo = input.turbo; p.trick1 = input.trick1; p.trick2 = input.trick2
            } else {
                // after the flag the player's sled cruises on autopilot
                if (cooldownDriver == null) cooldownDriver = AiDriver(track, p, 0.8f, 0.0f, 5L)
                cooldownDriver!!.update(dt, 1f)
            }
            for (i in 1 until sleds.size) {
                val sl = sleds[i]
                if (sl.out) continue
                val gap = (p.progress - sl.progress)
                val rubber = if (sl.finished) 0.85f else 1f + (gap / 400f).coerceIn(bandLo, bandHi)
                drivers[i]?.update(dt, rubber)
            }
        }
        for (sl in sleds) {
            if (sl.out) continue
            sl.update(dt, track, proxy)
            trackLaps(sl)
            if (sl.stuckTime > 2.0f && state == RaceState.RACING) { sl.recover(track); sl.stuckTime = 0f }
            // mountain road: fell off the edge into the valley -> back on the road
            if (track.def.climb > 0f && state != RaceState.COUNTDOWN) {
                val below = track.roadHeight(sl.pos.s, 0f) - sl.y
                if (sl.pos.dist > track.halfWidth(sl.pos.s) + 8f && below > 7f) sl.fallTime += dt else sl.fallTime = 0f
                if (sl.fallTime > 1.0f) { sl.fallTime = 0f; events?.onFall(sl); sl.recover(track) }
            }
        }
        collideSleds()
        if (state != RaceState.COUNTDOWN) collectPickups(dt)
        val pl = sleds[0]
        if (state == RaceState.RACING && pl.lapCount >= 0 && !pl.finished) recorder.tick(dt, pl)
        fauna.update(dt, sleds)
        if (state != RaceState.COUNTDOWN) replay.tick(dt, sleds)
        updateRanks()
    }

    private fun trackLaps(sl: Sled) {
        val s = sl.pos.s
        val prev = sl.prevS
        if (prev > track.length * 0.75f && s < track.length * 0.25f) {
            sl.lapCount++
            if (sl.lapCount == 0) {
                sl.lapStart = clock
                if (sl.isPlayer) recorder.reset(sl)
            } else if (sl.lapCount >= 1) {
                val lt = clock - sl.lapStart
                sl.lapStart = clock
                sl.lastLap = lt
                val best = lt < sl.bestLap
                if (best) sl.bestLap = lt
                if (sl.isPlayer) { lastLapGhost = recorder.finish(sl); recorder.reset(sl) }
                events?.onLap(sl, lt, sl.lapCount, best && sl.isPlayer)
                if (sl.lapCount >= laps && !sl.finished) {
                    sl.finished = true
                    sl.finishedDriving = true
                    sl.finishTime = clock
                    val place = sleds.count { it.finished }
                    sl.rank = place
                    events?.onFinish(sl, place)
                    if (sl.isPlayer) { state = RaceState.FINISHED; playerFinishedAt = clock; resultTimer = 0f }
                }
            }
        } else if (prev < track.length * 0.25f && s > track.length * 0.75f) {
            sl.lapCount--
        }
        sl.prevS = s
        sl.progress = sl.lapCount * track.length + s
    }

    private fun collideSleds() {
        val r2 = 2f * Tune.SLED_RADIUS
        for (i in 0 until sleds.size) for (j in i + 1 until sleds.size) {
            val a = sleds[i]; val b = sleds[j]
            if (a.out || b.out) continue
            val dx = b.x - a.x; val dz = b.z - a.z
            if (abs(dx) > r2 || abs(dz) > r2) continue
            if (abs(a.y - b.y) > 1.6f) continue
            val dist = sqrt(dx * dx + dz * dz)
            if (dist >= r2 || dist < 0.001f) continue
            val nx = dx / dist; val nz = dz / dist
            val push = (r2 - dist) * 0.5f
            a.x -= nx * push; a.z -= nz * push
            b.x += nx * push; b.z += nz * push
            val rel = (b.vx - a.vx) * nx + (b.vz - a.vz) * nz
            if (rel < 0f) {
                val jv = -rel * 0.65f
                a.vx -= nx * jv; a.vz -= nz * jv
                b.vx += nx * jv; b.vz += nz * jv
                if (-rel > 6f) { events?.onWall(a, -rel * 0.6f) }
            }
        }
    }

    private fun updateRanks() {
        val order = sleds.sortedWith(Comparator { a, b ->
            if (a.out || b.out) { if (a.out && b.out) b.outOrder.compareTo(a.outOrder) else if (a.out) 1 else -1 }
            else if (a.finished && b.finished) a.finishTime.compareTo(b.finishTime)
            else if (a.finished) -1 else if (b.finished) 1
            else b.progress.compareTo(a.progress)
        })
        for ((i, s) in order.withIndex()) s.rank = i + 1
    }

    /** Final table. Sleds that did not finish are ranked by progress with an estimated gap. */
    fun results(): List<ResultRow> {
        val order = sleds.sortedBy { it.rank }
        val winnerTime = order.firstOrNull { it.finished }?.finishTime ?: clock
        return order.map { s ->
            val remaining = max(0f, laps * track.length - s.progress)
            val est = if (s.finished) s.finishTime else clock + remaining / max(12f, s.speed.coerceAtLeast(20f))
            ResultRow(s.name, s.rank, est, s.finished, est - winnerTime, if (s.bestLap == Float.MAX_VALUE) 0f else s.bestLap, s.isPlayer, s.trickScore, s.out)
        }
    }

    // helpers for the HUD
    /** Lap time used to play back the ghost (negative = not running). */
    fun ghostTime(): Float = if (state == RaceState.RACING && player.lapCount >= 0 && !player.finished) clock - player.lapStart else -1f

    fun playerLapTime(): Float = if (player.lapCount < 0) 0f else clock - player.lapStart
}
