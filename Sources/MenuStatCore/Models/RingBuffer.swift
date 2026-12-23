/// Fixed-capacity history, oldest first.
public struct RingBuffer<Element: Sendable>: Sendable {
    public let capacity: Int
    private var storage: [Element] = []
    private var head = 0

    public init(capacity: Int) {
        precondition(capacity >= 0, "RingBuffer capacity must be nonnegative")
        self.capacity = capacity
        storage.reserveCapacity(capacity)
    }

    public var count: Int { storage.count }
    public var last: Element? { head == 0 ? storage.last : storage[head - 1] }
    public var elements: [Element] { head == 0 ? storage : Array(storage[head...] + storage[..<head]) }

    public mutating func append(_ element: Element) {
        guard capacity > 0 else { return }
        if storage.count < capacity {
            storage.append(element)
        } else {
            storage[head] = element
            head = (head + 1) % capacity
        }
    }
}
