package snowrush

import com.badlogic.gdx.graphics.Color
import com.badlogic.gdx.graphics.GL20
import com.badlogic.gdx.graphics.Mesh
import com.badlogic.gdx.graphics.VertexAttribute
import com.badlogic.gdx.graphics.VertexAttributes
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Non-indexed triangle soup with flat shading baked into vertex colours (PS1 style).
 * Vertex layout: position(3) + packed colour(1) = 4 floats.
 */
class Geo {
    companion object {
        const val STRIDE = 7   // position(3) + normal(3) + packed colour(1); lighting is done in the shader
        val ATTRS = VertexAttributes(
            VertexAttribute(VertexAttributes.Usage.Position, 3, "a_position"),
            VertexAttribute(VertexAttributes.Usage.Normal, 3, "a_normal"),
            VertexAttribute(VertexAttributes.Usage.ColorPacked, 4, "a_color"),
        )

        fun rgb(hex: Int) = floatArrayOf(((hex shr 16) and 255) / 255f, ((hex shr 8) and 255) / 255f, (hex and 255) / 255f)
    }

    var data = FloatArray(STRIDE * 3 * 512)
    var count = 0          // vertices
        private set
    var minX = Float.MAX_VALUE; var maxX = -Float.MAX_VALUE
    var minZ = Float.MAX_VALUE; var maxZ = -Float.MAX_VALUE
    var defaultAlpha = 1f  // world meshes store a material code here (ice .3, snow .5, deep .7, object 1)
    var lit = true         // false => vertex colour used as-is

    private fun put(x: Float, y: Float, z: Float, nx: Float, ny: Float, nz: Float, bits: Float) {
        if ((count + 1) * STRIDE > data.size) data = data.copyOf(data.size * 2)
        val o = count * STRIDE
        data[o] = x; data[o + 1] = y; data[o + 2] = z; data[o + 3] = nx; data[o + 4] = ny; data[o + 5] = nz; data[o + 6] = bits
        count++
        if (x < minX) minX = x; if (x > maxX) maxX = x
        if (z < minZ) minZ = z; if (z > maxZ) maxZ = z
    }

    /** One flat-shaded triangle; front side is counter-clockwise. */
    fun tri(
        ax: Float, ay: Float, az: Float, bx: Float, by: Float, bz: Float, cx: Float, cy: Float, cz: Float,
        r: Float, g: Float, b: Float, a: Float = defaultAlpha,
    ) {
        var nx = 0f; var ny = 0f; var nz = 0f
        if (lit) {
            val ux = bx - ax; val uy = by - ay; val uz = bz - az
            val vx = cx - ax; val vy = cy - ay; val vz = cz - az
            nx = uy * vz - uz * vy; ny = uz * vx - ux * vz; nz = ux * vy - uy * vx
            val l = sqrt(nx * nx + ny * ny + nz * nz)
            if (l > 1e-6f) { nx /= l; ny /= l; nz /= l }
        }
        val bits = Color.toFloatBits(r.coerceIn(0f, 1f), g.coerceIn(0f, 1f), b.coerceIn(0f, 1f), a)
        put(ax, ay, az, nx, ny, nz, bits); put(bx, by, bz, nx, ny, nz, bits); put(cx, cy, cz, nx, ny, nz, bits)
    }

    /** Triangle with explicit (smooth) vertex normals: n = 9 floats. */
    fun triN(
        ax: Float, ay: Float, az: Float, bx: Float, by: Float, bz: Float, cx: Float, cy: Float, cz: Float,
        n: FloatArray, r: Float, g: Float, b: Float, a: Float = defaultAlpha,
    ) {
        val bits = Color.toFloatBits(r.coerceIn(0f, 1f), g.coerceIn(0f, 1f), b.coerceIn(0f, 1f), a)
        put(ax, ay, az, n[0], n[1], n[2], bits); put(bx, by, bz, n[3], n[4], n[5], bits); put(cx, cy, cz, n[6], n[7], n[8], bits)
    }

