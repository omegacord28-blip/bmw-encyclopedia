package snowrush

import java.util.Random
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

enum class Species(val label: String, val walk: Float, val run: Float, val scare: Float, val hops: Boolean) {
    HARE("ЗАЄЦЬ", 1.0f, 13f, 26f, true),
    FOX("ЛИСИЦЯ", 1.4f, 10f, 24f, false),
    WOLF("ВОВК", 1.6f, 9f, 20f, false),
    BEAR("ВЕДМІДЬ", 1.0f, 6f, 14f, false),
    DEER("ОЛЕНЬ", 1.3f, 12f, 32f, false),
}

class Animal(val species: Species, var x: Float, var z: Float) {
    var y = 0f
    var heading = 0f
    var pitch = 0f
    var bob = 0f          // vertical offset (hops)
    var speed = 0f
    var phase = 0f        // leg / hop cycle
    var state = 0         // 0 idle, 1 wander, 2 flee
    var timer = 0f
    var tx = 0f; var tz = 0f
    val pos = TrackPos()
    var fleeing = false
    var howlTimer = 8f
}

/** Wildlife beside the road: wanders, freezes, bolts away from approaching sleds. Pure logic (no GL). */
class Fauna(private val track: Track, seed: Long) {
    val animals = ArrayList<Animal>()
    /** kind: 0 howl, 1 bark, 2 squeak, 3 growl */
    var onEvent: ((Animal, Int) -> Unit)? = null
    private val rng = Random(seed * 31L + 7L)

    init {
        val mix = listOf(Species.HARE to 7, Species.FOX to 4, Species.WOLF to 3, Species.BEAR to 2, Species.DEER to 4)
        val p = TrackPos()
        for ((sp, n) in mix) {
            var placed = 0; var tries = 0
            while (placed < n && tries < 200) {
                tries++
                val s = rng.nextFloat() * track.length
                val side = if (rng.nextBoolean()) 1 else -1
                val d = side * (track.halfWidth(s) + 9f + rng.nextFloat() * 36f)
                val x = track.xAt(s, d); val z = track.zAt(s, d)
                if (track.treeHit(x, z, 1.5f) != null) continue
                val a = Animal(sp, x, z)
                a.heading = rng.nextFloat() * 2f * PI.toFloat()
                a.timer = rng.nextFloat() * 4f
                a.howlTimer = 6f + rng.nextFloat() * 35f
                a.y = track.heightAt(x, z, a.pos)
                animals.add(a); placed++
            }
        }
        if (animals.isEmpty()) p.valid = false
    }

    private fun pickTarget(a: Animal) {
        val r = 6f + rng.nextFloat() * 14f
        val ang = rng.nextFloat() * 2f * PI.toFloat()
        a.tx = a.x + cos(ang) * r; a.tz = a.z + sin(ang) * r
    }

    fun update(dt: Float, sleds: List<Sled>) {
        for (a in animals) {
            val sp = a.species
            // nearest sled
            var nd = 1e9f; var nx = 0f; var nz = 0f
            for (s in sleds) {
                val dx = a.x - s.x; val dz = a.z - s.z
                val d2 = dx * dx + dz * dz
                if (d2 < nd) { nd = d2; nx = dx; nz = dz }
            }
            val dist = sqrt(nd)
            val speedHint = 1f
            if (dist < sp.scare && a.state != 2) {
                a.state = 2; a.timer = 2.5f + rng.nextFloat() * 1.5f
                when (sp) {
                    Species.FOX -> if (rng.nextFloat() < 0.5f) onEvent?.invoke(a, 1)
                    Species.HARE -> if (rng.nextFloat() < 0.6f) onEvent?.invoke(a, 2)
                    Species.BEAR -> onEvent?.invoke(a, 3)
                    else -> {}
                }
            }
            if (sp == Species.WOLF && a.state != 2) {
                a.howlTimer -= dt
                if (a.howlTimer <= 0f) { a.howlTimer = 25f + rng.nextFloat() * 30f; onEvent?.invoke(a, 0) }
            }
            a.timer -= dt
            when (a.state) {
                0 -> { a.speed = approach(a.speed, 0f, 6f * dt); if (a.timer <= 0f) { a.state = 1; pickTarget(a); a.timer = 6f + rng.nextFloat() * 6f } }
                1 -> {
                    val ang = atan2(a.tz - a.z, a.tx - a.x)
                    a.heading += wrapPi(ang - a.heading) * min(1f, 3f * dt)
                    a.speed = approach(a.speed, sp.walk, 3f * dt)
                    val dx = a.tx - a.x; val dz = a.tz - a.z
                    if (dx * dx + dz * dz < 2f || a.timer <= 0f) { a.state = 0; a.timer = 2f + rng.nextFloat() * 5f }
                }
                else -> {
                    // bolt directly away from the closest sled, bending away from the road
                    var away = atan2(nz, nx)
                    track.project(a.x, a.z, a.pos)
                    val hw = track.halfWidth(a.pos.s)
                    if (a.pos.dist < hw + 5f) {
                        val sign = if (a.pos.d > 0f) 1f else -1f
                        away = atan2(track.tanX(a.pos.s) * sign, -track.tanZ(a.pos.s) * sign)
                    }
                    a.heading += wrapPi(away - a.heading) * min(1f, 6f * dt)
                    a.speed = approach(a.speed, sp.run * speedHint, 14f * dt)
                    if (a.timer <= 0f && dist > sp.scare * 1.1f) { a.state = 0; a.timer = 2f + rng.nextFloat() * 3f }
                }
            }
            // move, avoiding trees and staying away from the racing line
            val c = cos(a.heading); val s = sin(a.heading)
            val nxp = a.x + c * a.speed * dt; val nzp = a.z + s * a.speed * dt
            if (track.treeHit(nxp, nzp, 0.5f) != null) {
                a.heading += 1.2f; a.speed *= 0.5f
            } else { a.x = nxp; a.z = nzp }
            track.project(a.x, a.z, a.pos)
            val hw = track.halfWidth(a.pos.s)
            if (a.pos.dist < hw + 3f && a.state != 2) { a.state = 1; a.tx = a.x + (a.x - track.xAt(a.pos.s, 0f)) * 1.5f; a.tz = a.z + (a.z - track.zAt(a.pos.s, 0f)) * 1.5f; a.timer = 5f }
            if (a.pos.dist > 75f) { a.tx = track.xAt(a.pos.s, if (a.pos.d > 0) hw + 20f else -hw - 20f); a.tz = track.zAt(a.pos.s, if (a.pos.d > 0) hw + 20f else -hw - 20f); a.state = 1; a.timer = 6f }
            val g = track.heightAt(a.x, a.z, a.pos)
            // cycle speed follows ground speed
            val stride = if (sp.hops) 0.55f else 1.3f
            a.phase += a.speed * dt * stride * (if (a.state == 2) 1.0f else 1.4f)
            if (sp.hops && a.speed > 0.3f) {
                val hop = abs(sin(a.phase * 1.6f))
                a.bob = hop * (0.2f + 0.45f * min(1f, a.speed / sp.run))
                a.pitch = (cos(a.phase * 1.6f)) * 0.4f * min(1f, a.speed / 6f)
            } else {
                a.bob = 0f
                a.pitch += (0f - a.pitch) * min(1f, 8f * dt)
            }
            a.y = g
        }
    }
}
