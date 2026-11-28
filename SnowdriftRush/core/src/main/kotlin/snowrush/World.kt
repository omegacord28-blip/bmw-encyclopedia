package snowrush

import com.badlogic.gdx.graphics.Mesh
import com.badlogic.gdx.graphics.glutils.ShaderProgram
import com.badlogic.gdx.utils.Disposable
import java.util.Random
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/** A block of static geometry that is drawn only when it is near the camera. */
class Chunk(val mesh: Mesh, val cx: Float, val cz: Float, val radius: Float)

/**
 * Builds all static, procedural scenery: ground, road strips, trees, rocks, flags, gates.
 * The work is split in stages so the loading screen can show progress.
 */
class World(private val track: Track, private val modern: Boolean = false) : Disposable {
    private val cell = if (modern) 6f else 8f
    companion object {
        const val BLOCK = 96f
        private val SNOW = Geo.rgb(0xB2C3DD)
        private val ICE = Geo.rgb(0x96D6F5)
        private val DEEP = Geo.rgb(0xDAE3F2)
        private val ISLAND = Geo.rgb(0xB9C9E0)
        private val RAMP = Geo.rgb(0xC4DCF2)
    }

    val chunks = ArrayList<Chunk>()
    private val bins = HashMap<Long, Geo>()
    private val rng = Random(2024L)
    private val pos = TrackPos()
    private val tmp = TrackPos()

    val stageNames = listOf("ТЕРЕН", "ТРАСА", "ЛІС", "ПРАПОРИ")
    val stages: List<() -> Unit> = listOf(::buildGround, ::buildRoad, ::buildDecor, ::finish)

    private fun bin(x: Float, z: Float): Geo {
        val bx = floor(x / BLOCK).toInt(); val bz = floor(z / BLOCK).toInt()
        val key = (bx.toLong() shl 32) xor (bz.toLong() and 0xffffffffL)
        return bins.getOrPut(key) { Geo() }
    }

    private fun hash(x: Int, z: Int): Float {
        var h = x * 374761393 + z * 668265263
        h = (h xor (h ushr 13)) * 1274126177
        return ((h xor (h ushr 16)) and 0xffff) / 65535f
    }

    // ---- ground -----------------------------------------------------------------------------------
    private fun groundHeight(x: Float, z: Float): Float {
        val h = track.heightAt(x, z, pos)
        val hw = track.halfWidth(pos.s)
        val dip = 1.3f * (1f - smooth((pos.dist - hw - 4f) / 4f))
        return h - dip
    }