    /** Unlit triangle with a colour per vertex: c = 9 floats (rgb x3). Used for the sky. */
    fun triVC(
        ax: Float, ay: Float, az: Float, bx: Float, by: Float, bz: Float, cx: Float, cy: Float, cz: Float,
        c: FloatArray, a: Float = 1f,
    ) {
        put(ax, ay, az, 0f, 0f, 0f, Color.toFloatBits(c[0], c[1], c[2], a))
        put(bx, by, bz, 0f, 0f, 0f, Color.toFloatBits(c[3], c[4], c[5], a))
        put(cx, cy, cz, 0f, 0f, 0f, Color.toFloatBits(c[6], c[7], c[8], a))
    }

    /** Triangle forced to face away from the point (ox, oy, oz) - for closed convex solids. */
    fun triOut(
        ax: Float, ay: Float, az: Float, bx: Float, by: Float, bz: Float, cx: Float, cy: Float, cz: Float,
        ox: Float, oy: Float, oz: Float, r: Float, g: Float, b: Float, a: Float = 1f,
    ) {
        val ux = bx - ax; val uy = by - ay; val uz = bz - az
        val vx = cx - ax; val vy = cy - ay; val vz = cz - az
        val nx = uy * vz - uz * vy; val ny = uz * vx - ux * vz; val nz = ux * vy - uy * vx
        val mx = (ax + bx + cx) / 3f - ox; val my = (ay + by + cy) / 3f - oy; val mz = (az + bz + cz) / 3f - oz
        if (nx * mx + ny * my + nz * mz >= 0f) tri(ax, ay, az, bx, by, bz, cx, cy, cz, r, g, b, a)
        else tri(ax, ay, az, cx, cy, cz, bx, by, bz, r, g, b, a)
    }

    /** Both windings (flags, thin sheets). */
    fun tri2(
        ax: Float, ay: Float, az: Float, bx: Float, by: Float, bz: Float, cx: Float, cy: Float, cz: Float,
        r: Float, g: Float, b: Float, a: Float = 1f,
    ) {
        tri(ax, ay, az, bx, by, bz, cx, cy, cz, r, g, b, a)
        tri(ax, ay, az, cx, cy, cz, bx, by, bz, r, g, b, a)
    }

    /** Quad a-b-c-d (counter-clockwise from the front). */
    fun quad(
        ax: Float, ay: Float, az: Float, bx: Float, by: Float, bz: Float,
        cx: Float, cy: Float, cz: Float, dx: Float, dy: Float, dz: Float,
        r: Float, g: Float, b: Float, a: Float = 1f,
    ) {
        tri(ax, ay, az, bx, by, bz, cx, cy, cz, r, g, b, a)
        tri(ax, ay, az, cx, cy, cz, dx, dy, dz, r, g, b, a)
    }

    /** Closed solid between two quadrilaterals (bottom p[0..3], top q[0..3], same winding order). */
    fun loft(p: FloatArray, q: FloatArray, col: FloatArray, topCol: FloatArray = col) {
        var ox = 0f; var oy = 0f; var oz = 0f
        for (i in 0 until 4) { ox += p[i * 3] + q[i * 3]; oy += p[i * 3 + 1] + q[i * 3 + 1]; oz += p[i * 3 + 2] + q[i * 3 + 2] }
        ox /= 8f; oy /= 8f; oz /= 8f
        for (i in 0 until 4) {
            val j = (i + 1) % 4
            triOut(p[i * 3], p[i * 3 + 1], p[i * 3 + 2], p[j * 3], p[j * 3 + 1], p[j * 3 + 2], q[j * 3], q[j * 3 + 1], q[j * 3 + 2], ox, oy, oz, col[0], col[1], col[2])
            triOut(p[i * 3], p[i * 3 + 1], p[i * 3 + 2], q[j * 3], q[j * 3 + 1], q[j * 3 + 2], q[i * 3], q[i * 3 + 1], q[i * 3 + 2], ox, oy, oz, col[0], col[1], col[2])
        }
        // bottom and top caps
        triOut(p[0], p[1], p[2], p[3], p[4], p[5], p[6], p[7], p[8], ox, oy, oz, col[0], col[1], col[2])
        triOut(p[0], p[1], p[2], p[6], p[7], p[8], p[9], p[10], p[11], ox, oy, oz, col[0], col[1], col[2])
        triOut(q[0], q[1], q[2], q[3], q[4], q[5], q[6], q[7], q[8], ox, oy, oz, topCol[0], topCol[1], topCol[2])
        triOut(q[0], q[1], q[2], q[6], q[7], q[8], q[9], q[10], q[11], ox, oy, oz, topCol[0], topCol[1], topCol[2])
    }

