package snowrush

import com.badlogic.gdx.Gdx
import com.badlogic.gdx.graphics.GL20
import com.badlogic.gdx.graphics.Mesh
import com.badlogic.gdx.graphics.Pixmap
import com.badlogic.gdx.graphics.Texture
import com.badlogic.gdx.graphics.VertexAttribute
import com.badlogic.gdx.graphics.VertexAttributes
import com.badlogic.gdx.graphics.glutils.FrameBuffer
import com.badlogic.gdx.graphics.glutils.ShaderProgram
import com.badlogic.gdx.utils.Disposable
import kotlin.math.max

/** Graphics quality tiers. Higher = prettier and heavier. */
enum class Quality(val label: String, val shadowSize: Int, val bloom: Boolean, val scale: Float, val flakes: Int) {
    ULTRA("УЛЬТРА", 2048, true, 1.0f, 420),
    HIGH("ВИСОКА", 1024, true, 0.85f, 300),
    MEDIUM("СЕРЕДНЯ", 0, false, 0.7f, 160),
}

/** Lighting / sky presets. Colours are fed straight to the shaders (linear-ish). */
enum class TimeOfDay(
    val label: String,
    val sun: FloatArray, val sunCol: FloatArray, val ambSky: FloatArray, val ambGnd: FloatArray,
    val fog: FloatArray, val fogSun: FloatArray, val exposure: Float, val skyExposure: Float,
    val zen: FloatArray, val mid: FloatArray, val hor: FloatArray, val glow: FloatArray, val disc: FloatArray,
    val discLo: Float, val discHi: Float, val stars: Float, val cloudTint: FloatArray, val lamps: Boolean,
) {
    DAY("ДЕНЬ", floatArrayOf(-0.58f, 0.52f, 0.46f), floatArrayOf(2.9f, 2.35f, 1.75f), floatArrayOf(0.40f, 0.56f, 1.00f), floatArrayOf(0.56f, 0.60f, 0.70f),
        floatArrayOf(0.66f, 0.80f, 0.95f), floatArrayOf(0.95f, 0.82f, 0.64f), 0.52f, 0.62f,
        floatArrayOf(0.05f, 0.20f, 0.58f), floatArrayOf(0.20f, 0.42f, 0.80f), floatArrayOf(0.66f, 0.80f, 0.95f), floatArrayOf(1.0f, 0.72f, 0.42f), floatArrayOf(9f, 7.6f, 5.6f),
        0.99955f, 0.99985f, 0f, floatArrayOf(1f, 1f, 1f), false),
    SUNSET("ЗАХІД", floatArrayOf(-0.85f, 0.15f, 0.5f), floatArrayOf(3.4f, 1.6f, 0.65f), floatArrayOf(0.50f, 0.36f, 0.62f), floatArrayOf(0.50f, 0.38f, 0.42f),
        floatArrayOf(0.88f, 0.55f, 0.45f), floatArrayOf(1.0f, 0.5f, 0.25f), 0.55f, 0.7f,
        floatArrayOf(0.10f, 0.14f, 0.45f), floatArrayOf(0.50f, 0.30f, 0.55f), floatArrayOf(1.0f, 0.55f, 0.30f), floatArrayOf(1.0f, 0.45f, 0.2f), floatArrayOf(9f, 4.5f, 2f),
        0.9990f, 0.9996f, 0.15f, floatArrayOf(1.0f, 0.62f, 0.5f), false),
    NIGHT("НІЧ", floatArrayOf(0.45f, 0.62f, -0.45f), floatArrayOf(0.26f, 0.36f, 0.78f), floatArrayOf(0.05f, 0.075f, 0.18f), floatArrayOf(0.06f, 0.07f, 0.13f),
        floatArrayOf(0.04f, 0.06f, 0.13f), floatArrayOf(0.06f, 0.08f, 0.16f), 0.95f, 0.9f,
        floatArrayOf(0.0f, 0.005f, 0.03f), floatArrayOf(0.01f, 0.03f, 0.09f), floatArrayOf(0.06f, 0.10f, 0.22f), floatArrayOf(0.3f, 0.4f, 0.7f), floatArrayOf(2.0f, 2.2f, 2.8f),
        0.9992f, 0.9998f, 1f, floatArrayOf(0.12f, 0.16f, 0.3f), true),
}

