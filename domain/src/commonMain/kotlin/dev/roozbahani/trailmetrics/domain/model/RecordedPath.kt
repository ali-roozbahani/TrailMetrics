package dev.roozbahani.trailmetrics.domain.model

private const val BITS = 5
private const val WIDTH = 1 shl BITS
private const val MASK = WIDTH - 1

/**
 * The points of a recorded path as an immutable list to which [plus] adds one point without copying the points before
 * it (`tm-robustness` P4): a tree of 32-wide arrays (a persistent vector), where a new point copies at most the last
 * 32-point leaf and one array per tree level. A list that held a point keeps it: no array is changed once a list that
 * reads it exists, so a list is safe to read on any thread. Equality and hash are a list's.
 */
internal class RecordedPath private constructor(
    override val size: Int,
    private val shift: Int,
    private val root: Array<Any?>,
    private val tail: Array<Any?>
) : AbstractList<Coordinates>() {

    private val tailOffset: Int
        get() = size - tail.size

    override fun get(index: Int): Coordinates {
        if (index !in 0 until size) throw IndexOutOfBoundsException("index $index, size $size")
        return leafFor(index)[index and MASK] as Coordinates
    }

    /** This list with [point] added at its end; this list is not changed. */
    fun plus(point: Coordinates): RecordedPath {
        if (tail.size < WIDTH) {
            val newTail = tail.copyOf(tail.size + 1)
            newTail[tail.size] = point
            return RecordedPath(size + 1, shift, root, newTail)
        }
        // The tail is full: it becomes a leaf of the tree, and the new point begins a new tail.
        val rootIsFull = (size ushr BITS) > (1 shl shift)
        return if (rootIsFull) {
            val newRoot = arrayOfNulls<Any>(WIDTH)
            newRoot[0] = Node(root)
            newRoot[1] = Node(newPath(shift, tail))
            RecordedPath(size + 1, shift + BITS, newRoot, arrayOf<Any?>(point))
        } else {
            RecordedPath(size + 1, shift, pushTail(shift, root, tail), arrayOf<Any?>(point))
        }
    }

    private fun leafFor(index: Int): Array<Any?> {
        if (index >= tailOffset) return tail
        var node = root
        var level = shift
        while (level > 0) {
            node = (node[(index ushr level) and MASK] as Node).children
            level -= BITS
        }
        return node
    }

    private fun pushTail(level: Int, parent: Array<Any?>, leaf: Array<Any?>): Array<Any?> {
        val childIndex = ((size - 1) ushr level) and MASK
        val copy = parent.copyOf()
        copy[childIndex] = if (level == BITS) {
            Node(leaf)
        } else {
            val child = parent[childIndex] as? Node
            Node(if (child != null) pushTail(level - BITS, child.children, leaf) else newPath(level - BITS, leaf))
        }
        return copy
    }

    private fun newPath(level: Int, leaf: Array<Any?>): Array<Any?> {
        if (level == 0) return leaf
        val node = arrayOfNulls<Any>(WIDTH)
        node[0] = Node(newPath(level - BITS, leaf))
        return node
    }

    /** An inner node's slot: the leaf or node array below it. */
    private class Node(val children: Array<Any?>)

    companion object {
        private val EMPTY = RecordedPath(0, BITS, arrayOfNulls<Any>(WIDTH), arrayOfNulls<Any>(0))

        /** [points] as a [RecordedPath]: the list itself when it is one, else its points copied once. */
        fun of(points: List<Coordinates>): RecordedPath =
            points as? RecordedPath ?: points.fold(EMPTY) { path, point -> path.plus(point) }
    }
}