    fun box(x0: Float, y0: Float, z0: Float, x1: Float, y1: Float, z1: Float, col: FloatArray, topCol: FloatArray = col) {
        val p = floatArrayOf(x0, y0, z0, x1, y0, z0, x1, y0, z1, x0, y0, z1)
        val q = floatArrayOf(x0, y1, z0, x1, y1, z0, x1, y1, z1, x0, y1, z1)
        loft(p, q, col, topCol)
    }

    /** Box whose top face is a smaller rectangle: x/z extents given for bottom and top. */
    fun frustum(
        bx0: Float, bx1: Float, bz0: Float, bz1: Float, y0: Float,
        tx0: Float, tx1: Float, tz0: Float, tz1: Float, y1: Float, col: FloatArray, topCol: FloatArray = col,
    ) {
        val p = floatArrayOf(bx0, y0, bz0, bx1, y0, bz0, bx1, y0, bz1, bx0, y0, bz1)
        val q = floatArrayOf(tx0, y1, tz0, tx1, y1, tz0, tx1, y1, tz1, tx0, y1, tz1)
        loft(p, q, col, topCol)
    }

    /** Cone (or truncated cone when topR > 0) around the vertical axis. */
    fun cone(
        cx: Float, y0: Float, cz: Float, r0: Float, h: Float, sides: Int, col: FloatArray,
        topR: Float = 0f, rot: Float = 0f, capCol: FloatArray = col, capFrom: Float = 1f,
    ) {
        val y1 = y0 + h
        val mx = cx; val my = y0 + h * 0.45f; val mz = cz
        for (i in 0 until sides) {
            val a0 = rot + i * 2f * PI.toFloat() / sides
            val a1 = rot + (i + 1) * 2f * PI.toFloat() / sides
            val x00 = cx + cos(a0) * r0; val z00 = cz + sin(a0) * r0
            val x01 = cx + cos(a1) * r0; val z01 = cz + sin(a1) * r0
            val c = if (i % 2 == 0) col else floatArrayOf(col[0] * 0.93f, col[1] * 0.93f, col[2] * 0.93f)
            val cc = if (capFrom < 1f) capCol else c
            if (topR <= 0.001f) {
                triOut(x00, y0, z00, x01, y0, z01, cx, y1, cz, mx, my, mz, cc[0], cc[1], cc[2])
            } else {
                val x10 = cx + cos(a0) * topR; val z10 = cz + sin(a0) * topR
                val x11 = cx + cos(a1) * topR; val z11 = cz + sin(a1) * topR
                triOut(x00, y0, z00, x01, y0, z01, x11, y1, z11, mx, my, mz, c[0], c[1], c[2])
                triOut(x00, y0, z00, x11, y1, z11, x10, y1, z10, mx, my, mz, c[0], c[1], c[2])
                triOut(cx, y1, cz, x10, y1, z10, x11, y1, z11, mx, my, mz, cc[0], cc[1], cc[2])
            }
        }
    }