/** Weather presets: fog thickness, snowfall, wind and cloud cover. */
enum class Weather(val label: String, val fogMul: Float, val flakeMul: Float, val flakeSpeed: Float, val wind: Float, val cover: Float) {
    CLEAR("ЯСНО", 0.8f, 0f, 1f, 0.5f, 0.0f),
    SNOW("СНІГОПАД", 1.3f, 1f, 1f, 1f, 0.35f),
    STORM("ЗАВІРЮХА", 4.5f, 2.1f, 2.6f, 3f, 0.92f),
}

object Shaders {
    // ------------------------------------------------------------------------------------------------
    // Main lit shader: per-pixel lighting, snow glitter, reflective ice, PCF sun shadows, scattering fog
    // ------------------------------------------------------------------------------------------------
    const val MAIN_VERT = """
attribute vec3 a_position;
attribute vec3 a_normal;
attribute vec4 a_color;
uniform mat4 u_proj;
uniform mat4 u_model;
uniform mat4 u_lightVP;
varying vec3 v_wpos;
varying vec3 v_nrm;
varying vec4 v_color;
varying vec4 v_sh;
void main() {
    vec4 w = u_model * vec4(a_position, 1.0);
    v_wpos = w.xyz;
    v_nrm = (u_model * vec4(a_normal, 0.0)).xyz;
    v_color = a_color;
    v_sh = u_lightVP * w;
    gl_Position = u_proj * w;
}
"""

