package com.greg.skitracker.core.learn

import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Bewegung eines Snowboarders für die Lern-Animationen. Alles rechnet in Hang-Koordinaten (Meter): `x` quer zum Hang
 * (nach rechts, wenn man von unten hinaufschaut), `y` die Falllinie hinunter, `z` senkrecht vom Schnee weg.
 * Gerechnet wird für Regular (linker Fuß vorne); Goofy ist das Spiegelbild in `x`.
 */
data class Vec3(val x: Double, val y: Double, val z: Double) {
    operator fun plus(o: Vec3) = Vec3(x + o.x, y + o.y, z + o.z)
    operator fun minus(o: Vec3) = Vec3(x - o.x, y - o.y, z - o.z)
    operator fun times(k: Double) = Vec3(x * k, y * k, z * k)
    infix fun dot(o: Vec3) = x * o.x + y * o.y + z * o.z
    val length get() = sqrt(this dot this)
    fun normalized() = this * (1 / max(length, 1e-9))
    fun mix(o: Vec3, k: Double) = this * (1 - k) + o * k
}

/** Wert über der Zeit: Stützpunkte (Sekunde zu Wert), dazwischen weich überblendet. */
class Track(private vararg val keys: Pair<Double, Double>) {
    fun at(t: Double): Double {
        if (t <= keys.first().first) return keys.first().second
        val next = keys.indexOfFirst { it.first > t }
        if (next < 0) return keys.last().second
        val (t0, a) = keys[next - 1]
        val (t1, b) = keys[next]
        val k = (t - t0) / (t1 - t0)
        return a + (b - a) * k * k * (3 - 2 * k)
    }

    fun map(change: (Double) -> Double) = Track(*keys.map { it.first to change(it.second) }.toTypedArray())

    companion object {
        fun constant(value: Double) = Track(0.0 to value)
    }
}

/** Zustand in einem Augenblick. Winkel in Grad; [yaw] und [heading]: 0 = Falllinie hinunter, 90 = quer nach rechts. */
data class RiderState(
    /** Mitte des Boards im Hang. */
    val position: Vec3,
    /** Wohin die Nose zeigt. */
    val yaw: Double,
    /** Wohin sich das Board bewegt. */
    val heading: Double,
    /** m/s. */
    val speed: Double,
    /** Kantwinkel: über 0 Zehenkante, unter 0 Fersenkante, 0 flach. */
    val edge: Double,
    /** Beugung der Knie, 0 gestreckt bis 1 tief. */
    val bend: Double,
    /** Gewicht: -1 hinterer Fuß, 1 vorderer Fuß. */
    val weight: Double,
    /** Blickrichtung wie [yaw]. */
    val look: Double,
    val sit: Double,
    /** Oberkörper: 1 liegt auf dem Rücken, unter 0 kippt er nach vorne. */
    val recline: Double,
    val tuck: Double,
    /** Knie im Schnee: 0 stehend, 1 kniend. */
    val kneel: Double,
    /** Oberkörper nach vorne auf die Unterarme gestützt. */
    val prop: Double,
    /** So hoch ist der tiefste Punkt des Boards über dem Schnee, in Metern. */
    val lift: Double,
    /** Neigung des Boards der Länge nach in Grad, über 0 zeigt die Nose nach oben. */
    val pitch: Double,
    /** Freier hinterer Fuß: entlang des Boards, seitlich davon (über 0 Zehenseite) und Höhe; null = in der Bindung. */
    val freeFoot: Vec3?,
) {
    enum class Edge { HEEL, FLAT, TOE }

    /** Worauf der Körper ruht. */
    enum class Support { FEET, SEAT, BACK, KNEES, AIR }

    val support: Support get() = when {
        lift > 0.03 -> Support.AIR
        kneel > 0.5 -> Support.KNEES
        sit > 0.5 -> if (recline > 0.5) Support.BACK else Support.SEAT
        else -> Support.FEET
    }

    val engaged: Edge get() = when {
        edge > FLAT_BELOW -> Edge.TOE
        edge < -FLAT_BELOW -> Edge.HEEL
        else -> Edge.FLAT
    }

    companion object {
        /** Bis zu diesem Kantwinkel gilt das Board als flach. */
        const val FLAT_BELOW = 3.0
    }
}

/** Von wo aus man zuschaut. Winkel in Grad: [azimuth] 0 = von unten, -90 = von der Seite. */
enum class Viewpoint(val title: String, val azimuth: Double, val elevation: Double) {
    ANGLED("Schräg", -28.0, 28.0), SIDE("Seite", -76.0, 20.0), TOP("Oben", 0.0, 72.0)
}

