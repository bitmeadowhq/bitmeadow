internal import BitmeadowGeometry
internal import BitmeadowUI
internal import JavaScriptExecution
internal import NitroLayoutUnit

// Bitmeadow's provider of NitroUI's layout contract: the functions of
// `Layout.h` that the layout unit calls for scripts, over BitmeadowUI views.
//
// The views hold the layout state, so the contract's functions for a native
// view that owns a node (create, destroy, callbacks) have no caller here and
// no definition.

/// Runs one call for the interface of the runtime whose script made it.
///
/// A runtime with an interface belongs to the main actor's thread and runs
/// scripts nowhere else, so its call is on the main actor. Any other caller
/// gets `refused`.
private func serve<Result: Sendable>(
    _ refused: Result, _ call: @MainActor (LayoutInterface) -> Result
) -> Result {
    guard let runtime = JavaScriptRuntime.current,
        LayoutHost.served.withLock({ $0.contains(runtime) })
    else { return refused }
    return MainActor.assumeIsolated {
        guard let interface = LayoutHost.interfaces[runtime]?.interface else { return refused }
        return call(interface)
    }
}

// The contract types a node as a pointer. Here it is a table entry's bits in
// a pointer's place: these functions read and write the bits and nothing
// reads memory through one, which is what makes them safe.

@safe private func bits(_ node: NLNodeRef?) -> UInt {
    UInt(bitPattern: node)
}

@safe private func node(_ bits: UInt) -> NLNodeRef? {
    unsafe NLNodeRef(bitPattern: bits)
}

/// Reads one node of a view's tree for a script.
@safe private func read(_ node: NLNodeRef?, _ member: @MainActor (View) -> View?) -> NLNodeRef? {
    let bits = bits(node)
    return NitroUIHost.node(
        serve(0) { interface in
            guard let view = interface.view(bits) else { return 0 }
            return interface.bits(of: member(view))
        })
}

/// The children of a view that scripts hold nodes of.
@MainActor
private func children(of view: View, in interface: LayoutInterface) -> [View] {
    view.foreignSubviews.filter { interface.bits(of: $0) != 0 }
}

@safe private func edit(_ node: NLNodeRef?, _ change: @MainActor (inout LayoutStyle) -> Void) {
    let bits = bits(node)
    serve(()) { interface in
        guard let view = interface.view(bits) else { return }
        var style = view.layoutStyle
        change(&style)
        view.layoutStyle = style
    }
}

private func length(_ value: Float, _ unit: NLLengthUnit) -> LayoutLength {
    guard value.isFinite else { return .auto }
    return unit == NLPercent ? .percent(Double(value) / 100) : .points(Double(value))
}

private func distance(_ value: Float, _ unit: NLLengthUnit) -> LayoutDistance {
    guard value.isFinite else { return .auto }
    return unit == NLPercent ? .percent(Double(value) / 100) : .points(Double(value))
}

/// A distance BitmeadowUI holds in points alone.
private func points(_ value: Float, _ unit: NLLengthUnit) -> Double {
    unit == NLPoint && value.isFinite ? Double(value) : 0
}

/// A percentage as a fraction, for a distance BitmeadowUI holds beside its
/// points.
private func fraction(_ value: Float, _ unit: NLLengthUnit) -> Double? {
    unit == NLPercent && value.isFinite ? Double(value) / 100 : nil
}

private func alignment(_ alignment: NLAlignment) -> LayoutAlignment? {
    switch alignment {
    case NLAlignStretch: .stretch
    case NLAlignStart: .start
    case NLAlignEnd: .end
    case NLAlignCenter: .center
    case NLAlignBaseline: .firstBaseline
    default: nil
    }
}

extension LayoutInsets {
    fileprivate func with(_ edge: NLEdge, _ value: Double) -> LayoutInsets {
        LayoutInsets(
            top: edge == NLTop ? value : top, right: edge == NLRight ? value : right,
            bottom: edge == NLBottom ? value : bottom, left: edge == NLLeft ? value : left)
    }
}

// MARK: Nodes

@c @implementation
func NLNullNode() -> NLNodeRef? { nil }

@c @implementation
func NLNodeFromHandle(_ pointerBits: Double) -> NLNodeRef? {
    node(
        serve(0) { interface in
            guard pointerBits != 0 else { return 0 }
            guard let bits = UInt(exactly: pointerBits) else {
                interface.reject(.unknown)
                return 0
            }
            return interface.view(bits) == nil ? 0 : bits
        })
}

@c @implementation
func NLParent(_ node: NLNodeRef?) -> NLNodeRef? {
    read(node) { $0.isForeignSubview ? $0.superview : nil }
}