    private fun buildGround() {
        val x0 = floor((track.minX - 270f) / cell) * cell
        val x1 = ceil((track.maxX + 270f) / cell) * cell
        val z0 = floor((track.minZ - 270f) / cell) * cell
        val z1 = ceil((track.maxZ + 270f) / cell) * cell
        val nx = ((x1 - x0) / cell).toInt(); val nz = ((z1 - z0) / cell).toInt()
        val hts = FloatArray((nx + 1) * (nz + 1))
        pos.valid = false
        for (j in 0..nz) for (i in 0..nx) {
            hts[j * (nx + 1) + i] = groundHeight(x0 + i * cell, z0 + j * cell)
        }
        fun nrm(i: Int, j: Int): FloatArray {
            val i0 = max(0, i - 1); val i1 = min(nx, i + 1); val j0 = max(0, j - 1); val j1 = min(nz, j + 1)
            val dx = (hts[j * (nx + 1) + i1] - hts[j * (nx + 1) + i0]) / ((i1 - i0) * cell)
            val dz = (hts[j1 * (nx + 1) + i] - hts[j0 * (nx + 1) + i]) / ((j1 - j0) * cell)
            val l = kotlin.math.sqrt(dx * dx + 1f + dz * dz)
            return floatArrayOf(-dx / l, 1f / l, -dz / l)
        }
        for (j in 0 until nz) for (i in 0 until nx) {
            val xa = x0 + i * cell; val za = z0 + j * cell
            val xb = xa + cell; val zb = za + cell
            val h00 = hts[j * (nx + 1) + i]; val h10 = hts[j * (nx + 1) + i + 1]
            val h01 = hts[(j + 1) * (nx + 1) + i]; val h11 = hts[(j + 1) * (nx + 1) + i + 1]
            val g = bin(xa + cell / 2, za + cell / 2)
            g.defaultAlpha = 0.5f
            val v = hash(i, j)
            val tint = 0.94f + 0.06f * v
            val bl = if (v > 0.8f) 0.93f else 1f
            val r = 0.93f * tint * bl; val gg = 0.96f * tint * bl; val b = 1.0f * tint
            val r2 = r * 0.98f; val g2 = gg * 0.98f
            if (modern) {
                val n00 = nrm(i, j); val n10 = nrm(i + 1, j); val n01 = nrm(i, j + 1); val n11 = nrm(i + 1, j + 1)
                if ((i + j) % 2 == 0) {
                    g.triN(xa, h00, za, xa, h01, zb, xb, h10, za, n00 + n01 + n10, r, gg, b)
                    g.triN(xb, h10, za, xa, h01, zb, xb, h11, zb, n10 + n01 + n11, r2, g2, b)
                } else {
                    g.triN(xa, h00, za, xa, h01, zb, xb, h11, zb, n00 + n01 + n11, r, gg, b)
                    g.triN(xa, h00, za, xb, h11, zb, xb, h10, za, n00 + n11 + n10, r2, g2, b)
                }
            } else if ((i + j) % 2 == 0) {
                g.tri(xa, h00, za, xa, h01, zb, xb, h10, za, r, gg, b)
                g.tri(xb, h10, za, xa, h01, zb, xb, h11, zb, r2, g2, b)
            } else {
                g.tri(xa, h00, za, xa, h01, zb, xb, h11, zb, r, gg, b)
                g.tri(xa, h00, za, xb, h11, zb, xb, h10, za, r2, g2, b)
            }
            g.defaultAlpha = 1f
        }
    }

    // ---- road ---------------------------------------------------------------------------------------
    private fun rowList(): FloatArray {
        val list = ArrayList<Float>()
        for (i in 0..track.n) list.add(min(i * track.ds, track.length))
        for (r in track.ramps) {
            list.add(r.s0); list.add(r.sLip - 0.02f); list.add(r.sLip + 0.02f)
            var s = r.s0 + r.moundStart
            while (s <= r.s0 + r.moundEnd) { list.add(s); s += 2f }
        }
        var s = track.forkS0
        while (s <= track.forkS1) { list.add(s); s += 2f }
        list.sort()
        val out = ArrayList<Float>()
        for (v in list) if (out.isEmpty() || v - out.last() > 0.01f) out.add(v)
        return out.toFloatArray()
    }

    private val LAT = 17  // laterals per row: centre + 8 on each side

    private fun laterals(s: Float, out: FloatArray) {
        val hw = track.halfWidth(s); val iw = track.islandHalf(s)
        val side = floatArrayOf(
            0f, iw * 0.5f, iw, iw + (hw - iw) * 0.25f, iw + (hw - iw) * 0.5f, iw + (hw - iw) * 0.75f,
            hw, hw + 3f, hw + Track.ROW_PAD,
        )
        // out[8] is the centre, out[8 + k] = +side[k], out[8 - k] = -side[k]
        for (k in 0..8) { out[8 + k] = side[k]; out[8 - k] = -side[k] }
    }