    /** Lumpy boulder: a noise-displaced half-ellipsoid with smooth normals and snow on its upper faces. */
    fun rock(cx: Float, cy: Float, cz: Float, rx: Float, ry: Float, rz: Float, seed: Int, col: FloatArray) {
        val lon = 12; val lat = 6
        val rnd = java.util.Random(seed.toLong() * 7919L + 13L)
        val bump = FloatArray(lon) { 0.8f + rnd.nextFloat() * 0.4f }
        val lift = FloatArray(lat + 1) { 0.9f + rnd.nextFloat() * 0.2f }
        val px = Array(lat + 1) { FloatArray(lon * 3) }
        val nn = Array(lat + 1) { FloatArray(lon * 3) }
        for (j in 0..lat) {
            val v = j / lat.toFloat() * (PI.toFloat() * 0.5f)      // 0 = equator, pi/2 = top
            val ring = cos(v); val up = sin(v)
            for (i in 0 until lon) {
                val a = i * 2f * PI.toFloat() / lon
                val k = if (j == lat) 1f else bump[i] * (0.85f + 0.15f * lift[j]) * (1f + 0.08f * sin(a * 3f + j + seed))
                val x = cos(a) * ring * k; val y = up * (if (j == lat) 1f else lift[j]); val z = sin(a) * ring * k
                px[j][i * 3] = cx + x * rx; px[j][i * 3 + 1] = cy + y * ry; px[j][i * 3 + 2] = cz + z * rz
                var nx = x / rx; var ny = y / ry; var nz = z / rz
                val l = sqrt(nx * nx + ny * ny + nz * nz).coerceAtLeast(1e-4f)
                nx /= l; ny /= l; nz /= l
                nn[j][i * 3] = nx; nn[j][i * 3 + 1] = ny; nn[j][i * 3 + 2] = nz
            }
        }
        val snow = floatArrayOf(0.93f, 0.96f, 1f)
        val n = FloatArray(9)
        fun face(ja: Int, ia: Int, jb: Int, ib: Int, jc: Int, ic: Int) {
            n[0] = nn[ja][ia * 3]; n[1] = nn[ja][ia * 3 + 1]; n[2] = nn[ja][ia * 3 + 2]
            n[3] = nn[jb][ib * 3]; n[4] = nn[jb][ib * 3 + 1]; n[5] = nn[jb][ib * 3 + 2]
            n[6] = nn[jc][ic * 3]; n[7] = nn[jc][ic * 3 + 1]; n[8] = nn[jc][ic * 3 + 2]
            val ny = (n[1] + n[4] + n[7]) / 3f
            val t = ((ny - 0.55f) / 0.2f).coerceIn(0f, 1f)
            val k = 0.88f + 0.12f * (((ia * 37 + ja * 11 + seed) % 7) / 6f)
            val r = col[0] * k + (snow[0] - col[0] * k) * t
            val g = col[1] * k + (snow[1] - col[1] * k) * t
            val b = col[2] * k + (snow[2] - col[2] * k) * t
            triN(px[ja][ia * 3], px[ja][ia * 3 + 1], px[ja][ia * 3 + 2], px[jb][ib * 3], px[jb][ib * 3 + 1], px[jb][ib * 3 + 2],
                px[jc][ic * 3], px[jc][ic * 3 + 1], px[jc][ic * 3 + 2], n.copyOf(), r, g, b)
        }
        for (j in 0 until lat) for (i in 0 until lon) {
            val i2 = (i + 1) % lon
            // counter-clockwise seen from outside
            face(j, i, j + 1, i, j + 1, i2)
            face(j, i, j + 1, i2, j, i2)
        }
    }

