package fr.armandmgt.selvan.features.activity

import kotlin.math.roundToInt

/** Effort score ("Score d'effort"): the value, its band and the Hotwire Forme page it pushes. */
data class EffortScoreModel(val value: Int, val bandLabel: String?) {
    fun path() = "/forme"

    companion object {
        private val bands = mapOf(
            "much_easier" to "Bien plus facile que d'habitude",
            "easier" to "Plus facile que d'habitude",
            "typical" to "Dans vos habitudes",
            "harder" to "Plus dur que d'habitude",
            "much_harder" to "Bien plus dur que d'habitude",
        )

        fun from(json: EffortScoreJson?): EffortScoreModel? =
            json?.let { EffortScoreModel(it.value.roundToInt(), it.band?.let(bands::get)) }
    }
}

/** One zone bar segment and table row. [colorArgb] matches the web's zone colors. */
data class ZoneRowModel(
    val label: String,
    val range: String,
    val time: String,
    val percent: Int,
    val colorArgb: Long,
)

data class ZoneSection(val title: String, val rows: List<ZoneRowModel>)

/** A hint shown instead of zones when the user's max HR / FTP is unset; its link pushes [path]. */
data class ZoneHint(val before: String, val link: String, val after: String, val path: String = "/user")

data class ZonesModel(
    val heartRate: ZoneSection? = null,
    val power: ZoneSection? = null,
    val heartRateHint: ZoneHint? = null,
    val powerHint: ZoneHint? = null,
) {
    companion object {
        private val hrLabels = listOf("Z1 · Récupération", "Z2 · Endurance", "Z3 · Aérobie", "Z4 · Seuil", "Z5 · Anaérobie")
        private val hrColors = longArrayOf(0xFF9CA3AF, 0xFF3B82F6, 0xFF10B981, 0xFFF59E0B, 0xFFEF4444)
        private val powerLabels = listOf(
            "Z1 · Récupération active", "Z2 · Endurance", "Z3 · Tempo", "Z4 · Seuil",
            "Z5 · VO2max", "Z6 · Anaérobie", "Z7 · Neuromusculaire",
        )
        private val powerColors = longArrayOf(
            0xFF9CA3AF, 0xFF3B82F6, 0xFF10B981, 0xFFFACC15, 0xFFF59E0B, 0xFFEF4444, 0xFF8B5CF6,
        )

        fun from(document: ActivityDocument): ZonesModel {
            val hr = document.heartRateZones?.takeIf { it.isNotEmpty() }
            val power = document.powerZones?.takeIf { it.isNotEmpty() }
            return ZonesModel(
                heartRate = hr?.let {
                    ZoneSection(
                        "Zones de fréquence cardiaque",
                        rows(it, hrLabels, hrColors) { z -> range(z.minBpm, z.maxBpm) },
                    )
                },
                power = power?.let {
                    ZoneSection(
                        "Zones de puissance",
                        rows(it, powerLabels, powerColors) { z -> range(z.minWatts, z.maxWatts) },
                    )
                },
                // Like the web: a hint only when the zones are missing but the activity has the data.
                heartRateHint = if (hr == null && document.avgHeartRate != null) {
                    ZoneHint("Définissez votre FC max dans ", "votre profil", " pour voir vos zones d'entraînement.")
                } else null,
                powerHint = if (power == null && document.avgPower != null) {
                    ZoneHint("Définissez votre FTP dans ", "votre profil", " pour voir vos zones de puissance.")
                } else null,
            )
        }

        private fun rows(
            zones: List<ZoneJson>,
            labels: List<String>,
            colors: LongArray,
            range: (ZoneJson) -> String,
        ) = zones.map { z ->
            ZoneRowModel(
                label = labels.getOrElse(z.zone - 1) { "Z${z.zone}" },
                range = range(z),
                time = if (z.seconds > 0) ActivityFormat.duration(z.seconds) else "—",
                percent = z.percent.roundToInt(),
                colorArgb = colors.getOrElse(z.zone - 1) { 0xFF9CA3AF },
            )
        }

        /** `< 114`, `114–133`, `≥ 171`, like the web table. */
        private fun range(min: Int?, max: Int?): String = when {
            min == null && max == null -> "—"
            min == null || min == 0 -> "< $max"
            max == null -> "≥ $min"
            else -> "$min–$max"
        }
    }
}
