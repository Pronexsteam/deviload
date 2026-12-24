// Made by tools/signs.py from Devil Music's own set of signs. Do not edit by hand.
package com.pronexsteam.devilmusic.ui

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.unit.dp

private class Line(val path: String, val fill: Float, val stroke: Float, val evenOdd: Boolean)

private fun sign(box: Float, vararg lines: Line) = lazy(LazyThreadSafetyMode.NONE) {
    ImageVector.Builder(defaultWidth = 24.dp, defaultHeight = 24.dp, viewportWidth = box, viewportHeight = box).apply {
        for (line in lines) addPath(
            pathData = PathParser().parsePathString(line.path).toNodes(),
            pathFillType = if (line.evenOdd) PathFillType.EvenOdd else PathFillType.NonZero,
            fill = if (line.fill > 0f) SolidColor(Color.Black) else null,
            fillAlpha = line.fill,
            stroke = if (line.stroke > 0f) SolidColor(Color.Black) else null,
            strokeLineWidth = line.stroke,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        )
    }.build()
}

/** The app's signs: a line at rest (0), solid when chosen (1). */
object Signs {
    val home0 by sign(24f,
        Line("M3.900 11c0-.8.300-1.500.9-2l5.400-4.900a2.700 2.700 0 0 1 3.600 0L19.200 9c.6.500.9 1.200.9 2v6.500a2.900 2.900 0 0 1-2.900 2.900H6.800a2.900 2.900 0 0 1-2.900-2.900z", 0.2f, 1.7f, false),
        Line("M9.700 20.200v-3.900a2.300 2.300 0 0 1 4.600 0v3.900", 0f, 1.7f, false),
    )
    val home1 by sign(24f,
        Line("M3 11c0-1 .4-2 1.200-2.700l5.400-4.900a3.600 3.600 0 0 1 4.800 0l5.400 4.900C20.600 9 21 10 21 11v6.500a3.800 3.800 0 0 1-3.800 3.800h-2.500v-5a2.700 2.700 0 0 0-5.400 0v5H6.800A3.800 3.800 0 0 1 3 17.500z", 1f, 0f, false),
    )
    val search by sign(24f,
        Line("M5.0 11.0a6.0 6.0 0 1 0 12.0 0a6.0 6.0 0 1 0 -12.0 0z", 0f, 1.8f, false),
        Line("m15.500 15.500 4 4", 0f, 1.8f, false),
    )
    val shelf0 by sign(24f,
        Line("M4.9 4.0h1.2999999999999998a1.5 1.5 0 0 1 1.5 1.5v13.0a1.5 1.5 0 0 1 -1.5 1.5h-1.2999999999999998a1.5 1.5 0 0 1 -1.5 -1.5v-13.0a1.5 1.5 0 0 1 1.5 -1.5z", 0.2f, 1.7f, false),
        Line("M10.8 4.0h1.2999999999999998a1.5 1.5 0 0 1 1.5 1.5v13.0a1.5 1.5 0 0 1 -1.5 1.5h-1.2999999999999998a1.5 1.5 0 0 1 -1.5 -1.5v-13.0a1.5 1.5 0 0 1 1.5 -1.5z", 0.2f, 1.7f, false),
        Line("M17.2 4.7h1.2999999999999998a1.5 1.5 0 0 1 1.5 1.5v12.2a1.5 1.5 0 0 1 -1.5 1.5h-1.2999999999999998a1.5 1.5 0 0 1 -1.5 -1.5v-12.2a1.5 1.5 0 0 1 1.5 -1.5z", 0.2f, 1.7f, false),
    )
    val shelf1 by sign(24f,
        Line("M4.6 3.2h1.7000000000000002a1.9 1.9 0 0 1 1.9 1.9v13.8a1.9 1.9 0 0 1 -1.9 1.9h-1.7000000000000002a1.9 1.9 0 0 1 -1.9 -1.9v-13.8a1.9 1.9 0 0 1 1.9 -1.9z", 1f, 0f, false),
        Line("M10.9 3.2h1.7000000000000002a1.9 1.9 0 0 1 1.9 1.9v13.8a1.9 1.9 0 0 1 -1.9 1.9h-1.7000000000000002a1.9 1.9 0 0 1 -1.9 -1.9v-13.8a1.9 1.9 0 0 1 1.9 -1.9z", 1f, 0f, false),
        Line("M17.4 4.0h1.5a1.9 1.9 0 0 1 1.9 1.9v12.8a1.9 1.9 0 0 1 -1.9 1.9h-1.5a1.9 1.9 0 0 1 -1.9 -1.9v-12.8a1.9 1.9 0 0 1 1.9 -1.9z", 1f, 0f, false),
    )
    val load0 by sign(24f,
        Line("M3.300 14.800c0-.8.600-1.400 1.400-1.400h1.900c.5 0 1 .3 1.300.7l.6.9c.5.7 1.200 1.100 2.100 1.100h2.800c.9 0 1.600-.4 2.100-1.100l.6-.9c.3-.4.8-.7 1.300-.7h1.900c.8 0 1.400.6 1.400 1.400v2.300a3.400 3.400 0 0 1-3.400 3.400H6.700a3.400 3.400 0 0 1-3.400-3.400z", 0.2f, 1.7f, false),
        Line("M12 3.300v8.300M8.600 8.400 12 11.800l3.400-3.400", 0f, 1.7f, false),
    )
    val load1 by sign(24f,
        Line("M3.300 14.800c0-.8.600-1.400 1.400-1.400h1.900c.5 0 1 .3 1.300.7l.6.9c.5.7 1.200 1.100 2.100 1.100h2.800c.9 0 1.600-.4 2.100-1.100l.6-.9c.3-.4.8-.7 1.300-.7h1.900c.8 0 1.400.6 1.400 1.400v2.300a3.400 3.400 0 0 1-3.400 3.400H6.700a3.400 3.400 0 0 1-3.400-3.400z", 1f, 1.7f, false),
        Line("M12 3.300v8M8.700 8.300 12 11.500l3.300-3.200", 0f, 2.3f, false),
    )
    val heart0 by sign(24f,
        Line("M12 20.100C7 16.600 3.200 13.300 3.200 9.300A4.700 4.700 0 0 1 12 6.900a4.700 4.700 0 0 1 8.800 2.400c0 4-3.800 7.300-8.800 10.800z", 0.2f, 1.7f, false),
    )
    val heart1 by sign(24f,
        Line("M12 20.100C7 16.600 3.200 13.300 3.200 9.300A4.700 4.700 0 0 1 12 6.900a4.700 4.700 0 0 1 8.800 2.400c0 4-3.800 7.300-8.800 10.800z", 1f, 1.7f, false),
    )
    val gear by sign(24f,
        Line("M17.80 10.46L20.48 10.55L20.48 13.45L17.80 13.54L17.19 15.01L19.02 16.96L16.96 19.02L15.01 17.19L13.54 17.80L13.45 20.48L10.55 20.48L10.46 17.80L8.99 17.19L7.04 19.02L4.98 16.96L6.81 15.01L6.20 13.54L3.52 13.45L3.52 10.55L6.20 10.46L6.81 8.99L4.98 7.04L7.04 4.98L8.99 6.81L10.46 6.20L10.55 3.52L13.45 3.52L13.54 6.20L15.01 6.81L16.96 4.98L19.02 7.04L17.19 8.99z", 0f, 1.8f, false),
        Line("M9.4 12.0a2.6 2.6 0 1 0 5.2 0a2.6 2.6 0 1 0 -5.2 0z", 0f, 1.8f, false),
    )
    val clock by sign(24f,
        Line("M3.1999999999999993 12.0a8.8 8.8 0 1 0 17.6 0a8.8 8.8 0 1 0 -17.6 0z", 0.2f, 1.7f, false),
        Line("M12 7v5l3.300 2.100", 0f, 1.7f, false),
    )
    val play by sign(24f,
        Line("M8 5v14l11-7z", 1f, 0f, false),
    )
    val pause by sign(24f,
        Line("M7 5h4v14H7zM13 5h4v14h-4z", 1f, 0f, false),
    )
    val next by sign(24f,
        Line("M6 6v12l9-6zM16 6h2.4v12H16z", 1f, 0f, false),
    )
    val back by sign(24f,
        Line("M18 6v12l-9-6zM5.6 6H8v12H5.6z", 1f, 0f, false),
    )
    val shuffle by sign(24f,
        Line("M4 7h3l9 10h4M4 17h3l3-3.300M13 10.300 16 7h4M18 5l2 2-2 2M18 15l2 2-2 2", 0f, 1.8f, false),
    )
    val loop by sign(24f,
        Line("M5 11V9a2 2 0 0 1 2-2h11M16 5l2 2-2 2M19 13v2a2 2 0 0 1-2 2H6M8 19l-2-2 2-2", 0f, 1.8f, false),
    )
    val loop1 by sign(24f,
        Line("M5 11V9a2 2 0 0 1 2-2h11M16 5l2 2-2 2M19 13v2a2 2 0 0 1-2 2H6M8 19l-2-2 2-2M11.200 10.800l1.300-.8v4.200", 0f, 1.8f, false),
    )
    val smart by sign(24f,
        Line("M4 7h2.500l8 10H19M4 17h2.500l2.600-3.200M17 15l2 2-2 2", 0f, 1.8f, false),
        Line("M17.500 11C14.600 9 13.300 7.600 13.300 5.900c0-1.300.9-2.200 2.100-2.200.9 0 1.600.4 2.100 1.200.5-.8 1.200-1.200 2.100-1.200 1.200 0 2.100.9 2.100 2.200 0 1.700-1.300 3.100-4.200 5.100z", 1f, 0f, false),
    )
    val words by sign(24f,
        Line("M6.0 6.0h12.0a2.5 2.5 0 0 1 2.5 2.5v7.5a2.5 2.5 0 0 1 -2.5 2.5h-12.0a2.5 2.5 0 0 1 -2.5 -2.5v-7.5a2.5 2.5 0 0 1 2.5 -2.5z", 0f, 1.8f, false),
        Line("M7 11h4M7 14.500h7M14 11h3M16.800 14.500h.4", 0f, 1.8f, false),
    )
    val list by sign(24f,
        Line("M4 7h11M4 12h11M4 17h6M17 17V8l3 1M17 17a2 2 0 1 1-2-2 2 2 0 0 1 2 2z", 0f, 1.8f, false),
    )
    val sound by sign(24f,
        Line("M4 10v4h3l4 3.500v-11L7 10zM15 9.500a4 4 0 0 1 0 5M17.500 7a7.500 7.500 0 0 1 0 10", 0f, 1.8f, false),
    )
    val moon by sign(24f,
        Line("M19 14.500A7.800 7.800 0 0 1 9.500 5a7.800 7.800 0 1 0 9.500 9.500z", 0f, 1.8f, false),
    )
    val more by sign(24f,
        Line("M4.3 12.0a1.7 1.7 0 1 0 3.4 0a1.7 1.7 0 1 0 -3.4 0z", 1f, 0f, false),
        Line("M10.3 12.0a1.7 1.7 0 1 0 3.4 0a1.7 1.7 0 1 0 -3.4 0z", 1f, 0f, false),
        Line("M16.3 12.0a1.7 1.7 0 1 0 3.4 0a1.7 1.7 0 1 0 -3.4 0z", 1f, 0f, false),
    )
    val plus by sign(24f,
        Line("M12 5v14M5 12h14", 0f, 1.8f, false),
    )
    val check by sign(24f,
        Line("m5.500 12.500 4.300 4.200L18.500 8", 0f, 1.8f, false),
    )
    val close by sign(24f,
        Line("m7 7 10 10M17 7 7 17", 0f, 1.8f, false),
    )
    val left by sign(24f,
        Line("m14 6-6 6 6 6", 0f, 1.8f, false),
    )
    val right by sign(24f,
        Line("m10 6 6 6-6 6", 0f, 1.8f, false),
    )
    val trash by sign(24f,
        Line("M5 7h14M10 7V4.500h4V7M7 7l1 12.500h8L17 7M10.500 10.500v5.500M13.500 10.500v5.500", 0f, 1.8f, false),
    )
    val pen by sign(24f,
        Line("M5 19l1-4L15.500 5.500a2.100 2.100 0 0 1 3 3L9 18zM14 7l3 3", 0f, 1.8f, false),
    )
    val person by sign(24f,
        Line("M8.5 8.5a3.5 3.5 0 1 0 7.0 0a3.5 3.5 0 1 0 -7.0 0z", 0f, 1.8f, false),
        Line("M5 19.500a7 7 0 0 1 14 0", 0f, 1.8f, false),
    )
    val note by sign(24f,
        Line("M9 17V6l9-2v11", 0f, 1.8f, false),
        Line("M4.8 17.0a2.2 2.2 0 1 0 4.4 0a2.2 2.2 0 1 0 -4.4 0z", 0f, 1.8f, false),
        Line("M13.8 15.0a2.2 2.2 0 1 0 4.4 0a2.2 2.2 0 1 0 -4.4 0z", 0f, 1.8f, false),
    )
    val disc by sign(24f,
        Line("M4.0 12.0a8.0 8.0 0 1 0 16.0 0a8.0 8.0 0 1 0 -16.0 0z", 0f, 1.8f, false),
        Line("M9.8 12.0a2.2 2.2 0 1 0 4.4 0a2.2 2.2 0 1 0 -4.4 0z", 0f, 1.8f, false),
    )
    val after by sign(24f,
        Line("M4 6h16M4 11h9M4 16h9M16 12v7l5-3.500z", 0f, 1.8f, false),
    )
    val link by sign(24f,
        Line("M10 14a3.500 3.500 0 0 0 5 0l3-3a3.500 3.500 0 0 0-5-5l-1 1M14 10a3.500 3.500 0 0 0-5 0l-3 3a3.500 3.500 0 0 0 5 5l1-1", 0f, 1.8f, false),
    )
    val done1 by sign(24f,
        Line("M2.4000000000000004 12a9.6 9.6 0 1 0 19.2 0a9.6 9.6 0 1 0 -19.2 0zM6.82 12.88L10.93 16.99L17.21 10.14L15.59 8.66L10.87 13.81L8.38 11.32z", 1f, 0f, true),
    )
    val speed by sign(24f,
        Line("M5 17a8.500 8.500 0 1 1 14 0M12 13.500l3.500-4.500", 0f, 1.8f, false),
        Line("M10.8 13.7a1.2 1.2 0 1 0 2.4 0a1.2 1.2 0 1 0 -2.4 0z", 0f, 1.8f, false),
    )
    val stats by sign(24f,
        Line("M5 19V11M10 19V5M15 19v-6M20 19V8", 0f, 1.8f, false),
    )
    val folder by sign(24f,
        Line("M4 8a2 2 0 0 1 2-2h3.600l2 2.200H18a2 2 0 0 1 2 2V16a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2z", 0f, 1.8f, false),
    )
    val globe by sign(24f,
        Line("M4.0 12.0a8.0 8.0 0 1 0 16.0 0a8.0 8.0 0 1 0 -16.0 0z", 0f, 1.8f, false),
        Line("M4 12h16M12 4c2.500 2.300 3.500 5 3.500 8s-1 5.700-3.500 8c-2.500-2.300-3.500-5-3.500-8s1-5.700 3.500-8z", 0f, 1.8f, false),
    )
    val phone by sign(24f,
        Line("M9.5 3.0h5.0a2.5 2.5 0 0 1 2.5 2.5v13.0a2.5 2.5 0 0 1 -2.5 2.5h-5.0a2.5 2.5 0 0 1 -2.5 -2.5v-13.0a2.5 2.5 0 0 1 2.5 -2.5z", 0f, 1.8f, false),
        Line("M11 17.800h2", 0f, 1.8f, false),
    )
    val tone by sign(24f,
        Line("M6 4.500v4M6 13.500v6M12 4.500v8.500M12 18v1.500M18 4.500v2M18 11.500v8", 0f, 1.8f, false),
        Line("M3.8 11.0a2.2 2.2 0 1 0 4.4 0a2.2 2.2 0 1 0 -4.4 0z", 0f, 1.8f, false),
        Line("M9.8 15.5a2.2 2.2 0 1 0 4.4 0a2.2 2.2 0 1 0 -4.4 0z", 0f, 1.8f, false),
        Line("M15.8 9.0a2.2 2.2 0 1 0 4.4 0a2.2 2.2 0 1 0 -4.4 0z", 0f, 1.8f, false),
    )
    val wave by sign(24f,
        Line("M4 10v4M8 7v10M12 4v16M16 7v10M20 10v4", 0f, 1.8f, false),
    )
    val turn by sign(24f,
        Line("M19.500 5v4.500H15M19 9.500A7.500 7.500 0 1 0 19.500 13", 0f, 1.8f, false),
    )
    val film by sign(24f,
        Line("M4 8a2 2 0 0 1 2-2h7a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2zM16.500 10.500 21 7.500v9l-4.500-3z", 1f, 0f, false),
    )
    val mic by sign(24f,
        Line("M12.0 4.0h0.0a2.8 2.8 0 0 1 2.8 2.8v4.4a2.8 2.8 0 0 1 -2.8 2.8h-0.0a2.8 2.8 0 0 1 -2.8 -2.8v-4.4a2.8 2.8 0 0 1 2.8 -2.8z", 0f, 1.8f, false),
        Line("M6 11.500a6 6 0 0 0 12 0M12 17.500V20.500", 0f, 1.8f, false),
    )
    val look by sign(24f,
        Line("M12 3.200a8.800 8.800 0 1 0 0 17.600c1.500 0 2.200-1.200 1.600-2.400-.8-1.600.2-3.100 1.900-3.100h2.100a3.200 3.200 0 0 0 3.200-3.300C20.700 7 16.900 3.200 12 3.200z", 0.2f, 1.7f, false),
        Line("M6.25 12.2a1.35 1.35 0 1 0 2.7 0a1.35 1.35 0 1 0 -2.7 0z", 1f, 0f, false),
        Line("M8.25 7.9a1.35 1.35 0 1 0 2.7 0a1.35 1.35 0 1 0 -2.7 0z", 1f, 0f, false),
        Line("M12.85 7.4a1.35 1.35 0 1 0 2.7 0a1.35 1.35 0 1 0 -2.7 0z", 1f, 0f, false),
        Line("M15.950000000000001 10.7a1.35 1.35 0 1 0 2.7 0a1.35 1.35 0 1 0 -2.7 0z", 1f, 0f, false),
    )
    val card by sign(24f,
        Line("M8.0 3.5h8.0a3.0 3.0 0 0 1 3.0 3.0v11.0a3.0 3.0 0 0 1 -3.0 3.0h-8.0a3.0 3.0 0 0 1 -3.0 -3.0v-11.0a3.0 3.0 0 0 1 3.0 -3.0z", 0f, 1.8f, false),
        Line("M8.500 15h7M8.500 17.500h4", 0f, 1.8f, false),
        Line("M9.4 9.0a2.6 2.6 0 1 0 5.2 0a2.6 2.6 0 1 0 -5.2 0z", 0f, 1.8f, false),
    )
    val grow by sign(24f,
        Line("M5 9.500V5h4.500M14.500 5H19v4.500M19 14.500V19h-4.500M9.500 19H5v-4.500", 0f, 1.8f, false),
    )
    val share by sign(24f,
        Line("M13.6 5.2 20.4 11.6 13.6 18", 0f, 1.8f, false),
        Line("M20 11.6h-7.4c-4.6 0-7.8 2.2-9 7", 0f, 1.8f, false),
    )
    val ear by sign(24f,
        Line("M12 4v9M9 6.500v4a3 3 0 0 0 6 0v-4a3 3 0 0 0-6 0zM6 11a6 6 0 0 0 12 0M12 17v3", 0f, 1.8f, false),
    )
    val files by sign(24f,
        Line("M4 9.600V7A2.700 2.700 0 0 1 6.700 4.300h2.200c.8 0 1.500.3 2 .9l.8.9c.4.500 1 .7 1.600.7h4A2.700 2.700 0 0 1 20 9.500v.1", 0f, 1.7f, false),
        Line("M5.300 9.700h13.400c1.500 0 2.600 1.300 2.300 2.800l-.9 4.900a2.900 2.900 0 0 1-2.900 2.400H6.800a2.900 2.900 0 0 1-2.900-2.400L3 12.500a2.400 2.400 0 0 1 2.300-2.800z", 0.2f, 1.7f, false),
    )
    val photo by sign(24f,
        Line("M7.0 5.0h10.0a3.0 3.0 0 0 1 3.0 3.0v8.0a3.0 3.0 0 0 1 -3.0 3.0h-10.0a3.0 3.0 0 0 1 -3.0 -3.0v-8.0a3.0 3.0 0 0 1 3.0 -3.0z", 0f, 1.8f, false),
        Line("m5 16.500 4.200-4.200 3.300 3.300 2.500-2.500 4.500 4.200", 0f, 1.8f, false),
        Line("M14.0 9.3a1.3 1.3 0 1 0 2.6 0a1.3 1.3 0 1 0 -2.6 0z", 0f, 1.8f, false),
    )
    val pin by sign(24f,
        Line("M8.800 4h6.400l-.8 5.400 3.100 3.200v1.900H6.500v-1.900l3.100-3.200z", 0.2f, 1.8f, false),
        Line("M12 14.500V20", 0f, 1.8f, false),
    )
    val sort by sign(24f,
        Line("M8 5v14M4.700 15.700 8 19l3.300-3.300M16 19V5M12.700 8.300 16 5l3.300 3.300", 0f, 1.8f, false),
    )
}
