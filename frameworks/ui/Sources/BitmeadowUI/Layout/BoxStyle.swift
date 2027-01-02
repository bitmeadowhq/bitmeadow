/// The authored values a view keeps. Few views set the uncommon fields, so
/// those share one allocation that exists only when some field differs
/// from its default.
struct AuthoredStyle {
    let width, height, basis: LayoutLength
    let grow, shrink: Double
    private let gap: Double
    private let rowGap, columnGap: Double?
    let flow: LayoutFlow
    let reverse: Bool
    let wrap: LayoutWrap
    let flexSizing: LayoutFlexSizing
    let justifyContent, alignContent: LayoutDistribution
    let alignItems, justifyItems: LayoutAlignment
    let alignSelf, justifySelf: LayoutAlignment?
    let position: LayoutPosition
    let visibility: LayoutVisibility
    let overflow: LayoutOverflow
    fileprivate let uncommon: Uncommon?

    static let initial = AuthoredStyle(.viewDefault)

    fileprivate final class Uncommon: Sendable {
        let horizontalPriorities, verticalPriorities: LayoutPriorities
        let minWidth, maxWidth, minHeight, maxHeight: LayoutDistance
        let aspectRatio: Double?
        let margins: LayoutMargins
        let rowGapFraction, columnGapFraction: Double?
        let border, padding: LayoutInsets
        let paddingFractions: LayoutPaddingFractions
        let offsets: LayoutOffsets
        let grid: LayoutGrid?
        let gridColumn, gridRow: LayoutPlacement

        init(_ style: borrowing LayoutStyle) {
            paddingFractions = style.paddingFractions
            rowGapFraction = style.rowGapFraction
            columnGapFraction = style.columnGapFraction
            horizontalPriorities = style.horizontalPriorities
            verticalPriorities = style.verticalPriorities
            minWidth = style.minWidth
            maxWidth = style.maxWidth
            minHeight = style.minHeight
            maxHeight = style.maxHeight
            aspectRatio = style.aspectRatio
            margins = style.margins
            border = style.border
            padding = style.padding
            offsets = style.offsets
            grid = style.grid
            gridColumn = style.gridColumn
            gridRow = style.gridRow
        }
    }

    init(_ style: borrowing LayoutStyle) {
        width = style.width
        height = style.height
        basis = style.basis
        grow = style.grow
        shrink = style.shrink
        gap = style.gap
        rowGap = style.rowGap
        columnGap = style.columnGap
        flow = style.flow
        reverse = style.reverse
        wrap = style.wrap
        flexSizing = style.flexSizing
        justifyContent = style.justifyContent
        alignContent = style.alignContent
        alignItems = style.alignItems
        justifyItems = style.justifyItems
        alignSelf = style.alignSelf
        justifySelf = style.justifySelf
        position = style.position
        visibility = style.visibility
        overflow = style.overflow
        let plain =
            style.horizontalPriorities == LayoutPriorities()
            && style.verticalPriorities == LayoutPriorities()
            && style.minWidth == .auto && style.maxWidth == .auto && style.minHeight == .auto
            && style.maxHeight == .auto && style.aspectRatio == nil
            && style.margins == LayoutMargins() && style.rowGapFraction == nil
            && style.columnGapFraction == nil && style.border == LayoutInsets()
            && style.paddingFractions == LayoutPaddingFractions()
            && style.padding == LayoutInsets() && style.offsets == LayoutOffsets()
            && style.grid == nil && style.gridColumn == LayoutPlacement()
            && style.gridRow == LayoutPlacement()
        uncommon = plain ? nil : Uncommon(style)
    }

    var grid: LayoutGrid? { uncommon?.grid }
    var horizontalGap: Gap {
        if let fraction = uncommon?.columnGapFraction {
            Gap(value: extent(fraction), fractional: true)
        } else {
            Gap(value: extent(columnGap ?? gap), fractional: false)
        }
    }
    var verticalGap: Gap {
        if let fraction = uncommon?.rowGapFraction {
            Gap(value: extent(fraction), fractional: true)
        } else {
            Gap(value: extent(rowGap ?? gap), fractional: false)
        }
    }