    private fun buildRoad() {
        val rows = rowList()
        val nr = rows.size
        val xs = Array(nr) { FloatArray(LAT) }
        val ys = Array(nr) { FloatArray(LAT) }
        val zs = Array(nr) { FloatArray(LAT) }
        val dd = Array(nr) { FloatArray(LAT) }
        for (r in 0 until nr) {
            val s = rows[r]
            laterals(s, dd[r])
            for (k in 0 until LAT) {
                val d = dd[r][k]
                xs[r][k] = track.xAt(s, d); zs[r][k] = track.zAt(s, d)
                ys[r][k] = track.roadHeight(s, d)
            }
        }
        // smooth vertex normals (road quads only; cliff faces stay flat)
        val vn = Array(nr) { FloatArray(LAT * 3) }
        val cliff = Array(nr - 1) { BooleanArray(LAT - 1) }
        if (modern) {
            for (r in 0 until nr - 1) for (k in 0 until LAT - 1) {
                val ex = xs[r + 1][k + 1] - xs[r][k]; val ey = ys[r + 1][k + 1] - ys[r][k]; val ez = zs[r + 1][k + 1] - zs[r][k]
                val fx = xs[r + 1][k] - xs[r][k + 1]; val fy = ys[r + 1][k] - ys[r][k + 1]; val fz = zs[r + 1][k] - zs[r][k + 1]
                var nx = ey * fz - ez * fy; var ny = ez * fx - ex * fz; var nz = ex * fy - ey * fx
                val l = kotlin.math.sqrt(nx * nx + ny * ny + nz * nz)
                if (l < 1e-5f) continue
                if (ny < 0f) { nx = -nx; ny = -ny; nz = -nz }
                if (ny / l < 0.45f) { cliff[r][k] = true; continue }
                for (rr in r..r + 1) for (kk in k..k + 1) {
                    vn[rr][kk * 3] += nx / l; vn[rr][kk * 3 + 1] += ny / l; vn[rr][kk * 3 + 2] += nz / l
                }
            }
            for (r in 0 until nr) for (k in 0 until LAT) {
                val x = vn[r][k * 3]; val y = vn[r][k * 3 + 1]; val z = vn[r][k * 3 + 2]
                val l = kotlin.math.sqrt(x * x + y * y + z * z)
                if (l < 1e-5f) { vn[r][k * 3 + 1] = 1f } else { vn[r][k * 3] = x / l; vn[r][k * 3 + 1] = y / l; vn[r][k * 3 + 2] = z / l }
            }
        }
        fun nv(r: Int, k: Int) = floatArrayOf(vn[r][k * 3], vn[r][k * 3 + 1], vn[r][k * 3 + 2])
        for (r in 0 until nr - 1) {
            val sMid = (rows[r] + rows[r + 1]) * 0.5f
            val stripe = if ((floor(sMid / 4f).toInt() and 1) == 0) 1f else 0.965f
            val onRamp = track.ramps.any { sMid >= it.s0 && sMid <= it.sLip }
            val onMound = track.ramps.any { sMid >= it.s0 + it.moundStart && sMid <= it.sEnd }
            for (k in 0 until LAT - 1) {
                val dm = (dd[r][k] + dd[r][k + 1] + dd[r + 1][k] + dd[r + 1][k + 1]) * 0.25f
                val w0 = abs(dd[r][k + 1] - dd[r][k]) + abs(dd[r + 1][k + 1] - dd[r + 1][k])
                if (w0 < 0.06f) continue
                val hw = track.halfWidth(sMid); val iw = track.islandHalf(sMid)
                val surf = track.surfaceAt(sMid, dm)
                var c = when (surf) { Surface.SNOW -> SNOW; Surface.ICE -> ICE; Surface.DEEP -> DEEP }
                if (abs(dm) < iw - 0.3f && iw > 0.5f) c = ISLAND
                if (onRamp && abs(dm) < hw) c = RAMP
                var m = stripe
                if (surf == Surface.SNOW && abs(dm) in 1.5f..5.5f && iw < 0.5f) m *= 0.94f
                if (onMound && surf == Surface.SNOW) m *= 0.985f
                val g = bin(xs[r][k], zs[r][k])
                g.defaultAlpha = when { c === ISLAND -> 0.7f; surf == Surface.ICE -> 0.3f; surf == Surface.DEEP -> 0.7f; else -> 0.5f }
                val ax = xs[r][k]; val ay = ys[r][k]; val az = zs[r][k]
                val bx = xs[r][k + 1]; val by = ys[r][k + 1]; val bz = zs[r][k + 1]
                val cx = xs[r + 1][k]; val cy = ys[r + 1][k]; val cz = zs[r + 1][k]
                val dx = xs[r + 1][k + 1]; val dy = ys[r + 1][k + 1]; val dz = zs[r + 1][k + 1]
                if (modern && !cliff[r][k]) {
                    // (a,b,c) and (b,d,c) are up-facing for this vertex order
                    g.triN(ax, ay, az, bx, by, bz, cx, cy, cz, nv(r, k) + nv(r, k + 1) + nv(r + 1, k), c[0] * m, c[1] * m, c[2] * m)
                    g.triN(bx, by, bz, dx, dy, dz, cx, cy, cz, nv(r, k + 1) + nv(r + 1, k + 1) + nv(r + 1, k), c[0] * m, c[1] * m, c[2] * m)
                } else {
                    g.tri2Up(ax, ay, az, bx, by, bz, cx, cy, cz, c[0] * m, c[1] * m, c[2] * m)
                    g.tri2Up(bx, by, bz, dx, dy, dz, cx, cy, cz, c[0] * m, c[1] * m, c[2] * m)
                }
                g.defaultAlpha = 1f
            }
        }
        // start / finish line (checkers) just above the road
        val hw0 = track.halfWidth(0f)
        val sq = 1.5f
        val cols = ceil(2f * hw0 / sq).toInt()
        for (row in 0 until 2) for (col in 0 until cols) {
            val d0 = -hw0 + col * sq; val d1 = min(hw0, d0 + sq)
            val sa = -0.75f + row * 0.75f; val sb = sa + 0.75f
            val black = (row + col) % 2 == 0
            val k = if (black) 0.1f else 0.97f
            val g = bin(track.xAt(0f, 0f), track.zAt(0f, 0f))
            val p = { s: Float, d: Float -> floatArrayOf(track.xAt(s, d), track.roadHeight(track.wrap(s), d) + 0.06f, track.zAt(s, d)) }
            val a = p(sa, d0); val b = p(sa, d1); val c = p(sb, d0); val e = p(sb, d1)
            g.tri2Up(a[0], a[1], a[2], b[0], b[1], b[2], c[0], c[1], c[2], k, k, k * 1.05f)
            g.tri2Up(b[0], b[1], b[2], e[0], e[1], e[2], c[0], c[1], c[2], k, k, k * 1.05f)
        }
        // gantry
        run {
            val g = bin(track.xAt(0f, 0f), track.zAt(0f, 0f))
            val steel = Geo.rgb(0x3A4254)
            for (side in intArrayOf(-1, 1)) {
                val d = side * (hw0 + 1.6f)
                val x = track.xAt(0f, d); val z = track.zAt(0f, d)
                val y = track.roadHeight(0f, d)
                g.box(x - 0.35f, y - 0.3f, z - 0.35f, x + 0.35f, y + 7f, z + 0.35f, steel)
            }
            // banner across the road (oriented with the track): build as a loft along the right vector
            val tx = track.tanX(0f); val tz = track.tanZ(0f)
            val lx = track.xAt(0f, -hw0 - 1.6f); val lz = track.zAt(0f, -hw0 - 1.6f)
            val rx = track.xAt(0f, hw0 + 1.6f); val rz = track.zAt(0f, hw0 + 1.6f)
            val y = track.roadHeight(0f, 0f)
            val red = Geo.rgb(0xD8342A); val white = Geo.rgb(0xF4F4F4)
            val segs = 8
            for (i in 0 until segs) {
                val t0 = i / segs.toFloat(); val t1 = (i + 1) / segs.toFloat()
                val c = if (i % 2 == 0) red else white
                val x0 = lx + (rx - lx) * t0; val z0 = lz + (rz - lz) * t0
                val x1 = lx + (rx - lx) * t1; val z1 = lz + (rz - lz) * t1
                val p = floatArrayOf(x0 - tx * 0.3f, y + 6.2f, z0 - tz * 0.3f, x1 - tx * 0.3f, y + 6.2f, z1 - tz * 0.3f, x1 + tx * 0.3f, y + 6.2f, z1 + tz * 0.3f, x0 + tx * 0.3f, y + 6.2f, z0 + tz * 0.3f)
                val q = FloatArray(12) { p[it] }
                for (k in 0 until 4) q[k * 3 + 1] = y + 7.6f
                g.loft(p, q, c)
            }
        }
    }

