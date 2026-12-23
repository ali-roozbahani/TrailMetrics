package dev.roozbahani.trailmetrics.uitest

import kotlinx.cinterop.ExperimentalForeignApi
import platform.CoreGraphics.CGLineCap
import platform.CoreGraphics.CGLineJoin
import platform.CoreGraphics.CGPointMake
import platform.CoreGraphics.CGRectMake
import platform.CoreGraphics.CGSizeMake
import platform.Foundation.NSData
import platform.UIKit.UIBezierPath
import platform.UIKit.UIColor
import platform.UIKit.UIGraphicsImageRenderer
import platform.UIKit.UIGraphicsImageRendererFormat

/**
 * A drawn stand-in for the map image Tracking stores: portrait and 600 pixels wide, as `scaledForStorage` leaves a
 * full-screen render, with a closed route around its centre, so a History card shows how it crops a real one.
 */
internal object UiTestMapImage {
    private const val WIDTH = 600.0
    private const val HEIGHT = 1304.0
    private const val ROAD_WIDTH = 20.0
    private const val ROUTE_WIDTH = 10.0

    private val ground = color(0.914, 0.922, 0.890)
    private val water = color(0.749, 0.851, 0.925)
    private val park = color(0.812, 0.910, 0.812)
    private val road = color(1.0, 1.0, 1.0)
    private val route = color(0.106, 0.427, 0.141)

    private val lake = listOf(400.0 to 380.0, 600.0 to 360.0, 600.0 to 560.0, 470.0 to 590.0)
    private val meadow = listOf(0.0 to 700.0, 170.0 to 660.0, 190.0 to 900.0, 0.0 to 940.0)
    private val roads = listOf(
        listOf(-10.0 to 560.0, 610.0 to 480.0),
        listOf(-10.0 to 800.0, 610.0 to 740.0),
        listOf(140.0 to -10.0, 190.0 to 1314.0),
        listOf(450.0 to -10.0, 410.0 to 1314.0)
    )
    private val loop = listOf(
        190.0 to 620.0, 300.0 to 560.0, 440.0 to 620.0, 420.0 to 710.0, 290.0 to 750.0, 180.0 to 700.0
    )

    @OptIn(ExperimentalForeignApi::class) // CGSizeMake and CGRectMake return C structs
    fun png(): NSData {
        val format = UIGraphicsImageRendererFormat().apply { scale = 1.0 }
        return UIGraphicsImageRenderer(size = CGSizeMake(WIDTH, HEIGHT), format = format).PNGDataWithActions {
            ground.setFill()
            UIBezierPath.bezierPathWithRect(CGRectMake(0.0, 0.0, WIDTH, HEIGHT)).fill()
            water.setFill()
            path(lake, isClosed = true).fill()
            park.setFill()
            path(meadow, isClosed = true).fill()
            road.setStroke()
            roads.forEach { path(it, isClosed = false).stroke(width = ROAD_WIDTH) }
            route.setStroke()
            path(loop, isClosed = true).stroke(width = ROUTE_WIDTH)
        }
    }

    private fun color(red: Double, green: Double, blue: Double) =
        UIColor(red = red, green = green, blue = blue, alpha = 1.0)

    private fun UIBezierPath.stroke(width: Double) {
        lineWidth = width
        lineCapStyle = CGLineCap.kCGLineCapRound
        lineJoinStyle = CGLineJoin.kCGLineJoinRound
        stroke()
    }

    @OptIn(ExperimentalForeignApi::class) // CGPointMake returns a C struct
    private fun path(points: List<Pair<Double, Double>>, isClosed: Boolean): UIBezierPath {
        val path = UIBezierPath()
        points.forEachIndexed { index, (x, y) ->
            val point = CGPointMake(x, y)
            if (index == 0) path.moveToPoint(point) else path.addLineToPoint(point)
        }
        if (isClosed) path.closePath()
        return path
    }
}
