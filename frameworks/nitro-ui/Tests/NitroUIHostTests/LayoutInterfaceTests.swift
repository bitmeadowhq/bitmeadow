import BitmeadowGeometry
import BitmeadowUI
import JavaScriptExecution
import NitroUIHost
import Testing
import UITestSupport

/// One runtime of the main actor with the layout interface, and the views
/// its scripts name.
@MainActor
private final class Host {
    let runtime = JavaScriptRuntime(classes: JavaScriptClasses(), driver: .init(now: { 0 }))
    let layout: LayoutInterface

    init() throws {
        layout = try LayoutInterface(runtime: runtime)
        try run("globalThis.L = nitroLayout; globalThis.nodes = {}")
    }

    /// Creates a view scripts know as `nodes[name]`.
    @discardableResult
    func view(_ name: String) throws -> View {
        let view = View()
        try bind(name, handle: layout.handle(for: view))
        return view
    }

    /// Names a handle `nodes[name]`, whatever issued it.
    func bind(_ name: String, handle: Double) throws {
        try run("nodes.\(name) = L.NLNodeFromHandle(\(UInt(handle)))")
    }

    @discardableResult
    func run(_ script: String) throws -> String {
        try runtime.evaluate(script, sourceURL: "layout.js")
    }
}

/// NitroUI's layout interface over BitmeadowUI views, from JavaScript.
@MainActor
@Suite(.uiContext)
struct LayoutInterfaceTests {
    @Test
    func aScriptLaysOutTheViewsItNames() throws {
        let host = try Host()
        let root = try host.view("root")
        let fixed = try host.view("fixed")
        let growing = try host.view("growing")
        try host.run(
            """
            L.NLSetFlexDirection(nodes.root, L.NLRow)
            L.NLSetPadding(nodes.root, L.NLLeft, 10, L.NLPoint)
            L.NLSetColumnGap(nodes.root, 5, L.NLPoint)
            L.NLAppendChild(nodes.root, nodes.fixed)
            L.NLAppendChild(nodes.root, nodes.growing)
            L.NLSetWidth(nodes.fixed, 40, L.NLPoint)
            L.NLSetHeight(nodes.fixed, 50, L.NLPercent)
            L.NLSetAlignSelf(nodes.fixed, L.NLAlignEnd)
            L.NLSetFlexGrow(nodes.growing, 1)
            L.NLSolve(nodes.root, 200, 100)
            L.NLApplyLayout(nodes.root)
            """)
        #expect(root.frame.size == Size(width: 200, height: 100))
        #expect(fixed.frame == Rect(x: 10, y: 50, width: 40, height: 50))
        // A new node stretches its children, and the growing one takes the rest.
        #expect(growing.frame == Rect(x: 55, y: 0, width: 145, height: 100))
        #expect(host.layout.rejections.isEmpty)

        try host.run("L.NLSetWidth(nodes.fixed, 60, L.NLPoint); L.NLSolve(nodes.root, 200, 100)")
        #expect(growing.frame == Rect(x: 75, y: 0, width: 125, height: 100))
    }

    @Test
    func aRootTakesItsContentsSizeOnAnAxisTheViewportLeavesOpen() throws {
        let host = try Host()
        let root = try host.view("root")
        let child = try host.view("child")
        try host.run(
            """
            L.NLAppendChild(nodes.root, nodes.child)
            L.NLSetWidth(nodes.child, 30, L.NLPoint)
            L.NLSetHeight(nodes.child, 20, L.NLPoint)
            L.NLSolve(nodes.root, NaN, NaN)
            """)
        #expect(root.frame.size == Size(width: 30, height: 20))

        try host.run("L.NLSolve(nodes.root, 80, NaN)")
        #expect(root.frame.size == Size(width: 80, height: 20))
        // The child keeps the width it asked for.
        #expect(child.frame == Rect(x: 0, y: 0, width: 30, height: 20))
    }

