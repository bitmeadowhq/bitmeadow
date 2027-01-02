internal import BitmeadowDiagnostics
internal import BitmeadowSynchronization
package import BitmeadowUI
package import JavaScriptExecution
internal import NitroLayoutUnit

/// NitroUI's layout interface for one runtime: `globalThis.nitroLayout`,
/// whose functions edit the layout of BitmeadowUI views.
///
/// A script names a view by the number ``handle(for:)`` gives for it. The
/// number is a node: an entry of a table, never an address. Every function
/// resolves the nodes it is passed against the runtime whose script called
/// it, and does nothing for one that runtime does not hold. Scripts hold no
/// layout state: the views do, and a node ends when its view is detached or
/// the interface is invalidated.
///
/// The runtime must be the main actor's, which owns the views.
@MainActor
package final class LayoutInterface {
    private let runtime: JavaScriptRuntime.ID
    /// Whether the interface serves its runtime: from the end of a
    /// successful `init` until `invalidate()`.
    private var valid = false

    /// How many calls the interface refused, by reason.
    package private(set) var rejections: [LayoutRejection: Int] = [:]

    /// Defines `globalThis.nitroLayout` in a runtime. A runtime takes one
    /// interface for its life: a second throws, and the first still serves.
    package init(runtime: JavaScriptRuntime) throws(JavaScriptError) {
        self.runtime = runtime.id
        // The function only creates the unit, which the runtime then owns.
        try unsafe runtime.evaluate(unit: sh_export_nitroLayout)
        LayoutHost.interfaces[runtime.id] = LayoutHost.Entry(interface: self)
        LayoutHost.served.withLock { _ = $0.insert(runtime.id) }
        valid = true
    }

    isolated deinit {
        invalidate()
    }

    /// The number the runtime's scripts pass `nitroLayout.NLNodeFromHandle`
    /// to name `view`. The first call for a view gives it the style of a
    /// new NitroUI node.
    package func handle(for view: View) -> Double {
        precondition(valid, "The layout interface is invalidated")
        if let held = LayoutHost.nodes.node(of: view) {
            precondition(held.owner == runtime, "Another runtime's layout interface holds the view")
            return Double(held.node.bits)
        }
        view.layoutStyle = .nitroDefault
        return Double(LayoutHost.nodes.issue(view, to: runtime).bits)
    }

    /// Ends a view's node. Scripts that still pass it are refused.
    package func detach(_ view: View) {
        guard let held = LayoutHost.nodes.node(of: view), held.owner == runtime else { return }
        LayoutHost.nodes.retire(held.node)
    }

    /// Ends every node of the runtime and stops serving its scripts. Call it
    /// before the runtime that replaces this one runs.
    package func invalidate() {
        guard valid else { return }
        valid = false
        LayoutHost.nodes.retireAll(of: runtime)
        LayoutHost.interfaces[runtime] = nil
        LayoutHost.served.withLock { _ = $0.remove(runtime) }
    }

    /// The view a script named, or nil for the null node and for a node the
    /// interface refuses.
    func view(_ bits: UInt) -> View? {
        guard bits != 0 else { return nil }
        do {
            return try LayoutHost.nodes.view(bits, for: runtime)
        } catch {
            reject(error)
            return nil
        }
    }

    /// The node scripts know a view by, or the null node for a view this
    /// runtime holds no node of.
    func bits(of view: View?) -> UInt {
        guard let view, let held = LayoutHost.nodes.node(of: view), held.owner == runtime else {
            return 0
        }
        return held.node.bits
    }

    func reject(_ rejection: LayoutRejection) {
        let count = rejections[rejection, default: 0]
        rejections[rejection] = count + 1
        // A renderer that passes one bad node passes many.
        guard count == 0 else { return }
        let reason =
            switch rejection {
            case .unknown: "that was never issued"
            case .retired: "whose view was detached"
            case .foreign: "of another runtime"
            }
        LayoutHost.log.warning("A script passed the layout interface a node \(reason)")
    }
}

/// What the layout interface's functions share.
enum LayoutHost {
    struct Entry {
        weak var interface: LayoutInterface?
    }

    @MainActor static var nodes = LayoutNodeTable()
    @MainActor static var interfaces: [JavaScriptRuntime.ID: Entry] = [:]

    /// The runtimes that have an interface, which the main actor owns. A
    /// function reads it from whatever thread its caller runs on, to learn
    /// whether that thread is the main actor's.
    static let served = Lock<Set<JavaScriptRuntime.ID>>([])

    static let log = BitmeadowLogger(subsystem: "nitro-ui.layout")
}

extension LayoutStyle {
    /// A new NitroUI node: a column that stretches its children and does
    /// not shrink.
    static var nitroDefault: LayoutStyle {
        var style = LayoutStyle()
        style.alignItems = .stretch
        return style
    }
}