    /** Smooth (or flat) ellipsoid, used for the rounded sled and rider in modern mode. */
    fun ellipsoid(
        cx: Float, cy: Float, cz: Float, rx: Float, ry: Float, rz: Float, sides: Int, rings: Int,
        col: FloatArray, topCol: FloatArray = col, smooth: Boolean = true, rotZ: Float = 0f,
    ) {
        val n = (sides + 1) * (rings + 1)
        val rcs = cos(rotZ); val rsn = sin(rotZ)
        val px = FloatArray(n); val py = FloatArray(n); val pz = FloatArray(n)
        val nx = FloatArray(n); val ny = FloatArray(n); val nz = FloatArray(n)
        for (j in 0..rings) {
            val phi = (-PI.toFloat() / 2f) + PI.toFloat() * j / rings
            for (i in 0..sides) {
                val th = 2f * PI.toFloat() * i / sides
                val k = j * (sides + 1) + i
                val ux = cos(phi) * cos(th); val uy = sin(phi); val uz = cos(phi) * sin(th)
                val lx = rx * ux; val ly = ry * uy
                px[k] = cx + lx * rcs - ly * rsn; py[k] = cy + lx * rsn + ly * rcs; pz[k] = cz + rz * uz
                var a = ux / rx; var b = uy / ry; var c = uz / rz
                val l = sqrt(a * a + b * b + c * c); a /= l; b /= l; c /= l
                nx[k] = a * rcs - b * rsn; ny[k] = a * rsn + b * rcs; nz[k] = c
            }
        }
        fun emit(a: Int, b: Int, c: Int) {
            val ux = px[b] - px[a]; val uy = py[b] - py[a]; val uz = pz[b] - pz[a]
            val vx = px[c] - px[a]; val vy = py[c] - py[a]; val vz = pz[c] - pz[a]
            val fx = uy * vz - uz * vy; val fy = uz * vx - ux * vz; val fz = ux * vy - uy * vx
            if (fx * fx + fy * fy + fz * fz < 1e-10f) return
            val avgY = (ny[a] + ny[b] + ny[c]) / 3f
            val cc = if (avgY > 0.25f) topCol else col
            val dot = fx * (nx[a] + nx[b] + nx[c]) + fy * (ny[a] + ny[b] + ny[c]) + fz * (nz[a] + nz[b] + nz[c])
            val (b2, c2) = if (dot >= 0f) b to c else c to b
            if (smooth) {
                triN(px[a], py[a], pz[a], px[b2], py[b2], pz[b2], px[c2], py[c2], pz[c2],
                    floatArrayOf(nx[a], ny[a], nz[a], nx[b2], ny[b2], nz[b2], nx[c2], ny[c2], nz[c2]), cc[0], cc[1], cc[2])
            } else {
                tri(px[a], py[a], pz[a], px[b2], py[b2], pz[b2], px[c2], py[c2], pz[c2], cc[0], cc[1], cc[2])
            }
        }
        for (j in 0 until rings) for (i in 0 until sides) {
            val a = j * (sides + 1) + i; val b = a + 1; val c = a + sides + 1; val d = c + 1
            emit(a, b, c); emit(b, d, c)
        }
    }

    /** Cross-section of a swept body: superellipse in the Y-Z plane at position x. */
    class Sec(val x: Float, val yc: Float, val w: Float, val h: Float, val n: Float = 2.5f, val col: FloatArray? = null, val zc: Float = 0f)

