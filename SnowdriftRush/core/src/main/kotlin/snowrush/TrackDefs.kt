package snowrush

/** Everything that makes one circuit different from another. Features are fractions of the lap. */
class TrackDef(
    val id: String,
    val name: String,
    val desc: String,
    val control: FloatArray,        // closed Catmull-Rom loop, x,z pairs
    val scale: Float,
    val laps: Int,
    val rampU: FloatArray,          // start of each ramp (fraction of the lap)
    val rampK: FloatArray,          // size multiplier of each ramp (1 = classic)
    val forkU: FloatArray? = null,  // start/end of the fork, or none
    val patches: List<Patch> = emptyList(),
    val noiseAmp: Float = 1f,       // terrain hilliness
    val noisePhase: Float = 0f,
    val rollerAmp: Float = 0.9f,
    val lake: FloatArray? = null,   // u, lateral offset, radius of a frozen lake the road crosses
    val climb: Float = 0f,          // metres the road climbs above the valley (mountain road with drop-offs)
    val night: Boolean = false,     // always raced at night under the northern lights
)

object TrackDefs {
    private fun pts(vararg p: Int) = FloatArray(p.size) { p[it].toFloat() }

    val CLASSIC = TrackDef(
        id = "", name = "КЛАСИКА", desc = "ПАГОРБИ, РОЗВИЛКА, 5 ТРАМПЛІНІВ",
        control = floatArrayOf(
            0f, 0f, 160f, -6f, 320f, -30f, 450f, -110f, 520f, -230f, 480f, -350f, 360f, -410f,
            250f, -380f, 190f, -290f, 110f, -250f, 20f, -300f, -70f, -390f, -190f, -420f,
            -300f, -360f, -340f, -240f, -300f, -130f, -200f, -60f, -100f, -20f,
        ),
        scale = 0.8f, laps = 3,
        rampU = floatArrayOf(0.04f, 0.16f, 0.29f, 0.55f, 0.82f),
        rampK = floatArrayOf(1f, 1f, 1f, 1f, 1f),
        forkU = floatArrayOf(0.88f, 0.965f),
        patches = listOf(
            Patch(0.09f, 0.125f, Surface.ICE, 0),
            Patch(0.70f, 0.74f, Surface.ICE, 0),
            Patch(0.36f, 0.40f, Surface.DEEP, -1),
            Patch(0.605f, 0.625f, Surface.DEEP, 0),
            Patch(0.755f, 0.79f, Surface.DEEP, 1),
        ),
    )

    val BIG_AIR = TrackDef(
        id = "bigair", name = "ВЕЛИКИЙ СТРИБОК", desc = "ДОВГІ ПРЯМІ І ВЕЛИЧЕЗНІ ТРАМПЛІНИ",
        control = pts(0, 0, 175, 0, 350, 0, 525, 0, 700, 0, 800, -70, 830, -180, 770, -270, 670, -320, 500, -320,
            330, -320, 160, -320, 40, -290, -50, -220, -80, -120, -60, -40),
        scale = 0.9f, laps = 3,
        rampU = floatArrayOf(0.05f, 0.14f, 0.22f, 0.57f, 0.68f),
        rampK = floatArrayOf(1.6f, 1.9f, 2.2f, 2.0f, 2.4f),
        patches = listOf(
            Patch(0.35f, 0.40f, Surface.ICE, 0),
            Patch(0.42f, 0.46f, Surface.DEEP, -1),
            Patch(0.84f, 0.88f, Surface.ICE, 0),
            Patch(0.91f, 0.94f, Surface.DEEP, 1),
        ),
        noiseAmp = 0.55f, noisePhase = 2.1f, rollerAmp = 0.5f,
    )

