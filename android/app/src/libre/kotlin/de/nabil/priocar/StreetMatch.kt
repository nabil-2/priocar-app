package de.nabil.priocar

import java.util.PriorityQueue
import kotlin.math.*

/** A local, directed graph built from the road strokes already on this map.
 * A match is for presentation only. It never replaces a fix for routing,
 * elapsed times, the driver's position history or camera warnings. */
internal class StreetMatch {
    data class Street(val points: List<RoadPoint>, val direction: Int = 0, val level: Int = 0)
    data class Fix(val point: RoadPoint, val heading: Double?, val mps: Double,
                   val accuracy: Double, val time: Long)
    data class Estimate(val point: RoadPoint, val confidence: Double, val level: Int)

    private data class Node(val point: RoadPoint, val level: Int)
    private data class Edge(val a: Node, val b: Node, val length: Double)
    private data class Candidate(val edge: Edge, val point: RoadPoint, val distance: Double,
                                 val fraction: Double, val likelihood: Double)
    private data class State(val candidate: Candidate?, val best: Double, val mass: Double)
    private data class Step(val node: Node, val distance: Double)
    private var last: Fix? = null
    private var history: List<State> = emptyList()
    private var since = 0L
    private data class Prior(val fix: Fix?, val states: List<State>, val since: Long)
    private var beforeFix: Prior? = null

    private class Metric(val centre: RoadPoint) {
        private val north = 111319.49079327358
        private val east = north * cos(Math.toRadians(centre.lat))
        fun x(p: RoadPoint) = Math.IEEEremainder(p.lon - centre.lon,360.0) * east
        fun y(p: RoadPoint) = (p.lat - centre.lat) * north
        fun distance(p: RoadPoint, q: RoadPoint) = hypot(x(p)-x(q),y(p)-y(q))
        fun point(x: Double, y: Double): RoadPoint {
            val lon = centre.lon + x/east
            return RoadPoint(centre.lat + y/north, Math.IEEEremainder(lon,360.0))
        }
    }

    private fun paths(start: Candidate, graph: Map<Node,List<Edge>>, limit: Double): Map<Node,Double> {
        val queue = PriorityQueue<Step>(compareBy { it.distance })
        val reached = HashMap<Node,Double>()
        queue.add(Step(start.edge.b, (1 - start.fraction) * start.edge.length))
        while (queue.isNotEmpty()) {
            val step = queue.poll() ?: break
            if (step.distance > limit) break
            if (reached.putIfAbsent(step.node, step.distance) != null) continue
            for (edge in graph[step.node].orEmpty()) {
                if (edge.b !in reached) queue.add(Step(edge.b, step.distance + edge.length))
            }
        }
        return reached
    }

    fun clear() { last = null; history = emptyList(); beforeFix = null }