    /**
     * Smooth lofted body through superellipse sections (sleek bodywork, seats, skis).
     * Normals come from the surface itself; the ends are capped.
     */
    fun sweep(secs: List<Sec>, col: FloatArray, ring: Int = 16, capStart: Boolean = true, capEnd: Boolean = true) {
        val ns = secs.size
        val px = Array(ns) { FloatArray(ring) }; val py = Array(ns) { FloatArray(ring) }; val pz = Array(ns) { FloatArray(ring) }
        for ((i, sc) in secs.withIndex()) for (k in 0 until ring) {
            val th = k * 2f * PI.toFloat() / ring
            val c = cos(th); val sn = sin(th)
            val e = 2f / sc.n
            px[i][k] = sc.x
            pz[i][k] = sc.zc + sc.w * Math.signum(c) * Math.pow(abs(c).toDouble(), e.toDouble()).toFloat()
            py[i][k] = sc.yc + sc.h * Math.signum(sn) * Math.pow(abs(sn).toDouble(), e.toDouble()).toFloat()
        }
        fun normal(i: Int, k: Int): FloatArray {
            val i0 = max(0, i - 1); val i1 = minOf(ns - 1, i + 1)
            val k0 = (k - 1 + ring) % ring; val k1 = (k + 1) % ring
            val ax = px[i1][k] - px[i0][k]; val ay = py[i1][k] - py[i0][k]; val az = pz[i1][k] - pz[i0][k]
            val bx = px[i][k1] - px[i][k0]; val by = py[i][k1] - py[i][k0]; val bz = pz[i][k1] - pz[i][k0]
            var nx = ay * bz - az * by; var ny = az * bx - ax * bz; var nz = ax * by - ay * bx
            // orient outwards from the section centre
            val ox = 0f; val oy = py[i][k] - secs[i].yc; val oz = pz[i][k] - secs[i].zc
            if (nx * ox + ny * oy + nz * oz < 0f) { nx = -nx; ny = -ny; nz = -nz }
            val l = sqrt(nx * nx + ny * ny + nz * nz).coerceAtLeast(1e-6f)
            return floatArrayOf(nx / l, ny / l, nz / l)
        }
        val nrm = Array(ns) { i -> Array(ring) { k -> normal(i, k) } }
        for (i in 0 until ns - 1) {
            val c = secs[i].col ?: col
            for (k in 0 until ring) {
                val k1 = (k + 1) % ring
                val a = nrm[i][k]; val b = nrm[i][k1]; val cN = nrm[i + 1][k1]; val d = nrm[i + 1][k]
                fun t(x0: Int, y0: Int, n0: FloatArray, x1: Int, y1: Int, n1: FloatArray, x2: Int, y2: Int, n2: FloatArray) {
                    // keep the winding consistent with the outward normal
                    val ux = px[x1][y1] - px[x0][y0]; val uy = py[x1][y1] - py[x0][y0]; val uz = pz[x1][y1] - pz[x0][y0]
                    val vx = px[x2][y2] - px[x0][y0]; val vy = py[x2][y2] - py[x0][y0]; val vz = pz[x2][y2] - pz[x0][y0]
                    val fx = uy * vz - uz * vy; val fy = uz * vx - ux * vz; val fz = ux * vy - uy * vx
                    val ax = n0[0] + n1[0] + n2[0]; val ay = n0[1] + n1[1] + n2[1]; val az = n0[2] + n1[2] + n2[2]
                    if (fx * ax + fy * ay + fz * az >= 0f)
                        triN(px[x0][y0], py[x0][y0], pz[x0][y0], px[x1][y1], py[x1][y1], pz[x1][y1], px[x2][y2], py[x2][y2], pz[x2][y2], n0 + n1 + n2, c[0], c[1], c[2])
                    else
                        triN(px[x0][y0], py[x0][y0], pz[x0][y0], px[x2][y2], py[x2][y2], pz[x2][y2], px[x1][y1], py[x1][y1], pz[x1][y1], n0 + n2 + n1, c[0], c[1], c[2])
                }
                t(i, k, a, i, k1, b, i + 1, k1, cN)
                t(i, k, a, i + 1, k1, cN, i + 1, k, d)
            }
        }
        fun cap(i: Int, dir: Float) {
            val sc = secs[i]
            val c = sc.col ?: col
            for (k in 0 until ring) {
                val k1 = (k + 1) % ring
                triOut(sc.x, sc.yc, sc.zc, px[i][k], py[i][k], pz[i][k], px[i][k1], py[i][k1], pz[i][k1], sc.x - dir, sc.yc, sc.zc, c[0], c[1], c[2])
            }
        }
        if (capStart) cap(0, if (secs[ns - 1].x > secs[0].x) -1f else 1f)
        if (capEnd) cap(ns - 1, if (secs[ns - 1].x > secs[0].x) 1f else -1f)
    }