/** Körperpunkte eines Augenblicks, bereit zum Zeichnen. „front“ ist der Fuß an der Nose. */
data class RiderPose(
    val center: Vec3, val along: Vec3, val toe: Vec3, val boardUp: Vec3,
    val frontAnkle: Vec3, val backAnkle: Vec3, val frontKnee: Vec3, val backKnee: Vec3,
    val frontHip: Vec3, val backHip: Vec3, val hips: Vec3, val chest: Vec3, val head: Vec3, val look: Vec3,
    val frontShoulder: Vec3, val backShoulder: Vec3, val frontElbow: Vec3, val backElbow: Vec3,
    val frontHand: Vec3, val backHand: Vec3,
) {
    /** Punkt auf dem Board: [a] entlang (Nose über 0), [side] seitlich (Zehenseite über 0). */
    fun onBoard(a: Double, side: Double) = center + along * a + toe * side

    companion object {
        const val BOARD_LENGTH = 1.5
        const val BOARD_WIDTH = 0.27
        const val BONE = 0.44
        /** Bis hier liegt das Board auf, dahinter biegen sich Nose und Tail nach oben. */
        const val CONTACT = 0.62
        private const val STANCE = 0.25
        private const val ANKLE = 0.10

        private fun direction(degrees: Double) = Math.toRadians(degrees).let { Vec3(sin(it), cos(it), 0.0) }

        fun of(s: RiderState): RiderPose {
            val n = Vec3(0.0, 0.0, 1.0)
            val f = direction(s.yaw)
            // Regular: die Zehen zeigen von der Fahrtrichtung aus nach rechts.
            val t = Vec3(-f.y, f.x, 0.0)
            val e = Math.toRadians(s.edge)
            val pitch = Math.toRadians(s.pitch)
            val along = f * cos(pitch) + n * sin(pitch)
            val flat = n * cos(pitch) - f * sin(pitch)
            val toe = t * cos(e) - flat * sin(e)
            val up = flat * cos(e) + t * sin(e)
            val center = s.position + n * (BOARD_WIDTH / 2 * abs(sin(e)) + CONTACT * abs(sin(pitch)) + s.lift)
            val frontAnkle = center + along * STANCE + up * ANKLE
            val backAnkle = s.freeFoot?.let { s.position + f * it.x + t * it.y + n * it.z } ?: (center - along * STANCE + up * ANKLE)

            // Der Körper lehnt sich zur belasteten Kante, am Hang ist das bergwärts.
            val lean = Math.toRadians(s.edge.coerceIn(-40.0, 40.0) * 0.7)
            val body = n * cos(lean) + t * sin(lean)
            val overEdge = if (s.edge < 0) -0.14 * s.bend else 0.05 * min(1.0, s.edge / 15)
            val standing = center + body * (0.90 - 0.34 * s.bend) + f * (0.13 * s.weight - 0.4 * sin(pitch)) + t * overEdge
            // Im Sitzen liegt der Po auf dem Schnee, gebeugt nah am Board. Im Knien stehen die Hüften über den Knien.
            val hips = standing.mix(s.position - t * (0.82 - 0.32 * s.bend) + n * 0.145, s.sit)
                .mix(s.position + t * (0.48 + 0.10 * s.prop) + n * 0.50, s.kneel)
            // Auf den Zehen kommt die Neigung aus Knien und Hüfte, der Oberkörper richtet sich auf. Sonst klappt er nach vorne.
            val forward = 0.12 + 0.45 * s.bend
            val upright = (s.edge / 40).coerceIn(0.0, 1.0)
            val torsoUp = (body + t * (forward * (1 - upright) - 0.35 * upright)).normalized()
                .mix((n + t * 0.35).normalized(), s.sit).mix((t * -1.0 + n * 0.05).normalized(), s.recline)
                .mix((n + t * 0.15).normalized(), s.kneel).mix((t - n * 0.37).normalized(), s.prop).normalized()
            val chest = hips + torsoUp * 0.46
            val head = chest + torsoUp.mix((n + t * 0.6).normalized(), s.recline * 0.6).mix((t + n * 0.5).normalized(), s.prop * 0.7).normalized() * 0.27
            val look = direction(s.look)
            // Die Schultern bleiben fast über dem Board und drehen nur etwas mit dem Blick mit.
            val shoulders = f.mix(look, 0.18).normalized()

            fun knee(ankle: Vec3, hip: Vec3, outward: Vec3): Vec3 {
                val d = hip - ankle
                val dist = min(d.length, 2 * BONE - 0.001)
                val axis = d.normalized()
                // Beim Knien zeigen die Knie in den Schnee statt nach außen.
                val pole = (t + outward * 0.35 + n * 0.2).mix(t - n * 0.6, s.kneel)
                val side = (pole - axis * (pole dot axis)).normalized()
                return ankle + axis * (dist / 2) + side * sqrt(BONE * BONE - dist * dist / 4)
            }

            val frontHip = hips + f * 0.09
            val backHip = hips - f * 0.09
            val frontShoulder = chest + shoulders * 0.19
            val backShoulder = chest - shoulders * 0.19
            fun hand(shoulder: Vec3, out: Vec3, sign: Double) =
                (shoulder + out * 0.40 + t * 0.14 - torsoUp * 0.20).mix(chest + t * 0.24 - shoulders * (0.10 * sign) + torsoUp * 0.02, s.tuck)
                    .mix((shoulder + t * 0.20).copy(z = 0.07), s.prop)
            val frontHand = hand(frontShoulder, shoulders, 1.0)
            val backHand = hand(backShoulder, shoulders * -1.0, -1.0)
            // Aufgestützt liegt der Unterarm im Schnee: Ellbogen unter der Schulter, Faust davor.
            fun elbow(a: Vec3, b: Vec3) = (a.mix(b, 0.5) - torsoUp * 0.09).mix((a - t * 0.06).copy(z = 0.07), s.prop)
            return RiderPose(
                center, along, toe, up, frontAnkle, backAnkle, knee(frontAnkle, frontHip, f), knee(backAnkle, backHip, f * -1.0),
                frontHip, backHip, hips, chest, head, look, frontShoulder, backShoulder,
                elbow(frontShoulder, frontHand), elbow(backShoulder, backHand), frontHand, backHand,
            )
        }
    }
}