    const val MAIN_FRAG = """
#ifdef GL_ES
precision highp float;
#endif
varying vec3 v_wpos;
varying vec3 v_nrm;
varying vec4 v_color;
varying vec4 v_sh;
uniform sampler2D u_snowTex;
uniform sampler2D u_iceTex;
uniform sampler2D u_glintTex;
uniform sampler2D u_shadowTex;
uniform vec3 u_cam;
uniform vec3 u_sunDir;
uniform vec3 u_sunCol;
uniform vec3 u_ambSky;
uniform vec3 u_ambGnd;
uniform vec3 u_fogColor;
uniform vec3 u_fogSun;
uniform vec2 u_fog;
uniform float u_world;
uniform float u_shadowOn;
uniform float u_shadowTexel;
uniform float u_exposure;
uniform vec3 u_skyZen;
uniform vec3 u_skyHor;
uniform vec3 u_lampPos;
uniform vec3 u_lampDir;
uniform float u_lampOn;
uniform vec4 u_tint;

vec3 toLin(vec3 c) { return pow(c, vec3(2.2)); }
vec3 aces(vec3 x) { return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0); }

float unpackDepth(vec4 c) { return dot(c, vec4(1.0, 1.0 / 255.0, 1.0 / 65025.0, 1.0 / 16581375.0)); }

float shadowAt(vec3 N) {
    if (u_shadowOn < 0.5) return 1.0;
    vec3 p = v_sh.xyz / v_sh.w * 0.5 + 0.5;
    if (p.x < 0.0 || p.x > 1.0 || p.y < 0.0 || p.y > 1.0 || p.z > 1.0) return 1.0;
    float ndl = max(dot(N, u_sunDir), 0.0);
    float bias = 0.0012 + 0.0035 * (1.0 - ndl);
    float s = 0.0;
    for (int i = -1; i <= 1; i++) {
        for (int j = -1; j <= 1; j++) {
            float d = unpackDepth(texture2D(u_shadowTex, p.xy + vec2(float(i), float(j)) * u_shadowTexel));
            s += (p.z - bias > d) ? 0.0 : 1.0;
        }
    }
    s /= 9.0;
    vec2 e = min(p.xy, 1.0 - p.xy);
    float edge = smoothstep(0.0, 0.08, min(e.x, e.y));
    return mix(1.0, s, edge);
}

vec3 skyCol(vec3 d) {
    float h = clamp(d.y, 0.0, 1.0);
    vec3 c = mix(u_skyHor, u_skyZen, pow(h, 0.5));
    float sd = max(dot(d, u_sunDir), 0.0);
    c += vec3(1.0, 0.75, 0.45) * pow(sd, 8.0) * 0.35 + vec3(1.0, 0.9, 0.7) * pow(sd, 300.0) * 6.0;
    return c;
}

vec3 lampLight(vec3 N) {
    if (u_lampOn < 0.5) return vec3(0.0);
    vec3 Lp = u_lampPos - v_wpos;
    float d = length(Lp);
    vec3 L = Lp / max(d, 0.001);
    float c = dot(-L, u_lampDir);
    float cone = smoothstep(0.80, 0.93, c);
    float att = 1.0 / (1.0 + 0.05 * d + 0.004 * d * d);
    return vec3(1.0, 0.92, 0.75) * (max(dot(N, L), 0.0) * 0.8 + 0.2) * cone * att * 24.0;
}

void main() {
    vec3 toCam = u_cam - v_wpos;
    float dist = length(toCam);
    vec3 V = toCam / max(dist, 0.001);
    float f = 1.0 - exp(-max(dist - u_fog.x, 0.0) * u_fog.y);
    float sunS = pow(max(dot(-V, u_sunDir), 0.0), 9.0) * 0.8;
    vec3 fogc = mix(u_fogColor, u_fogSun, sunS);

    float nl = length(v_nrm);
    if (nl < 0.1) {
        // unlit: particles, blob shadows, flames
        vec3 c = mix(v_color.rgb, pow(fogc, vec3(1.0 / 2.2)), f);
        gl_FragColor = vec4(c, v_color.a);
        return;
    }
    vec3 N = v_nrm / nl;
    vec3 L = u_sunDir;
    float mat = 1.0;
    float alpha = 1.0;
    if (u_world > 0.5) { mat = v_color.a; } else { alpha = v_color.a; }
    vec3 albedo = toLin(v_color.rgb);
    float sh = shadowAt(N);
    vec3 lamp = lampLight(N);
    vec3 amb = mix(u_ambGnd, u_ambSky, N.y * 0.5 + 0.5);
    vec2 uv = v_wpos.xz;
    float near = 1.0 - smoothstep(30.0, 140.0, dist);
    vec3 col;

    if (u_world > 1.5) {
        // ---------- vehicles & riders: material code in vertex alpha ----------
        float m = v_color.a;
        vec3 Rv = reflect(-V, N);
        vec3 env = skyCol(vec3(Rv.x, abs(Rv.y), Rv.z));
        if (Rv.y < 0.0) env = mix(env, vec3(0.85, 0.9, 1.0) * (amb + u_sunCol * 0.3), 0.6);   // snow below
        float ndl = dot(N, L);
        float wrap = clamp((ndl + 0.15) / 1.15, 0.0, 1.0);
        vec3 H = normalize(L + V);
        float fres = pow(1.0 - max(dot(N, V), 0.0), 5.0);
        if (m > 0.85) {            // glossy clear-coated paint
            col = albedo * (u_sunCol * wrap * sh + amb) + env * (0.05 + 0.6 * fres) * 0.7
                + u_sunCol * pow(max(dot(N, H), 0.0), 180.0) * 2.2 * sh;
        } else if (m > 0.65) {     // chrome / brushed aluminium
            col = albedo * 0.25 * (u_sunCol * wrap * sh + amb) + env * albedo * 0.9
                + u_sunCol * pow(max(dot(N, H), 0.0), 70.0) * 1.4 * sh;
        } else if (m > 0.45) {     // rubber, black plastic
            col = albedo * (u_sunCol * wrap * sh + amb) + u_sunCol * pow(max(dot(N, H), 0.0), 16.0) * 0.07 * sh;
        } else if (m > 0.25) {     // glass, visor
            col = albedo * 0.35 * amb + env * (0.2 + 0.8 * fres) + u_sunCol * pow(max(dot(Rv, L), 0.0), 400.0) * 5.0 * sh;
        } else if (m > 0.08) {     // fabric (suit, gloves)
            col = albedo * (u_sunCol * wrap * sh + amb) + amb * albedo * pow(1.0 - max(dot(N, V), 0.0), 2.5) * 0.6;
        } else {                   // lamps
            col = albedo * (1.6 + 3.5 * u_lampOn);
        }
        col += albedo * lamp;
        alpha = 1.0;
    } else if (mat < 0.4) {
        // ---------- ice: cracks, fresnel sky reflection, hard sun glint ----------
        vec4 i1 = texture2D(u_iceTex, uv * 0.11);
        vec4 i2 = texture2D(u_iceTex, uv * 0.031 + 0.4);
        vec2 dn = ((i1.xy - 0.5) * 1.1 + (i2.xy - 0.5) * 0.8) * 2.0;
        N = normalize(N + vec3(dn.x, 0.0, dn.y) * 0.22 * near);
        float crack = i1.z * near;
        albedo *= 1.0 - 0.28 * crack;
        float ndl = max(dot(N, L), 0.0);
        vec3 base = albedo * (u_sunCol * ndl * 0.55 * sh + amb * 0.9) + vec3(0.0, 0.05, 0.09) * (0.6 + 0.4 * i2.w);
        vec3 R = reflect(-V, N);
        float fres = 0.05 + 0.95 * pow(1.0 - max(dot(N, V), 0.0), 4.0);
        vec3 refl = skyCol(vec3(R.x, abs(R.y), R.z));
        col = mix(base, refl, clamp(fres + 0.16, 0.0, 0.92));
        float sp = pow(max(dot(R, L), 0.0), 260.0) * 7.0 + pow(max(dot(R, L), 0.0), 40.0) * 0.5;
        col += u_sunCol * sp * sh + albedo * lamp * 0.6;
    } else if (mat < 0.8) {
        // ---------- snow (and deep snow): drifts, sub-surface glow, glitter ----------
        vec4 t1 = texture2D(u_snowTex, uv * 0.21);
        vec4 t2 = texture2D(u_snowTex, uv * 0.047 + 0.37);
        vec4 t3 = texture2D(u_snowTex, uv * 0.9);
        vec2 dn = ((t1.xy - 0.5) * 1.0 + (t2.xy - 0.5) * 1.5 + (t3.xy - 0.5) * 0.5 * near) * 2.0;
        float deep = step(0.6, mat);
        N = normalize(N + vec3(dn.x, 0.0, dn.y) * (0.5 + 0.35 * deep) * mix(0.35, 1.0, near));
        albedo *= mix(1.0, 0.86 + 0.28 * t1.z, near) * (1.0 - 0.06 * deep);
        float ndl = dot(N, L);
        float wrap = clamp((ndl + 0.3) / 1.3, 0.0, 1.0);
        col = albedo * (u_sunCol * wrap * sh + amb);
        // light scattered inside the snow: cold blue glow in shade
        col += albedo * vec3(0.03, 0.08, 0.16) * (1.0 - sh * wrap) * 1.2;
        // glitter: sparse tiny mirrors catching the sun
        vec3 g = texture2D(u_glintTex, uv * 1.7).xyz;
        vec3 gn = normalize(vec3(g.x * 2.0 - 1.0, g.y * 1.6 + 0.2, g.z * 2.0 - 1.0));
        vec3 H = normalize(L + V);
        float glit = pow(max(dot(gn, H), 0.0), 220.0) * step(0.80, t1.w + t3.w * 0.9);
        float glit2 = pow(max(dot(normalize(gn + N), H), 0.0), 90.0) * 0.05;
        col += u_sunCol * (glit * 14.0 * near + glit2 * near) * sh;
        // soft sheen at grazing angles
        col += amb * pow(1.0 - max(dot(N, V), 0.0), 4.0) * 0.18;
        col += albedo * lamp;
    } else if (mat > 0.86 && mat < 0.94) {
        // ---------- emissive: lit cabin windows (glow at night) ----------
        col = albedo * (1.3 + 3.5 * u_lampOn);
    } else {
        // ---------- solid objects: trees, rocks, sleds, poles ----------
        float ndl = dot(N, L);
        float wrap = clamp((ndl + 0.2) / 1.2, 0.0, 1.0);
        col = albedo * (u_sunCol * wrap * sh + amb);
        vec3 H = normalize(L + V);
        col += u_sunCol * pow(max(dot(N, H), 0.0), 48.0) * 0.22 * sh;
        col += skyCol(N) * pow(1.0 - max(dot(N, V), 0.0), 3.0) * 0.12 * albedo;
        col += albedo * lamp;
    }

    col = mix(col, fogc, f);
    col = aces(col * u_exposure);
    col = pow(col, vec3(1.0 / 2.2));
    gl_FragColor = vec4(col * u_tint.rgb, alpha * u_tint.a);
}
"""