    val CANYON = TrackDef(
        id = "canyon", name = "КРИЖАНИЙ КАНЬЙОН", desc = "ЛІД, КРУТІ ПАГОРБИ, МЕГА-СТРИБКИ",
        control = pts(0, 0, 150, 0, 300, 0, 450, 0, 560, -70, 580, -170, 520, -260, 400, -300, 330, -230, 250, -170,
            160, -230, 90, -310, -20, -330, -110, -270, -130, -160, -90, -60),
        scale = 1.2f, laps = 2,
        rampU = floatArrayOf(0.03f, 0.12f),
        rampK = floatArrayOf(2.6f, 2.8f),
        patches = listOf(
            Patch(0.26f, 0.36f, Surface.ICE, 0),
            Patch(0.40f, 0.45f, Surface.DEEP, 0),
            Patch(0.56f, 0.68f, Surface.ICE, 0),
            Patch(0.80f, 0.85f, Surface.DEEP, -1),
        ),
        noiseAmp = 1.25f, noisePhase = 4.0f, rollerAmp = 1.1f,
    )

    val LAKE = TrackDef(
        id = "lake", name = "ЗАМЕРЗЛЕ ОЗЕРО", desc = "ДОРОГА ЧЕРЕЗ ДЗЕРКАЛЬНИЙ ЛІД",
        control = pts(0, 0, 180, 0, 360, 10, 500, -60, 540, -190, 470, -300, 330, -340, 180, -320, 60, -250,
            -60, -260, -170, -200, -190, -90, -110, -20),
        scale = 1.0f, laps = 3,
        rampU = floatArrayOf(0.09f, 0.48f, 0.545f),
        rampK = floatArrayOf(1.1f, 1.3f, 1.5f),
        patches = listOf(Patch(0.70f, 0.74f, Surface.DEEP, -1), Patch(0.30f, 0.33f, Surface.DEEP, 1)),
        noiseAmp = 0.8f, noisePhase = 5.2f, rollerAmp = 0.6f,
        lake = floatArrayOf(0.10f, 55f, 125f),
    )

    val SERPENTINE = TrackDef(
        id = "serp", name = "ГІРСЬКИЙ СЕРПАНТИН", desc = "ШПИЛЬКИ НАД ПРІРВОЮ, ПІДЙОМ У ГОРИ",
        control = pts(0, 0, 60, 0, 120, 0, 180, 0, 220, 0, 273, -17, 306, -62, 306, -118, 273, -163, 220, -180, 160, -180, 100, -180, 40, -180, 0, -180, -53, -197, -86, -242, -86, -298, -53, -343, 0, -360, 60, -360, 120, -360, 180, -360, 240, -360, 320, -355, 400, -325, 460, -265, 490, -185, 495, -95, 480, -5, 440, 75, 370, 135, 280, 165, 180, 170, 80, 160, 20, 150, -40, 140, -89, 119, -110, 70, -89, 21, -40, 0),
        scale = 0.9f, laps = 2,
        rampU = floatArrayOf(0.405f, 0.80f),
        rampK = floatArrayOf(1.3f, 1.6f),
        patches = listOf(Patch(0.29f, 0.34f, Surface.ICE, 0), Patch(0.60f, 0.63f, Surface.DEEP, 1)),
        noiseAmp = 0.6f, noisePhase = 3.3f, rollerAmp = 0.5f,
        climb = 42f,
    )

    val AURORA = TrackDef(
        id = "aurora", name = "ПІВНІЧНЕ СЯЙВО", desc = "НІЧНА ГОНКА ПІД СЯЙВОМ, ВІРАЖІ",
        control = pts(0, 0, 170, 0, 320, 20, 430, 90, 470, 200, 430, 300, 310, 340, 210, 310, 150, 360, 150, 450,
            100, 540, -20, 570, -130, 510, -180, 400, -170, 300, -215, 205, -250, 110, -200, 25, -100, -10),
        scale = 1.0f, laps = 3,
        rampU = floatArrayOf(0.06f, 0.20f, 0.56f, 0.80f),
        rampK = floatArrayOf(1.4f, 1.2f, 1.8f, 1.5f),
        patches = listOf(
            Patch(0.40f, 0.45f, Surface.ICE, 0),
            Patch(0.66f, 0.69f, Surface.DEEP, 1),
            Patch(0.88f, 0.92f, Surface.ICE, 0),
        ),
        noiseAmp = 0.9f, noisePhase = 6.4f, rollerAmp = 0.7f,
        night = true,
    )

    val ALL = listOf(CLASSIC, BIG_AIR, CANYON, LAKE, SERPENTINE, AURORA)
}