    // ---- decor ---------------------------------------------------------------------------------------
    private fun tree(g: Geo, x: Float, y: Float, z: Float, sc: Float, variant: Int) {
        val trunk = Geo.rgb(0x4A3426)
        g.box(x - 0.28f * sc, y - 0.3f, z - 0.28f * sc, x + 0.28f * sc, y + 1.3f * sc, z + 0.28f * sc, trunk)
        val greens = arrayOf(Geo.rgb(0x1E5A3A), Geo.rgb(0x276B42), Geo.rgb(0x1A4D3A))
        val base = greens[variant % 3]
        for (t in 0 until 3) {
            val f = t / 2f
            val col = floatArrayOf(
                base[0] + (0.86f - base[0]) * f * 0.55f,
                base[1] + (0.93f - base[1]) * f * 0.55f,
                base[2] + (0.97f - base[2]) * f * 0.55f,
            )
            g.cone(x, y + (1.0f + t * 1.5f) * sc, z, (2.1f - t * 0.55f) * sc, 2.7f * sc, if (modern) 11 else 7, col, rot = t * 0.4f + variant)
        }
    }

    private fun buildDecor() {
        val ptmp = TrackPos()
        fun groundAt(x: Float, z: Float): Float { return track.heightAt(x, z, ptmp) }
        // trees beside the road
        for (i in 0 until track.n) {
            val s = i * track.ds
            val hw = track.halfWidth(s)
            for (side in intArrayOf(-1, 1)) {
                if (rng.nextFloat() < 0.5f) {
                    val d = side * (hw + 6f + rng.nextFloat() * 26f)
                    val ss = s + rng.nextFloat() * 4f
                    val x = track.xAt(ss, d); val z = track.zAt(ss, d)
                    tree(bin(x, z), x, groundAt(x, z), z, 0.8f + rng.nextFloat() * 0.9f, rng.nextInt(3))
                }
            }
        }
        // forests further out
        val x0 = track.minX - 230f; val x1 = track.maxX + 230f
        val z0 = track.minZ - 230f; val z1 = track.maxZ + 230f
        var placed = 0; var tries = 0
        while (placed < 900 && tries < 6000) {
            tries++
            val x = x0 + rng.nextFloat() * (x1 - x0); val z = z0 + rng.nextFloat() * (z1 - z0)
            val density = 0.5f + 0.5f * sin(x * 0.021f + 1f) * sin(z * 0.017f + 2f)
            if (rng.nextFloat() > density * 0.9f) continue
            ptmp.valid = false
            track.project(x, z, ptmp)
            if (ptmp.dist < track.halfWidth(ptmp.s) + 33f) continue
            tree(bin(x, z), x, groundAt(x, z), z, 0.9f + rng.nextFloat() * 1.3f, rng.nextInt(3))
            placed++
        }
        // boulders on the banks
        val rock = Geo.rgb(0x7B8798)
        for (k in 0 until 150) {
            val s = rng.nextFloat() * track.length
            val side = if (rng.nextBoolean()) 1 else -1
            val d = side * (track.halfWidth(s) + 4.5f + rng.nextFloat() * 12f)
            val x = track.xAt(s, d); val z = track.zAt(s, d)
            val sc = 0.8f + rng.nextFloat() * 1.8f
            bin(x, z).rock(x, groundAt(x, z) - 0.3f, z, 1.6f * sc, 1.2f * sc, 1.4f * sc, k, rock)
        }
        // colliding rocks of the fork island
        for ((i, r) in track.rocks.withIndex()) {
            val y = groundAt(r.x, r.z)
            bin(r.x, r.z).rock(r.x, y - 0.4f, r.z, r.r * 1.2f, r.r * 1.15f, r.r * 1.2f, 500 + i, Geo.rgb(0x6C7788))
        }
        // trees on the island
        var s = track.forkS0
        while (s < track.forkS1) {
            val iw = track.islandHalf(s)
            if (iw > 4f) {
                val d = (rng.nextFloat() * 2f - 1f) * (iw - 3f)
                val x = track.xAt(s, d); val z = track.zAt(s, d)
                tree(bin(x, z), x, track.roadHeight(s, d), z, 0.9f + rng.nextFloat() * 0.6f, rng.nextInt(3))
            }
            s += 9f
        }
    }