@c @implementation
func NLFirstChild(_ node: NLNodeRef?) -> NLNodeRef? {
    let bits = bits(node)
    return NitroUIHost.node(
        serve(0) { interface in
            guard let view = interface.view(bits) else { return 0 }
            return interface.bits(of: children(of: view, in: interface).first)
        })
}

@c @implementation
func NLNextSibling(_ node: NLNodeRef?) -> NLNodeRef? {
    let bits = bits(node)
    return NitroUIHost.node(
        serve(0) { interface in
            guard let view = interface.view(bits), view.isForeignSubview,
                let parent = view.superview
            else { return 0 }
            let siblings = children(of: parent, in: interface)
            guard let index = siblings.firstIndex(where: { $0 === view }),
                index + 1 < siblings.count
            else { return 0 }
            return interface.bits(of: siblings[index + 1])
        })
}

@c @implementation
func NLChildCount(_ node: NLNodeRef?) -> Int {
    let bits = bits(node)
    return serve(0) { interface in
        guard let view = interface.view(bits) else { return 0 }
        return children(of: view, in: interface).count
    }
}

@c @implementation
func NLAppendChild(_ parent: NLNodeRef?, _ child: NLNodeRef?) {
    let parent = bits(parent)
    let child = bits(child)
    serve(()) { interface in
        guard let parent = interface.view(parent), let child = interface.view(child) else {
            return
        }
        parent.appendForeignSubview(child)
    }
}

@c @implementation
func NLInsertBefore(_ parent: NLNodeRef?, _ child: NLNodeRef?, _ before: NLNodeRef?) {
    let parent = bits(parent)
    let child = bits(child)
    let before = bits(before)
    serve(()) { interface in
        guard let parent = interface.view(parent), let child = interface.view(child),
            let before = interface.view(before)
        else { return }
        parent.insertForeignSubview(child, before: before)
    }
}

@c @implementation
func NLRemoveChild(_ parent: NLNodeRef?, _ child: NLNodeRef?) {
    let parent = bits(parent)
    let child = bits(child)
    serve(()) { interface in
        guard let parent = interface.view(parent), let child = interface.view(child) else {
            return
        }
        parent.removeForeignSubview(child)
    }
}

// MARK: Layout

@c @implementation
func NLSolve(_ root: NLNodeRef?, _ width: Float, _ height: Float) {
    let root = bits(root)
    serve(()) { interface in
        interface.view(root)?.layoutForeignRoot(
            width: width.isFinite ? Double(max(0, width)) : nil,
            height: height.isFinite ? Double(max(0, height)) : nil)
    }
}

// Solving delivers the frames that changed, so applying finds a clean root
// unless a view changed in between.
@c @implementation
func NLApplyLayout(_ root: NLNodeRef?) {
    let root = bits(root)
    serve(()) { interface in interface.view(root)?.layoutIfNeeded() }
}

// MARK: Style

@c @implementation
func NLSetWidth(_ node: NLNodeRef?, _ value: Float, _ unit: NLLengthUnit) {
    edit(node) { $0.width = length(value, unit) }
}

@c @implementation
func NLSetHeight(_ node: NLNodeRef?, _ value: Float, _ unit: NLLengthUnit) {
    edit(node) { $0.height = length(value, unit) }
}

@c @implementation
func NLSetAspectRatio(_ node: NLNodeRef?, _ ratio: Float) {
    edit(node) { $0.aspectRatio = ratio.isFinite && ratio > 0 ? Double(ratio) : nil }
}

@c @implementation
func NLSetMinWidth(_ node: NLNodeRef?, _ value: Float, _ unit: NLLengthUnit) {
    edit(node) { $0.minWidth = distance(value, unit) }
}

@c @implementation
func NLSetMaxWidth(_ node: NLNodeRef?, _ value: Float, _ unit: NLLengthUnit) {
    edit(node) { $0.maxWidth = distance(value, unit) }
}

@c @implementation
func NLSetMinHeight(_ node: NLNodeRef?, _ value: Float, _ unit: NLLengthUnit) {
    edit(node) { $0.minHeight = distance(value, unit) }
}

@c @implementation
func NLSetMaxHeight(_ node: NLNodeRef?, _ value: Float, _ unit: NLLengthUnit) {
    edit(node) { $0.maxHeight = distance(value, unit) }
}

@c @implementation
func NLSetFlexGrow(_ node: NLNodeRef?, _ value: Float) {
    edit(node) { $0.grow = value.isFinite ? Double(max(0, value)) : 0 }
}

@c @implementation
func NLSetFlexShrink(_ node: NLNodeRef?, _ value: Float) {
    edit(node) { $0.shrink = value.isFinite ? Double(max(0, value)) : 0 }
}

@c @implementation
func NLSetFlexBasis(_ node: NLNodeRef?, _ points: Float) {
    edit(node) { $0.basis = length(points, NLPoint) }
}