    /** Round tube between two points (frames, A-arms, limbs). */
    fun tube(ax: Float, ay: Float, az: Float, bx: Float, by: Float, bz: Float, r: Float, col: FloatArray, sides: Int = 8, r2: Float = r) {
        var dx = bx - ax; var dy = by - ay; var dz = bz - az
        val len = sqrt(dx * dx + dy * dy + dz * dz).coerceAtLeast(1e-5f)
        dx /= len; dy /= len; dz /= len
        // basis perpendicular to the axis
        var ux: Float; var uy: Float; var uz: Float
        if (abs(dy) < 0.9f) { ux = dz; uy = 0f; uz = -dx } else { ux = 0f; uy = -dz; uz = dy }
        val ul = sqrt(ux * ux + uy * uy + uz * uz); ux /= ul; uy /= ul; uz /= ul
        val vx = dy * uz - dz * uy; val vy = dz * ux - dx * uz; val vz = dx * uy - dy * ux
        for (i in 0 until sides) {
            val a0 = i * 2f * PI.toFloat() / sides; val a1 = (i + 1) * 2f * PI.toFloat() / sides
            val c0 = cos(a0); val s0 = sin(a0); val c1 = cos(a1); val s1 = sin(a1)
            val n0x = ux * c0 + vx * s0; val n0y = uy * c0 + vy * s0; val n0z = uz * c0 + vz * s0
            val n1x = ux * c1 + vx * s1; val n1y = uy * c1 + vy * s1; val n1z = uz * c1 + vz * s1
            val p0x = ax + n0x * r; val p0y = ay + n0y * r; val p0z = az + n0z * r
            val p1x = ax + n1x * r; val p1y = ay + n1y * r; val p1z = az + n1z * r
            val q0x = bx + n0x * r2; val q0y = by + n0y * r2; val q0z = bz + n0z * r2
            val q1x = bx + n1x * r2; val q1y = by + n1y * r2; val q1z = bz + n1z * r2
            val nn = floatArrayOf(n0x, n0y, n0z, n1x, n1y, n1z, n1x, n1y, n1z)
            val mm = floatArrayOf(n0x, n0y, n0z, n1x, n1y, n1z, n0x, n0y, n0z)
            // winding chosen so the face points along the outward normal
            val fx = (p1y - p0y) * (q1z - p0z) - (p1z - p0z) * (q1y - p0y)
            val fy = (p1z - p0z) * (q1x - p0x) - (p1x - p0x) * (q1z - p0z)
            val fz = (p1x - p0x) * (q1y - p0y) - (p1y - p0y) * (q1x - p0x)
            if (fx * (n0x + n1x) + fy * (n0y + n1y) + fz * (n0z + n1z) >= 0f) {
                triN(p0x, p0y, p0z, p1x, p1y, p1z, q1x, q1y, q1z, nn, col[0], col[1], col[2])
                triN(p0x, p0y, p0z, q1x, q1y, q1z, q0x, q0y, q0z, floatArrayOf(n0x, n0y, n0z, n1x, n1y, n1z, n0x, n0y, n0z), col[0], col[1], col[2])
            } else {
                triN(p0x, p0y, p0z, q1x, q1y, q1z, p1x, p1y, p1z, floatArrayOf(n0x, n0y, n0z, n1x, n1y, n1z, n1x, n1y, n1z), col[0], col[1], col[2])
                triN(p0x, p0y, p0z, q0x, q0y, q0z, q1x, q1y, q1z, mm, col[0], col[1], col[2])
            }
        }
    }

    fun toMesh(): Mesh? {
        if (count == 0) return null
        val m = Mesh(true, count, 0, ATTRS)
        m.setVertices(data, 0, count * STRIDE)
        return m
    }

    fun append(other: Geo) {
        for (i in 0 until other.count) {
            val o = i * STRIDE
            put(other.data[o], other.data[o + 1], other.data[o + 2], other.data[o + 3], other.data[o + 4], other.data[o + 5], other.data[o + 6])
        }
    }
}

fun Mesh.drawTris(shader: com.badlogic.gdx.graphics.glutils.ShaderProgram) = render(shader, GL20.GL_TRIANGLES)