/** Freier Fuß beim Anschieben: je ein Verlauf für entlang, seitlich, Höhe. */
class FootTrack(val along: Track, val side: Track, val height: Track)

/** Eine Animation in Schleife: Verläufe je Größe, daraus die gefahrene Spur, dazu Sätze zu den Zeitpunkten. */
class RiderMotion(
    val duration: Double,
    /** Hangneigung in Grad, zum besseren Sehen etwas steiler als beim Üben. */
    val slope: Double,
    /** Sichtbare Breite in Metern. */
    val viewWidth: Double,
    /** Was gerade passiert, ab dieser Sekunde. */
    val captions: List<Pair<Double, String>>,
    /** Ansicht, in der man diese Übung am besten versteht. */
    val bestView: Viewpoint = Viewpoint.ANGLED,
    private val yaw: Track,
    private val heading: Track,
    private val speed: Track,
    private val edge: Track,
    private val bend: Track = Track.constant(0.35),
    private val weight: Track = Track.constant(0.0),
    private val look: Track = heading,
    private val sit: Track = Track.constant(0.0),
    private val recline: Track = Track.constant(0.0),
    private val tuck: Track = Track.constant(0.0),
    private val kneel: Track = Track.constant(0.0),
    private val prop: Track = Track.constant(0.0),
    private val lift: Track = Track.constant(0.0),
    private val pitch: Track = Track.constant(0.0),
    private val foot: FootTrack? = null,
    /** Ab dieser Sekunde fährt man mit dem Tail voraus (Switch): „vorne“ ist dann der andere Fuß. */
    private val switchFrom: Double? = null,
) {
    /** Dieselbe Übung zur anderen Seite und damit auf der anderen Kante. */
    fun mirrored(captions: List<Pair<Double, String>>) = changed(captions, yaw.map { -it }, heading.map { -it }, look.map { -it }, weight, switchFrom)

    /** Dieselbe Spur mit dem Tail voraus. */
    fun switched(captions: List<Pair<Double, String>>) = changed(captions, yaw.map { it + 180 }, heading, look, weight.map { -it }, 0.0)

    /** Beide Umkehrungen vertauschen Zehen und Fersen. */
    private fun changed(captions: List<Pair<Double, String>>, yaw: Track, heading: Track, look: Track, weight: Track, switchFrom: Double?) = RiderMotion(
        duration, slope, viewWidth, captions, bestView, yaw, heading, speed, edge.map { -it }, bend, weight, look,
        sit, recline, tuck, kneel, prop, lift, pitch, foot, switchFrom,
    )

    /** Spur, vorab aufsummiert. */
    private val path: List<Vec3> by lazy {
        var p = Vec3(0.0, 0.0, 0.0)
        buildList {
            add(p)
            for (i in 0 until (duration / STEP).toInt() + 1) {
                val t = (i + 0.5) * STEP
                val h = Math.toRadians(heading.at(t))
                p += Vec3(sin(h), cos(h), 0.0) * (speed.at(t) * STEP)
                add(p)
            }
        }
    }

    fun isSwitch(time: Double) = switchFrom != null && time >= switchFrom

    fun state(time: Double): RiderState {
        val t = time.coerceIn(0.0, duration)
        val i = min((t / STEP).toInt(), path.size - 2)
        return RiderState(
            path[i].mix(path[i + 1], t / STEP - i), yaw.at(t), heading.at(t), speed.at(t), edge.at(t), bend.at(t), weight.at(t), look.at(t),
            sit.at(t), recline.at(t), tuck.at(t), kneel.at(t), prop.at(t), lift.at(t), pitch.at(t), foot?.let { Vec3(it.along.at(t), it.side.at(t), it.height.at(t)) },
        )
    }

    /** Wie schnell sich der Kantwinkel gerade ändert (Grad je Sekunde), für die Pfeile „Zehen hoch“ und „Fersen hoch“. */
    fun edgeChange(time: Double): Double {
        val from = time.coerceIn(0.0, duration - 0.1)
        return (edge.at(from + 0.1) - edge.at(from)) / 0.1
    }

    fun caption(time: Double): String = (captions.lastOrNull { it.first <= time } ?: captions.first()).second

    companion object {
        const val STEP = 1.0 / 60
    }
}