    private fun buildFlags() {
        val pole = Geo.rgb(0xDADFE8)
        val orange = Geo.rgb(0xFF7A1A); val blue = Geo.rgb(0x2A6BFF)
        var s = 6f; var idx = 0
        while (s < track.length) {
            val hw = track.halfWidth(s)
            val tx = track.tanX(s); val tz = track.tanZ(s)
            for (side in intArrayOf(-1, 1)) {
                val d = side * (hw + 0.9f)
                val x = track.xAt(s, d); val z = track.zAt(s, d)
                val y = track.roadHeight(s, d)
                val g = bin(x, z)
                g.box(x - 0.07f, y - 0.2f, z - 0.07f, x + 0.07f, y + 2.8f, z + 0.07f, pole)
                val c = if ((idx + (side + 1) / 2) % 2 == 0) orange else blue
                // triangular pennant pointing towards the road (visible from the driver)
                val ix = -side * (-tz) * 1.3f; val iz = -side * tx * 1.3f
                g.tri2(x, y + 2.8f, z, x, y + 2.0f, z, x + ix, y + 2.4f, z + iz, c[0], c[1], c[2])
            }
            s += 14f; idx++
        }
        // ramp lip markers
        val warn = Geo.rgb(0xFF5A00)
        for (r in track.ramps) {
            for (side in intArrayOf(-1, 1)) {
                val d = side * (Track.HW0 - 0.5f)
                val x = track.xAt(r.sLip - 0.5f, d); val z = track.zAt(r.sLip - 0.5f, d)
                val y = track.roadHeight(r.sLip - 0.5f, d)
                bin(x, z).box(x - 0.25f, y, z - 0.25f, x + 0.25f, y + 1.6f, z + 0.25f, warn)
            }
        }
    }