    @Test
    func aScriptEditsAndReadsTheTree() throws {
        let host = try Host()
        let root = try host.view("root")
        let first = try host.view("first")
        let second = try host.view("second")
        let third = try host.view("third")
        try host.run(
            """
            L.NLAppendChild(nodes.root, nodes.first)
            L.NLAppendChild(nodes.root, nodes.third)
            L.NLInsertBefore(nodes.root, nodes.second, nodes.third)
            """)
        #expect(root.subviews.map(\.id) == [first.id, second.id, third.id])
        let read = try host.run(
            """
            [L.NLChildCount(nodes.root), L.NLFirstChild(nodes.root) === nodes.first,
             L.NLNextSibling(nodes.first) === nodes.second, L.NLNextSibling(nodes.third) === L.NLNullNode(),
             L.NLParent(nodes.second) === nodes.root, L.NLParent(nodes.root) === L.NLNullNode()].join()
            """)
        #expect(read == "3,true,true,true,true,true")

        // Appending a child its parent holds moves it to the end, and
        // inserting one moves it before the reference.
        try host.run("L.NLAppendChild(nodes.root, nodes.first)")
        #expect(root.subviews.map(\.id) == [second.id, third.id, first.id])
        try host.run("L.NLInsertBefore(nodes.root, nodes.first, nodes.third)")
        #expect(root.subviews.map(\.id) == [second.id, first.id, third.id])

        // A reference the parent does not hold inserts nothing.
        let elsewhere = try host.view("elsewhere")
        try host.run("L.NLInsertBefore(nodes.root, nodes.third, nodes.elsewhere)")
        #expect(root.subviews.map(\.id) == [second.id, first.id, third.id])
        #expect(elsewhere.superview == nil)

        try host.run(
            "L.NLRemoveChild(nodes.root, nodes.first); L.NLRemoveChild(nodes.second, nodes.third)")
        #expect(root.subviews.map(\.id) == [second.id, third.id])
        #expect(first.superview == nil)
        #expect(host.layout.rejections.isEmpty)
    }

    @Test
    func aChildMovesBetweenParents() throws {
        let host = try Host()
        let one = try host.view("one")
        let other = try host.view("other")
        let child = try host.view("child")
        try host.run(
            "L.NLAppendChild(nodes.one, nodes.child); L.NLAppendChild(nodes.other, nodes.child)")
        #expect(one.subviews.isEmpty)
        #expect(other.subviews.map(\.id) == [child.id])
    }

    @Test
    func stylePropertiesTranslate() throws {
        let host = try Host()
        let view = try host.view("view")
        // A new node is a column that stretches its children and keeps its size.
        #expect(view.layoutStyle.flow == .column && view.layoutStyle.alignItems == .stretch)
        #expect(view.layoutStyle.shrink == 0)
        try host.run(
            """
            globalThis.n = nodes.view
            L.NLSetWidth(n, 25, L.NLPercent); L.NLSetHeight(n, 12, L.NLPoint)
            L.NLSetMinWidth(n, 4, L.NLPoint); L.NLSetMaxWidth(n, 80, L.NLPercent)
            L.NLSetMinHeight(n, 10, L.NLPercent); L.NLSetMaxHeight(n, 90, L.NLPoint)
            L.NLSetAspectRatio(n, 1.5)
            L.NLSetFlexGrow(n, 2); L.NLSetFlexShrink(n, 3); L.NLSetFlexBasis(n, 7)
            L.NLSetFlexDirection(n, L.NLRowReverse); L.NLSetFlexWrap(n, L.NLWrapReverse)
            L.NLSetRowGap(n, 6, L.NLPoint); L.NLSetColumnGap(n, 8, L.NLPoint)
            L.NLSetJustifyContent(n, L.NLJustifySpaceEvenly)
            L.NLSetAlignItems(n, L.NLAlignCenter); L.NLSetAlignSelf(n, L.NLAlignBaseline)
            L.NLSetPositionType(n, L.NLAbsolute)
            L.NLSetInset(n, L.NLLeft, 1, L.NLPoint); L.NLSetInset(n, L.NLBottom, 50, L.NLPercent)
            L.NLSetMargin(n, L.NLTop, 2, L.NLPoint); L.NLSetMargin(n, L.NLRight, 3, L.NLPoint)
            L.NLSetPadding(n, L.NLBottom, 4, L.NLPoint); L.NLSetBorder(n, L.NLLeft, 5)
            L.NLSetOverflow(n, L.NLOverflowScroll); L.NLSetHidden(n, true)
            """)
        var style = view.layoutStyle
        #expect(style.width == .percent(0.25) && style.height == .points(12))
        #expect(style.minWidth == .points(4) && style.maxWidth == .percent(0.8))
        #expect(style.minHeight == .percent(0.1) && style.maxHeight == .points(90))
        #expect(style.aspectRatio == 1.5)
        #expect(style.grow == 2 && style.shrink == 3 && style.basis == .points(7))
        #expect(style.flow == .row && style.reverse && style.wrap == .wrapReverse)
        #expect(style.rowGap == 6 && style.columnGap == 8)
        #expect(style.justifyContent == .spaceEvenly)
        #expect(style.alignItems == .center && style.alignSelf == .firstBaseline)
        #expect(style.position == .absolute)
        #expect(
            style.offsets == LayoutOffsets(bottom: .percent(0.5), left: .points(1)))
        #expect(style.margin == LayoutInsets(top: 2, right: 3))
        #expect(style.padding == LayoutInsets(bottom: 4) && style.border == LayoutInsets(left: 5))
        #expect(style.overflow == .scroll && style.visibility == .excluded)