    // ------------------------------------------------------------------------------------------------
    // Shadow map: depth packed into RGBA8 (GLES2 has no portable depth textures)
    // ------------------------------------------------------------------------------------------------
    const val DEPTH_VERT = """
attribute vec3 a_position;
uniform mat4 u_lightVP;
uniform mat4 u_model;
void main() { gl_Position = u_lightVP * (u_model * vec4(a_position, 1.0)); }
"""
    const val DEPTH_FRAG = """
#ifdef GL_ES
precision highp float;
#endif
void main() {
    float d = gl_FragCoord.z;
    vec4 enc = vec4(1.0, 255.0, 65025.0, 16581375.0) * d;
    enc = fract(enc);
    enc -= enc.yzww * vec4(1.0 / 255.0, 1.0 / 255.0, 1.0 / 255.0, 0.0);
    gl_FragColor = enc;
}
"""

    // ------------------------------------------------------------------------------------------------
    // Procedural sky: gradient, sun, drifting clouds
    // ------------------------------------------------------------------------------------------------
    const val SKY_VERT = """
attribute vec3 a_position;
uniform mat4 u_proj;
varying vec3 v_dir;
void main() {
    v_dir = a_position;
    gl_Position = u_proj * vec4(a_position, 1.0);
}
"""
    const val SKY_FRAG = """
#ifdef GL_ES
precision highp float;
#endif
varying vec3 v_dir;
uniform vec3 u_sunDir;
uniform float u_time;
uniform float u_exposure;
uniform vec3 u_zen;
uniform vec3 u_mid;
uniform vec3 u_hor;
uniform vec3 u_glow;
uniform vec3 u_disc;
uniform vec2 u_discCut;
uniform float u_stars;
uniform vec3 u_cloud;
uniform float u_cover;
uniform float u_aurora;

float hash3(vec3 p) { return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453); }
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
    vec2 i = floor(p); vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
    float a = 0.5; float s = 0.0;
    for (int i = 0; i < 5; i++) { s += a * noise(p); p = p * 2.03 + vec2(1.7, 9.2); a *= 0.5; }
    return s;
}
vec3 aces(vec3 x) { return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0); }

void main() {
    vec3 d = normalize(v_dir);
    float h = d.y;
    vec3 c = mix(u_hor, u_mid, smoothstep(0.0, 0.25, h));
    c = mix(c, u_zen, smoothstep(0.2, 0.9, h));
    if (h < 0.0) c = u_hor * 0.95;
    float sd = max(dot(d, u_sunDir), 0.0);
    c += u_glow * pow(sd, 6.0) * 0.30;
    c += u_glow * 1.1 * pow(sd, 48.0) * 0.55;
    if (u_stars > 0.0 && h > 0.0) {
        vec3 q = d * 170.0;
        vec3 cell = floor(q);
        float r = hash3(cell);
        vec3 f = fract(q) - 0.5;
        float star = step(0.9965, r) * smoothstep(0.35, 0.0, length(f));
        c += vec3(0.9, 0.95, 1.0) * star * (0.6 + 0.4 * sin(u_time * 2.0 + r * 60.0)) * u_stars * smoothstep(0.0, 0.15, h) * 2.0;
    }
    // clouds on a projected plane, lit from the sun side
    if (h > 0.01) {
        vec2 p = d.xz / (h + 0.28) * 1.4 + vec2(u_time * 0.006, u_time * 0.002);
        float n = fbm(p);
        float cl = smoothstep(0.50 - u_cover * 0.48, 0.78 - u_cover * 0.42, n) * smoothstep(0.01 - u_cover * 0.2, 0.22, h);
        float n2 = fbm(p + u_sunDir.xz * 0.12);
        float lit = clamp(0.55 + (n - n2) * 3.0, 0.0, 1.0);
        vec3 shade = vec3(0.50, 0.58, 0.74) * u_cloud;
        vec3 bright = vec3(1.05, 0.98, 0.90) * u_cloud;
        vec3 cc = mix(shade, bright, lit);
        cc += u_glow * pow(sd, 10.0) * 0.5 * u_cloud;
        c = mix(c, cc, cl * 0.9);
    }
    // northern lights: three wavy curtains with fine vertical rays, green at the base, violet on top
    if (u_aurora > 0.0 && h > 0.0) {
        float az = atan(d.z, d.x);
        vec2 dir = normalize(d.xz + vec2(1e-4));
        vec3 ac = vec3(0.0);
        for (int k = 0; k < 3; k++) {
            float fk = float(k);
            float wave = sin(az * (2.0 + fk) + u_time * 0.05 * (1.0 + fk) + fk * 2.1) * 0.05
                + (noise(dir * 2.5 + vec2(fk * 5.0, u_time * 0.04)) - 0.5) * 0.12;
            float base = 0.16 + fk * 0.07 + wave;
            float dy = h - base;
            float curtain = smoothstep(-0.025, 0.0, dy) * exp(-max(dy, 0.0) * (8.0 - fk * 2.0));
            float rays = 0.45 + 0.55 * noise(dir * 55.0 + vec2(fk * 13.0, u_time * 0.25 + fk));
            vec3 col = mix(vec3(0.12, 1.0, 0.45), vec3(0.65, 0.25, 1.0), clamp(dy * 5.0, 0.0, 1.0));
            ac += col * curtain * rays * (0.65 - fk * 0.15);
        }
        float sector = smoothstep(-0.3, 0.6, sin(az + 0.6));
        c += ac * u_aurora * sector * (1.0 - u_cover * 0.8) * 0.6;
    }
    float disc = smoothstep(u_discCut.x, u_discCut.y, sd) * (1.0 - u_cover * 0.9);
    c = mix(c, u_disc, disc);
    float g = dot(c, vec3(0.3, 0.5, 0.2));
    c = mix(c, vec3(g) * 0.92, u_cover * 0.55);
    c = aces(c * u_exposure);
    c = pow(c, vec3(1.0 / 2.2));
    gl_FragColor = vec4(c, 1.0);
}
"""

