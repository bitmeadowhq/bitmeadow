internal import BitmeadowUI
internal import JavaScriptExecution

/// Why the layout interface refused a node a script passed.
package enum LayoutRejection: Error, Hashable, Sendable {
    /// The value names no node that was ever issued.
    case unknown
    /// The node was detached, its view is gone, or its slot has since gone
    /// to another view.
    case retired
    /// The node belongs to another runtime.
    case foreign
}

/// What a script holds for a view: a slot of the process's node table and
/// the slot's generation when the node was issued.
///
/// It is never an address, and native code reads nothing through it. Both
/// fields take 24 bits, so a JavaScript number carries a node exactly, and
/// neither is zero, which leaves zero for the null node.
struct LayoutNode: Equatable {
    static let fieldBits = 24
    /// One past the largest slot and the largest generation.
    static let fieldLimit = 1 << fieldBits

    let slot: Int
    let generation: Int

    init(slot: Int, generation: Int) {
        self.slot = slot
        self.generation = generation
    }

    /// Reads the bits a script passed. Nil when no node has them.
    init?(bits: UInt) {
        let slot = Int(bits & UInt(Self.fieldLimit - 1))
        let generation = Int(bits >> UInt(Self.fieldBits))
        guard generation < Self.fieldLimit, slot != 0, generation != 0 else { return nil }
        self.init(slot: slot, generation: generation)
    }

    var bits: UInt { UInt(generation) << UInt(Self.fieldBits) | UInt(slot) }
}

/// Every node the process has issued. One table serves every runtime, so a
/// node one runtime's script passes another's is told from a node nobody
/// issued.
@MainActor
struct LayoutNodeTable {
    private struct Slot {
        /// The generation of the node the slot holds, or of the next it
        /// will hold. It only grows.
        var generation = 1
        var owner: JavaScriptRuntime.ID?
        weak var view: View?
    }

    /// Slot zero is never issued.
    private var slots = [Slot()]
    private var vacant: [Int] = []
    /// A view released without being detached leaves its entry behind, and
    /// a later view can take its address, so an entry counts only while its
    /// slot still holds the same view.
    private var issued: [ObjectIdentifier: LayoutNode] = [:]

    /// The node a view has, and the runtime it was issued to.
    func node(of view: View) -> (node: LayoutNode, owner: JavaScriptRuntime.ID)? {
        guard let node = issued[ObjectIdentifier(view)], slots[node.slot].view === view,
            slots[node.slot].generation == node.generation, let owner = slots[node.slot].owner
        else { return nil }
        return (node, owner)
    }

    /// Issues a node for a view that has none.
    mutating func issue(_ view: View, to owner: JavaScriptRuntime.ID) -> LayoutNode {
        if let stale = issued.removeValue(forKey: ObjectIdentifier(view)) { retire(stale) }
        let slot: Int
        if let reused = vacant.popLast() {
            slot = reused
        } else {
            precondition(slots.count < LayoutNode.fieldLimit, "The layout node table is full")
            slot = slots.count
            slots.append(Slot())
        }
        slots[slot].owner = owner
        slots[slot].view = view
        let node = LayoutNode(slot: slot, generation: slots[slot].generation)
        issued[ObjectIdentifier(view)] = node
        return node
    }

    /// Ends a node. Its slot takes the next generation before any view can
    /// have it, and a slot with no generation left is never issued again.
    mutating func retire(_ node: LayoutNode) {
        guard slots[node.slot].generation == node.generation, slots[node.slot].owner != nil else {
            return
        }
        slots[node.slot].owner = nil
        slots[node.slot].view = nil
        slots[node.slot].generation += 1
        if slots[node.slot].generation < LayoutNode.fieldLimit { vacant.append(node.slot) }
    }

    /// Ends every node a runtime was issued.
    mutating func retireAll(of owner: JavaScriptRuntime.ID) {
        for slot in slots.indices where slots[slot].owner == owner {
            retire(LayoutNode(slot: slot, generation: slots[slot].generation))
        }
        issued = issued.filter { slots[$0.value.slot].generation == $0.value.generation }
    }

    /// The view a script of `runtime` named by `bits`.
    func view(_ bits: UInt, for runtime: JavaScriptRuntime.ID) throws(LayoutRejection) -> View {
        guard let node = LayoutNode(bits: bits), node.slot < slots.count,
            node.generation <= slots[node.slot].generation
        else { throw .unknown }
        let slot = slots[node.slot]
        guard node.generation == slot.generation else { throw .retired }
        // A vacant slot has issued no node of its generation yet.
        guard let owner = slot.owner else { throw .unknown }
        guard let view = slot.view else { throw .retired }
        guard owner == runtime else { throw .foreign }
        return view
    }
}