        // NaN leaves a dimension, a limit, an offset and a ratio unset, and
        // an automatic alignment defers to the parent.
        try host.run(
            """
            L.NLSetWidth(n, NaN, L.NLPoint); L.NLSetMaxWidth(n, NaN, L.NLPoint)
            L.NLSetAspectRatio(n, NaN); L.NLSetFlexBasis(n, NaN)
            L.NLSetInset(n, L.NLLeft, NaN, L.NLPoint)
            L.NLSetAlignSelf(n, L.NLAlignAuto); L.NLSetAlignItems(n, L.NLAlignAuto)
            L.NLSetFlexDirection(n, L.NLColumn); L.NLSetHidden(n, false)
            """)
        style = view.layoutStyle
        #expect(style.width == .auto && style.maxWidth == .auto && style.aspectRatio == nil)
        #expect(style.basis == .auto && style.offsets.left == .auto)
        #expect(style.alignSelf == nil && style.alignItems == .stretch)
        #expect(style.flow == .column && !style.reverse && style.visibility == .visible)

        // A percent gap replaces the points, and points replace it.
        #expect(style.rowGapFraction == nil && style.columnGapFraction == nil)
        try host.run("L.NLSetRowGap(n, 25, L.NLPercent); L.NLSetColumnGap(n, 50, L.NLPercent)")
        style = view.layoutStyle
        #expect(style.rowGapFraction == 0.25 && style.columnGapFraction == 0.5)
        #expect(style.rowGap == 0 && style.columnGap == 0)
        try host.run("L.NLSetRowGap(n, 3, L.NLPoint)")
        style = view.layoutStyle
        #expect(style.rowGapFraction == nil && style.rowGap == 3)
        #expect(style.columnGapFraction == 0.5)