    private fun finish() {
        buildFlags()
        for ((_, g) in bins) {
            val mesh = g.toMesh() ?: continue
            val cx = (g.minX + g.maxX) / 2f; val cz = (g.minZ + g.maxZ) / 2f
            val rad = hypot(g.maxX - g.minX, g.maxZ - g.minZ) / 2f + 30f
            chunks.add(Chunk(mesh, cx, cz, rad))
        }
        bins.clear()
    }

    fun draw(shader: ShaderProgram, camX: Float, camZ: Float, fx: Float, fz: Float, maxDist: Float) {
        for (c in chunks) {
            val dx = c.cx - camX; val dz = c.cz - camZ
            val dist = hypot(dx, dz)
            if (dist - c.radius > maxDist) continue
            if (dx * fx + dz * fz < -c.radius) continue    // entirely behind the camera
            c.mesh.render(shader, com.badlogic.gdx.graphics.GL20.GL_TRIANGLES)
        }
    }

    override fun dispose() { for (c in chunks) c.mesh.dispose(); chunks.clear() }
}

/** Triangle that is always drawn facing up (terrain): flips the winding when needed. */
fun Geo.tri2Up(
    ax: Float, ay: Float, az: Float, bx: Float, by: Float, bz: Float, cx: Float, cy: Float, cz: Float,
    r: Float, g: Float, b: Float,
) {
    val ux = bx - ax; val uz = bz - az
    val vx = cx - ax; val vz = cz - az
    val ny = uz * vx - ux * vz
    if (ny >= 0f) tri(ax, ay, az, bx, by, bz, cx, cy, cz, r, g, b)
    else tri(ax, ay, az, cx, cy, cz, bx, by, bz, r, g, b)
}