    var style: LayoutStyle {
        var value = LayoutStyle(flow: flow, width: width, height: height, gap: gap)
        value.rowGap = rowGap
        value.columnGap = columnGap
        value.basis = basis
        value.grow = grow
        value.shrink = shrink
        value.reverse = reverse
        value.wrap = wrap
        value.flexSizing = flexSizing
        value.justifyContent = justifyContent
        value.alignContent = alignContent
        value.alignItems = alignItems
        value.justifyItems = justifyItems
        value.alignSelf = alignSelf
        value.justifySelf = justifySelf
        value.position = position
        value.visibility = visibility
        value.overflow = overflow
        guard let uncommon else { return value }
        value.horizontalPriorities = uncommon.horizontalPriorities
        value.verticalPriorities = uncommon.verticalPriorities
        value.minWidth = uncommon.minWidth
        value.maxWidth = uncommon.maxWidth
        value.minHeight = uncommon.minHeight
        value.maxHeight = uncommon.maxHeight
        value.aspectRatio = uncommon.aspectRatio
        value.margins = uncommon.margins
        value.rowGapFraction = uncommon.rowGapFraction
        value.columnGapFraction = uncommon.columnGapFraction
        value.border = uncommon.border
        value.padding = uncommon.padding
        value.paddingFractions = uncommon.paddingFractions
        value.offsets = uncommon.offsets
        value.grid = uncommon.grid
        value.gridColumn = uncommon.gridColumn
        value.gridRow = uncommon.gridRow
        return value
    }
}

/// The space between a container's rows or its columns: a length, or a
/// fraction of the content box's size across them.
struct Gap: Equatable {
    fileprivate let value: Double
    fileprivate let fractional: Bool

    /// A fraction of a size that depends on the content is zero.
    @inline(always) func length(_ base: Double) -> Double {
        fractional ? (base.present ? coordinate(base * value) : 0) : value
    }
}

/// How a container arranges its items. A change reads every item again.
struct Arrangement: Equatable {
    fileprivate let rowGap, columnGap: Gap
    /// The gaps for a content box: `width` between columns and `height`
    /// between rows.
    @inline(always) func gaps(_ inner: Offer) -> Extent {
        Extent(
            width: columnGap.length(inner.width.definite),
            height: rowGap.length(inner.height.definite))
    }
    let row: Bool
    let reverse: Bool
    let wrap: LayoutWrap
    let sharing: LayoutFlexSizing
    let justifyContent, alignContent: LayoutDistribution
    let alignItems, justifyItems: LayoutAlignment
}

/// The fields layout reads for every node, stored in node order.
struct BoxStyle {
    let width, height, basis: LayoutLength
    let grow, shrink: Double
    let arrangement: Arrangement
    /// Index of this node's uncommon fields, or -1 while all are default.
    var rare: Int32 = -1
    let alignSelf, justifySelf: LayoutAlignment?
    let position: LayoutPosition
    let visibility: LayoutVisibility
    /// Whether what overflows this box counts as its parent's overflow.
    let propagatesOverflow: Bool

    init(_ style: borrowing AuthoredStyle, collapsed: Bool) {
        width = style.width
        height = style.height
        basis = style.basis
        grow = style.grow
        shrink = style.shrink
        arrangement = Arrangement(
            rowGap: style.verticalGap, columnGap: style.horizontalGap, row: style.flow == .row,
            reverse: style.reverse, wrap: style.wrap, sharing: style.flexSizing,
            justifyContent: style.justifyContent, alignContent: style.alignContent,
            alignItems: style.alignItems, justifyItems: style.justifyItems)
        alignSelf = style.alignSelf
        justifySelf = style.justifySelf
        position = style.position
        visibility = collapsed ? .excluded : style.visibility
        propagatesOverflow = style.overflow == .visible
    }

    @inline(always) var inFlow: Bool { visibility != .excluded && position != .absolute }
}

/// A box's margins as layout reads them. A length can be negative. An
/// automatic margin is zero wherever lengths are summed, and named in
/// `automatic` for the flex line that gives it free space.
struct BoxMargins: BitwiseCopyable {
    struct Edges: OptionSet, BitwiseCopyable {
        let rawValue: UInt8
        static let top = Edges(rawValue: 1)
        static let right = Edges(rawValue: 2)
        static let bottom = Edges(rawValue: 4)
        static let left = Edges(rawValue: 8)

        /// The edge an axis starts from, and the one it ends at.
        @inline(always) static func start(horizontal: Bool) -> Edges { horizontal ? .left : .top }
        @inline(always) static func end(horizontal: Bool) -> Edges { horizontal ? .right : .bottom }
    }

    var top = 0.0
    var right = 0.0
    var bottom = 0.0
    var left = 0.0
    var automatic: Edges = []
    /// The edges that hold a fraction of the containing width until
    /// `resolved(_:)` makes lengths of them.
    private(set) var fractional: Edges = []