    // ------------------------------------------------------------------------------------------------
    // Post processing: bright pass, separable blur, composite (FXAA, bloom, vignette, grade)
    // ------------------------------------------------------------------------------------------------
    const val POST_VERT = """
attribute vec2 a_position;
varying vec2 v_uv;
void main() {
    v_uv = a_position * 0.5 + 0.5;
    gl_Position = vec4(a_position, 0.0, 1.0);
}
"""
    const val BRIGHT_FRAG = """
#ifdef GL_ES
precision mediump float;
#endif
varying vec2 v_uv;
uniform sampler2D u_tex;
void main() {
    vec3 c = texture2D(u_tex, v_uv).rgb;
    float l = max(max(c.r, c.g), c.b);
    float k = smoothstep(0.93, 1.0, l);
    gl_FragColor = vec4(c * k, 1.0);
}
"""
    const val BLUR_FRAG = """
#ifdef GL_ES
precision mediump float;
#endif
varying vec2 v_uv;
uniform sampler2D u_tex;
uniform vec2 u_dir;
void main() {
    vec3 c = texture2D(u_tex, v_uv).rgb * 0.227;
    c += texture2D(u_tex, v_uv + u_dir * 1.385).rgb * 0.316 + texture2D(u_tex, v_uv - u_dir * 1.385).rgb * 0.316;
    c += texture2D(u_tex, v_uv + u_dir * 3.231).rgb * 0.070 + texture2D(u_tex, v_uv - u_dir * 3.231).rgb * 0.070;
    gl_FragColor = vec4(c, 1.0);
}
"""
    const val COMP_FRAG = """
#ifdef GL_ES
precision mediump float;
#endif
varying vec2 v_uv;
uniform sampler2D u_tex;
uniform sampler2D u_bloom;
uniform vec2 u_px;
uniform float u_bloomK;
float luma(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }
void main() {
    vec3 nw = texture2D(u_tex, v_uv + vec2(-1.0, -1.0) * u_px).rgb;
    vec3 ne = texture2D(u_tex, v_uv + vec2(1.0, -1.0) * u_px).rgb;
    vec3 sw = texture2D(u_tex, v_uv + vec2(-1.0, 1.0) * u_px).rgb;
    vec3 se = texture2D(u_tex, v_uv + vec2(1.0, 1.0) * u_px).rgb;
    vec3 m = texture2D(u_tex, v_uv).rgb;
    float lnw = luma(nw), lne = luma(ne), lsw = luma(sw), lse = luma(se), lm = luma(m);
    float lmin = min(lm, min(min(lnw, lne), min(lsw, lse)));
    float lmax = max(lm, max(max(lnw, lne), max(lsw, lse)));
    vec2 dir = vec2(-((lnw + lne) - (lsw + lse)), (lnw + lsw) - (lne + lse));
    float reduce = max((lnw + lne + lsw + lse) * 0.03125, 0.0078125);
    float rcp = 1.0 / (min(abs(dir.x), abs(dir.y)) + reduce);
    dir = clamp(dir * rcp, vec2(-6.0), vec2(6.0)) * u_px;
    vec3 a = 0.5 * (texture2D(u_tex, v_uv + dir * (1.0 / 3.0 - 0.5)).rgb + texture2D(u_tex, v_uv + dir * (2.0 / 3.0 - 0.5)).rgb);
    vec3 b = a * 0.5 + 0.25 * (texture2D(u_tex, v_uv + dir * -0.5).rgb + texture2D(u_tex, v_uv + dir * 0.5).rgb);
    float lb = luma(b);
    vec3 c = (lb < lmin || lb > lmax) ? a : b;
    c += texture2D(u_bloom, v_uv).rgb * u_bloomK;
    // gentle S-curve and a touch of saturation, then vignette
    c = mix(c, c * c * (3.0 - 2.0 * c), 0.25);
    float g = luma(c);
    c = mix(vec3(g), c, 1.08);
    vec2 q = v_uv - 0.5;
    c *= 1.0 - dot(q, q) * 0.55;
    gl_FragColor = vec4(c, 1.0);
}
"""
}