    fun update(fix: Fix, roads: List<Street>): Estimate? {
        val p = fix.point
        if (p.lat !in -85.0..85.0 || p.lon !in -180.0..180.0 || fix.accuracy !in .1..30.0 ||
            fix.mps !in 0.0..90.0 || (fix.heading != null && fix.heading !in 0.0..360.0)) {
            clear()
            return null
        }
        val metric = Metric(p)
        // A speed/course correction at an unchanged point replaces the last
        // observation. UI-only packets must not accumulate extra confidence.
        if (p == last?.point) beforeFix?.let {
            last = it.fix
            history = it.states
            since = it.since
        }
        val old = last
        val dt = if (old == null) 0.0 else (fix.time - old.time) / 1000.0
        if (old == null || dt !in .01..6.0 || fix.time - since > 20_000 ||
            metric.distance(p,old.point) > (old.mps + fix.mps) * dt + old.accuracy + fix.accuracy + 18) {
            clear()
            since = fix.time
        }
        beforeFix = Prior(last,history,since)
        // Android gives a 68% horizontal radius. Project an isotropic
        // Gaussian onto the road normal, also allowing 1 m of map error.
        val sigma2 = 1.0 + fix.accuracy.pow(2) / (-2 * ln(.32))
        val reach = min(24.0, max(7.0, 3 * sqrt(sigma2)))
        val course = Math.toRadians(fix.heading ?: 0.0)
        val kappa = if (fix.heading == null) 0.0 else ((fix.mps - 1.2) * 1.2).coerceIn(0.0, 8.0)
        val arcs = LinkedHashMap<Pair<Node,Node>,Edge>()
        val graph = HashMap<Node,MutableList<Edge>>()
        val nearby = ArrayList<Candidate>()
        fun connect(a: Node, b: Node, previous: RoadPoint?, next: RoadPoint?) {
            if (arcs.containsKey(a to b)) return
            val x = metric.x(a.point)
            val y = metric.y(a.point)
            val dx = metric.x(b.point)-x
            val dy = metric.y(b.point)-y
            val length = hypot(dx,dy)
            if (length !in .03..2000.0) return
            val edge = Edge(a,b,length)
            arcs[a to b] = edge
            graph.getOrPut(a) { ArrayList() }.add(edge)
            val u = -(x*dx + y*dy) / (length*length)
            // A vertex that is closer along the adjoining segment is not
            // another local minimum on this road. Retain the graph edge,
            // but don't split probability between a foot and every nearby
            // tessellation vertex (the number of which varies with zoom).
            fun closer(origin: RoadPoint, adjacent: RoadPoint): Boolean {
                val ox = metric.x(origin)
                val oy = metric.y(origin)
                return ox * (metric.x(adjacent)-ox) + oy * (metric.y(adjacent)-oy) < -1e-6
            }
            if (u < 0 && previous != null && closer(a.point,previous) ||
                u > 1 && next != null && closer(b.point,next)) return
            val t = u.coerceIn(0.0,1.0)
            val qx = x+t*dx
            val qy = y+t*dy
            val d = hypot(qx,qy)
            if (d > reach) return
            val alignment = (dx*sin(course)+dy*cos(course)) / length
            // A bounded outlier component prevents an isolated bad sample
            // from permanently ruling out the road before the next fix.
            val spatial = ln(.985 * exp(-.5*d*d/sigma2) + .015/ (1.0+d*d/25.0))
            nearby.add(Candidate(edge,metric.point(qx,qy),d,t,spatial+kappa*(alignment-1)))
        }
        for (road in roads) {
            for (i in 1 until road.points.size) {
                val a = Node(road.points[i-1],road.level)
                val b = Node(road.points[i],road.level)
                val previous = road.points.getOrNull(i-2)
                val next = road.points.getOrNull(i+1)
                if (road.direction >= 0) connect(a,b,previous,next)
                if (road.direction <= 0) connect(b,a,next,previous)
            }
        }

        // Include an explicit off-network state. A change to a disconnected
        // road or a different deck must pass through it, never teleport.
        val options = nearby.sortedByDescending { it.likelihood }.take(12) + listOf(null)
        val motion = (fix.mps + (old?.mps ?: fix.mps)) * dt / 2
        val scale = max(3.0, sqrt(sigma2) + .16*motion)
        val from = history.associateWith { s -> s.candidate?.let { paths(it,graph,motion + 6*scale) } }
        fun transition(s: State, b: Candidate?): Double {
            val a = s.candidate ?: return if (b == null) 0.0 else -1.6
            b ?: return -2.2
            val delta = b.fraction - a.fraction
            val length = if (a.edge.a == b.edge.a && a.edge.b == b.edge.b &&
                (delta >= 0.0 || -delta*a.edge.length < 2*sqrt(sigma2))) {
                max(0.0, delta*a.edge.length)
            } else {
                val prefix = from[s]?.get(b.edge.a) ?: return Double.NEGATIVE_INFINITY
                prefix + b.edge.length*b.fraction
            }
            return -abs(length-motion) / scale
        }
        val states = options.map { b ->
            val measurement = b?.likelihood ?: -2.6
            var best = Double.NEGATIVE_INFINITY
            var sum = 0.0
            for (s in history) {
                val log = transition(s,b)
                best = max(best,s.best + log)
                sum += s.mass * exp(log)
            }
            if (history.isEmpty()) { best = 0.0; sum = 1.0 }
            State(b,best+measurement,sum*exp(measurement))
        }
        val winner = states.maxBy { it.best }
        val total = states.sumOf { it.mass }
        if (!total.isFinite() || total <= 0) { clear(); return null }
        history = states.map { it.copy(best = it.best-winner.best, mass = it.mass/total) }
        last = fix
        val choice = winner.candidate ?: return null
        val confidence = history.sumOf { state ->
            val c = state.candidate
            if (c != null && c.edge.a.level == choice.edge.a.level &&
                metric.distance(c.point,choice.point) < 1.2) state.mass else 0.0
        }
        // More hesitant when parked. Do not shift a house, driveway or
        // courtyard onto an adjacent street based on proximity alone.
        val maximum = if (fix.mps < 1.2) 2.2 else min(7.0, max(2.5,fix.accuracy))
        if (choice.distance > maximum || confidence < .75) return null
        return Estimate(choice.point,confidence,choice.edge.a.level)
    }
}