    init() {}

    init(_ margins: LayoutMargins) {
        func read(_ margin: LayoutMargin, _ edge: Edges) -> (Double, Edges, Edges) {
            switch margin {
            case .points(let points): (points.isFinite ? points : 0, [], [])
            case .percent(let fraction): (fraction.isFinite ? fraction : 0, [], edge)
            case .auto: (0, edge, [])
            }
        }
        let edges = [
            read(margins.top, .top), read(margins.right, .right), read(margins.bottom, .bottom),
            read(margins.left, .left),
        ]
        top = edges[0].0
        right = edges[1].0
        bottom = edges[2].0
        left = edges[3].0
        for edge in edges {
            automatic.formUnion(edge.1)
            fractional.formUnion(edge.2)
        }
    }

    /// The margins of a box whose containing block is `width` wide. A
    /// fraction on any edge is of that width, and zero without one.
    @inline(always) func resolved(_ width: Double) -> BoxMargins {
        if fractional.isEmpty { return self }
        let base = width.present ? width : 0
        var margins = self
        if fractional.contains(.top) { margins.top = coordinate(top * base) }
        if fractional.contains(.right) { margins.right = coordinate(right * base) }
        if fractional.contains(.bottom) { margins.bottom = coordinate(bottom * base) }
        if fractional.contains(.left) { margins.left = coordinate(left * base) }
        margins.fractional = []
        return margins
    }

    @inline(always) var total: Extent {
        Extent(width: coordinate(left + right), height: coordinate(top + bottom))
    }
    @inline(always) var start: Extent { Extent(width: left, height: top) }
    /// The margins that reserve space, with the others at zero.
    var insets: LayoutInsets { LayoutInsets(top: top, right: right, bottom: bottom, left: left) }
}

/// The fields few nodes set, pooled for those that do.
struct RareStyle {
    let horizontalPriorities, verticalPriorities: LayoutPriorities
    let minWidth, maxWidth, minHeight, maxHeight: LayoutDistance
    let aspectRatio: Double
    /// Read through `resolved(_:)`: an edge can hold a fraction.
    let margin: BoxMargins
    let border: LayoutInsets
    /// Border and padding in points, with nothing for a fractional edge.
    private let fixed: LayoutInsets
    /// The padding that is a fraction of the containing width.
    private let fractions: LayoutInsets
    let padsByFraction: Bool
    /// Border and padding. A fractional edge holds nothing until the box
    /// that contains this one resolves it with `pad(_:)`.
    private(set) var edges: LayoutInsets
    let offsets: LayoutOffsets
    let hasOffsets: Bool
    let gridColumn, gridRow: LayoutPlacement

    init?(_ authored: borrowing AuthoredStyle) {
        guard let style = authored.uncommon else { return nil }
        horizontalPriorities = style.horizontalPriorities
        verticalPriorities = style.verticalPriorities
        minWidth = style.minWidth
        maxWidth = style.maxWidth
        minHeight = style.minHeight
        maxHeight = style.maxHeight
        aspectRatio = style.aspectRatio.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? .absent
        margin = BoxMargins(style.margins)
        border = style.border
        let padding = style.padding
        let share = style.paddingFractions
        fixed = LayoutInsets(
            top: sum(border.top, share.top == nil ? padding.top : 0),
            right: sum(border.right, share.right == nil ? padding.right : 0),
            bottom: sum(border.bottom, share.bottom == nil ? padding.bottom : 0),
            left: sum(border.left, share.left == nil ? padding.left : 0))
        fractions = LayoutInsets(
            top: share.top ?? 0, right: share.right ?? 0, bottom: share.bottom ?? 0,
            left: share.left ?? 0)
        padsByFraction = share != LayoutPaddingFractions()
        edges = fixed
        offsets = style.offsets
        hasOffsets = offsets != LayoutOffsets()
        gridColumn = style.gridColumn
        gridRow = style.gridRow
    }

    /// Resolve the fractional padding against the containing width, or to
    /// nothing without one. Whether the insets changed.
    mutating func pad(_ width: Double) -> Bool {
        let base = width.present ? width : 0
        let next = LayoutInsets(
            top: sum(fixed.top, coordinate(fractions.top * base)),
            right: sum(fixed.right, coordinate(fractions.right * base)),
            bottom: sum(fixed.bottom, coordinate(fractions.bottom * base)),
            left: sum(fixed.left, coordinate(fractions.left * base)))
        if next == edges { return false }
        edges = next
        return true
    }
}