/** Offscreen scene target + bloom chain + final composite. */
class PostFx : Disposable {
    private var scene: FrameBuffer? = null
    private var bloomA: FrameBuffer? = null
    private var bloomB: FrameBuffer? = null
    private var w = 0
    private var h = 0
    private val quad = Mesh(true, 3, 0, VertexAttributes(VertexAttribute(VertexAttributes.Usage.Position, 2, "a_position"))).also {
        it.setVertices(floatArrayOf(-1f, -1f, 3f, -1f, -1f, 3f))
    }
    private val bright = ShaderProgram(Shaders.POST_VERT, Shaders.BRIGHT_FRAG)
    private val blur = ShaderProgram(Shaders.POST_VERT, Shaders.BLUR_FRAG)
    private val comp = ShaderProgram(Shaders.POST_VERT, Shaders.COMP_FRAG)

    init {
        for (s in listOf(bright, blur, comp)) check(s.isCompiled) { "post shader: " + s.log }
    }

    private fun mk(wid: Int, hei: Int, depth: Boolean): FrameBuffer {
        val f = FrameBuffer(Pixmap.Format.RGBA8888, max(2, wid), max(2, hei), depth)
        f.colorBufferTexture.setFilter(Texture.TextureFilter.Linear, Texture.TextureFilter.Linear)
        f.colorBufferTexture.setWrap(Texture.TextureWrap.ClampToEdge, Texture.TextureWrap.ClampToEdge)
        return f
    }