@c @implementation
func NLSetFlexDirection(_ node: NLNodeRef?, _ direction: NLFlexDirection) {
    edit(node) {
        $0.flow = direction == NLRow || direction == NLRowReverse ? .row : .column
        $0.reverse = direction == NLRowReverse || direction == NLColumnReverse
    }
}

@c @implementation
func NLSetFlexWrap(_ node: NLNodeRef?, _ wrap: NLFlexWrap) {
    edit(node) { $0.wrap = wrap == NLWrap ? .wrap : wrap == NLWrapReverse ? .wrapReverse : .noWrap }
}

@c @implementation
func NLSetRowGap(_ node: NLNodeRef?, _ value: Float, _ unit: NLLengthUnit) {
    edit(node) {
        $0.rowGap = points(value, unit)
        $0.rowGapFraction = fraction(value, unit)
    }
}

@c @implementation
func NLSetColumnGap(_ node: NLNodeRef?, _ value: Float, _ unit: NLLengthUnit) {
    edit(node) {
        $0.columnGap = points(value, unit)
        $0.columnGapFraction = fraction(value, unit)
    }
}

@c @implementation
func NLSetJustifyContent(_ node: NLNodeRef?, _ justification: NLJustification) {
    edit(node) {
        $0.justifyContent =
            switch justification {
            case NLJustifyCenter: .center
            case NLJustifyEnd: .end
            case NLJustifySpaceBetween: .spaceBetween
            case NLJustifySpaceAround: .spaceAround
            case NLJustifySpaceEvenly: .spaceEvenly
            default: .start
            }
    }
}

// A container that leaves its children's alignment automatic stretches them.
@c @implementation
func NLSetAlignItems(_ node: NLNodeRef?, _ alignment: NLAlignment) {
    edit(node) { $0.alignItems = NitroUIHost.alignment(alignment) ?? .stretch }
}

@c @implementation
func NLSetAlignSelf(_ node: NLNodeRef?, _ alignment: NLAlignment) {
    edit(node) { $0.alignSelf = NitroUIHost.alignment(alignment) }
}

@c @implementation
func NLSetPositionType(_ node: NLNodeRef?, _ type: NLPositionType) {
    edit(node) {
        $0.position = type == NLAbsolute ? .absolute : type == NLStatic ? .static : .relative
    }
}

@c @implementation
func NLSetHidden(_ node: NLNodeRef?, _ hidden: Bool) {
    edit(node) { $0.visibility = hidden ? .excluded : .visible }
}

@c @implementation
func NLSetOverflow(_ node: NLNodeRef?, _ value: NLOverflow) {
    edit(node) {
        $0.overflow =
            value == NLOverflowHidden ? .clip : value == NLOverflowScroll ? .scroll : .visible
    }
}

@c @implementation
func NLSetInset(_ node: NLNodeRef?, _ edge: NLEdge, _ value: Float, _ unit: NLLengthUnit) {
    edit(node) {
        let offset = distance(value, unit)
        switch edge {
        case NLLeft: $0.offsets.left = offset
        case NLRight: $0.offsets.right = offset
        case NLTop: $0.offsets.top = offset
        case NLBottom: $0.offsets.bottom = offset
        default: break
        }
    }
}

@c @implementation
func NLSetMargin(_ node: NLNodeRef?, _ edge: NLEdge, _ value: Float, _ unit: NLLengthUnit) {
    edit(node) {
        // NaN is an automatic margin. Infinity is no length.
        let margin: LayoutMargin =
            value.isNaN
            ? .auto
            : !value.isFinite
                ? .points(0)
                : unit == NLPercent ? .percent(Double(value) / 100) : .points(Double(value))
        switch edge {
        case NLLeft: $0.margins.left = margin
        case NLRight: $0.margins.right = margin
        case NLTop: $0.margins.top = margin
        case NLBottom: $0.margins.bottom = margin
        default: break
        }
    }
}

@c @implementation
func NLSetPadding(_ node: NLNodeRef?, _ edge: NLEdge, _ value: Float, _ unit: NLLengthUnit) {
    edit(node) {
        $0.padding = $0.padding.with(edge, points(value, unit))
        let share = fraction(value, unit)
        switch edge {
        case NLLeft: $0.paddingFractions.left = share
        case NLRight: $0.paddingFractions.right = share
        case NLTop: $0.paddingFractions.top = share
        case NLBottom: $0.paddingFractions.bottom = share
        default: break
        }
    }
}

@c @implementation
func NLSetBorder(_ node: NLNodeRef?, _ edge: NLEdge, _ points: Float) {
    edit(node) { $0.border = $0.border.with(edge, NitroUIHost.points(points, NLPoint)) }
}