        // So it is for an edge's padding.
        #expect(style.paddingFractions == LayoutPaddingFractions())
        try host.run("L.NLSetPadding(n, L.NLLeft, 10, L.NLPercent)")
        style = view.layoutStyle
        #expect(style.paddingFractions.left == 0.1 && style.paddingFractions.top == nil)
        #expect(style.padding == LayoutInsets(bottom: 4))
        try host.run("L.NLSetPadding(n, L.NLLeft, 2, L.NLPoint)")
        style = view.layoutStyle
        #expect(style.paddingFractions == LayoutPaddingFractions())
        #expect(style.padding == LayoutInsets(bottom: 4, left: 2))
        #expect(host.layout.rejections.isEmpty)
    }

    @Test
    func aPercentPaddingFollowsTheContainingWidth() throws {
        let host = try Host()
        let root = try host.view("root")
        let box = try host.view("box")
        let child = try host.view("child")
        try host.run(
            """
            L.NLAppendChild(nodes.root, nodes.box)
            L.NLAppendChild(nodes.box, nodes.child)
            L.NLSetAlignItems(nodes.root, L.NLAlignStart)
            L.NLSetPadding(nodes.box, L.NLLeft, 10, L.NLPercent)
            L.NLSetPadding(nodes.box, L.NLTop, 5, L.NLPercent)
            L.NLSetWidth(nodes.child, 20, L.NLPoint)
            L.NLSetHeight(nodes.child, 10, L.NLPoint)
            L.NLSolve(nodes.root, 200, 100)
            """)
        #expect(root.frame.size == Size(width: 200, height: 100))
        #expect(box.frame == Rect(x: 0, y: 0, width: 40, height: 20))
        #expect(child.frame == Rect(x: 20, y: 10, width: 20, height: 10))

        try host.run("L.NLSolve(nodes.root, 100, 100)")
        #expect(box.frame == Rect(x: 0, y: 0, width: 30, height: 15))
        #expect(child.frame == Rect(x: 10, y: 5, width: 20, height: 10))
        #expect(host.layout.rejections.isEmpty)
    }

    @Test
    func marginsAreLengthsOrSharesOfFreeSpace() throws {
        let host = try Host()
        let root = try host.view("root")
        let pulled = try host.view("pulled")
        let pushed = try host.view("pushed")
        try host.run(
            """
            L.NLSetFlexDirection(nodes.root, L.NLRow)
            L.NLSetAlignItems(nodes.root, L.NLAlignStart)
            for (const node of [nodes.pulled, nodes.pushed]) {
              L.NLAppendChild(nodes.root, node)
              L.NLSetWidth(node, 20, L.NLPoint)
              L.NLSetHeight(node, 10, L.NLPoint)
            }
            L.NLSetMargin(nodes.pulled, L.NLLeft, -5, L.NLPoint)
            L.NLSetMargin(nodes.pushed, L.NLLeft, NaN, L.NLPoint)
            L.NLSetMargin(nodes.pushed, L.NLTop, NaN, L.NLPoint)
            L.NLSetMargin(nodes.pushed, L.NLBottom, NaN, L.NLPoint)
            L.NLSolve(nodes.root, 100, 40)
            """)
        #expect(root.frame.size == Size(width: 100, height: 40))
        #expect(pulled.frame == Rect(x: -5, y: 0, width: 20, height: 10))
        #expect(pushed.frame == Rect(x: 80, y: 15, width: 20, height: 10))

        try host.run(
            "L.NLSetMargin(nodes.pushed, L.NLLeft, 3, L.NLPoint); L.NLSolve(nodes.root, 100, 40)")
        #expect(pushed.frame == Rect(x: 18, y: 15, width: 20, height: 10))

        // A percentage is of the container's width.
        try host.run(
            "L.NLSetMargin(nodes.pushed, L.NLLeft, 10, L.NLPercent); L.NLSolve(nodes.root, 100, 40)"
        )
        #expect(pushed.frame == Rect(x: 25, y: 15, width: 20, height: 10))
        try host.run("L.NLSolve(nodes.root, 200, 40)")
        #expect(pushed.frame == Rect(x: 35, y: 15, width: 20, height: 10))
    }

    @Test
    func aDetachedViewsNodeIsRefused() throws {
        let host = try Host()
        let root = try host.view("root")
        let view = try host.view("view")
        host.layout.detach(view)
        let style = view.layoutStyle
        try host.run(
            """
            L.NLSetWidth(nodes.view, 40, L.NLPoint)
            L.NLAppendChild(nodes.root, nodes.view)
            """)
        #expect(view.layoutStyle == style && root.subviews.isEmpty)
        #expect(host.layout.rejections == [.retired: 2])
        // No function gives a refused node back.
        #expect(try host.run("L.NLParent(nodes.view) === L.NLNullNode()") == "true")
    }

    @Test
    func aNodeDoesNotReachTheViewThatTookItsPlace() throws {
        let host = try Host()
        let first = try host.view("first")
        let old = host.layout.handle(for: first)
        host.layout.detach(first)
        // The table gives the vacant entry to the next view, under a later
        // generation.
        let second = View()
        let new = host.layout.handle(for: second)
        #expect(new != old)
        let style = second.layoutStyle
        try host.run("L.NLSetWidth(nodes.first, 40, L.NLPoint)")
        #expect(second.layoutStyle == style && first.layoutStyle.width == .auto)
        #expect(host.layout.rejections == [.retired: 1])
        #expect(try host.run("L.NLNodeFromHandle(\(UInt(old))) === L.NLNullNode()") == "true")
    }

    @Test
    func aReleasedViewsNodeIsRefused() throws {
        let host = try Host()
        try host.view("view")
        try host.run("L.NLSetWidth(nodes.view, 40, L.NLPoint)")
        #expect(host.layout.rejections == [.retired: 1])
    }

    @Test
    func anotherRuntimesNodeIsRefused() throws {
        let owner = try Host()
        let other = try Host()
        let view = try owner.view("view")
        let style = view.layoutStyle
        try other.bind("view", handle: owner.layout.handle(for: view))
        try other.view("root")
        try other.run(
            """
            L.NLSetWidth(\(UInt(owner.layout.handle(for: view))) * 5e-324, 40, L.NLPoint)
            L.NLSetWidth(nodes.view, 40, L.NLPoint)
            L.NLAppendChild(nodes.root, nodes.view)
            """)
        #expect(view.layoutStyle == style && view.superview == nil)
        #expect(other.layout.rejections[.foreign] != nil && owner.layout.rejections.isEmpty)
        // The owner still reaches it.
        try owner.run("L.NLSetWidth(nodes.view, 40, L.NLPoint)")
        #expect(view.layoutStyle.width == .points(40))
    }

    @Test
    func aReplacedRuntimesNodesAreRefused() throws {
        let replaced = try Host()
        let view = try replaced.view("view")
        let handle = replaced.layout.handle(for: view)
        let style = view.layoutStyle
        replaced.layout.invalidate()

        // Neither the runtime that held the node nor the one after it
        // reaches the view.
        try replaced.run("L.NLSetWidth(nodes.view, 40, L.NLPoint)")
        let replacement = try Host()
        try replacement.bind("view", handle: handle)
        #expect(view.layoutStyle == style)
        #expect(replacement.layout.rejections == [.retired: 1])

        // The view takes a node of the new runtime.
        try replacement.bind("view", handle: replacement.layout.handle(for: view))
        try replacement.run("L.NLSetWidth(nodes.view, 40, L.NLPoint)")
        #expect(view.layoutStyle.width == .points(40))
    }

    @Test
    func aNumberNoNodeHasIsRefused() throws {
        let host = try Host()
        try host.view("view")
        let read = try host.run(
            """
            [L.NLNodeFromHandle(0.5), L.NLNodeFromHandle(-1), L.NLNodeFromHandle(2 ** 52),
             L.NLNodeFromHandle(7), L.NLNodeFromHandle(NaN)].every(node => node === L.NLNullNode())
            """)
        #expect(read == "true")
        #expect(host.layout.rejections == [.unknown: 5])
        // The null node is no error.
        try host.run("L.NLSetWidth(L.NLNullNode(), 40, L.NLPoint); L.NLNodeFromHandle(0)")
        #expect(host.layout.rejections == [.unknown: 5])
    }

    @Test
    func aRuntimeTakesOneInterface() throws {
        let host = try Host()
        #expect(throws: JavaScriptError.self) { try LayoutInterface(runtime: host.runtime) }
        // The first still serves.
        let view = try host.view("view")
        try host.run("L.NLSetWidth(nodes.view, 40, L.NLPoint)")
        #expect(view.layoutStyle.width == .points(40))
    }
}