    /** Binds the scene target (size = screen * scale). */
    fun begin(screenW: Int, screenH: Int, q: Quality) {
        val tw = max(64, (screenW * q.scale).toInt()); val th = max(64, (screenH * q.scale).toInt())
        if (scene == null || w != tw || h != th) {
            scene?.dispose(); bloomA?.dispose(); bloomB?.dispose()
            scene = mk(tw, th, true)
            bloomA = mk(tw / 4, th / 4, false); bloomB = mk(tw / 4, th / 4, false)
            w = tw; h = th
        }
        scene!!.begin()
    }

    private fun pass(sh: ShaderProgram) { quad.render(sh, GL20.GL_TRIANGLES) }

    fun end(screenW: Int, screenH: Int, q: Quality) {
        val sc = scene!!
        sc.end()
        Gdx.gl.glDisable(GL20.GL_DEPTH_TEST); Gdx.gl.glDisable(GL20.GL_CULL_FACE); Gdx.gl.glDisable(GL20.GL_BLEND)
        val a = bloomA!!; val b = bloomB!!
        if (q.bloom) {
            a.begin()
            bright.bind(); sc.colorBufferTexture.bind(0); bright.setUniformi("u_tex", 0); pass(bright)
            a.end()
            for (i in 0..1) {
                b.begin()
                blur.bind(); a.colorBufferTexture.bind(0); blur.setUniformi("u_tex", 0)
                blur.setUniformf("u_dir", 1.2f / a.width, 0f); pass(blur)
                b.end()
                a.begin()
                blur.bind(); b.colorBufferTexture.bind(0); blur.setUniformi("u_tex", 0)
                blur.setUniformf("u_dir", 0f, 1.2f / a.height); pass(blur)
                a.end()
            }
        }
        Gdx.gl.glViewport(0, 0, screenW, screenH)
        comp.bind()
        sc.colorBufferTexture.bind(0); comp.setUniformi("u_tex", 0)
        a.colorBufferTexture.bind(1); comp.setUniformi("u_bloom", 1)
        Gdx.gl.glActiveTexture(GL20.GL_TEXTURE0)
        comp.setUniformf("u_px", 1f / sc.width, 1f / sc.height)
        comp.setUniformf("u_bloomK", if (q.bloom) 0.4f else 0f)
        pass(comp)
    }

    override fun dispose() {
        scene?.dispose(); bloomA?.dispose(); bloomB?.dispose(); quad.dispose()
        bright.dispose(); blur.dispose(); comp.dispose()
    }
}

/** Sun shadow map (depth packed in RGBA8) with a texel-snapped orthographic light camera. */
class ShadowMap(val size: Int) : Disposable {
    val fbo = FrameBuffer(Pixmap.Format.RGBA8888, size, size, true).also {
        it.colorBufferTexture.setFilter(Texture.TextureFilter.Nearest, Texture.TextureFilter.Nearest)
        it.colorBufferTexture.setWrap(Texture.TextureWrap.ClampToEdge, Texture.TextureWrap.ClampToEdge)
    }
    val texture: Texture get() = fbo.colorBufferTexture
    override fun dispose() { fbo.dispose() }
}
