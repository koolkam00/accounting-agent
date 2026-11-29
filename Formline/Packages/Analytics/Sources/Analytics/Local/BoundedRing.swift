/// A buffer with a fixed capacity that keeps the newest elements and forgets the oldest.
struct BoundedRing<Element> {
    /// At least 1.
    let capacity: Int
    private var storage: [Element] = []
    /// Index of the oldest element once the buffer is full; 0 before that.
    private var oldest = 0

    init(capacity: Int) {
        self.capacity = max(1, capacity)
    }

    var count: Int { storage.count }
    var isEmpty: Bool { storage.isEmpty }

    /// Adds an element, replacing the oldest one when the buffer is full.
    mutating func append(_ element: Element) {
        if storage.count < capacity {
            storage.append(element)
        } else {
            storage[oldest] = element
            oldest = (oldest + 1) % capacity
        }
    }

    /// Oldest first.
    var elements: [Element] {
        Array(storage[oldest...]) + storage[..<oldest]
    }

    mutating func removeAll() {
        storage.removeAll()
        oldest = 0
    }
}

extension BoundedRing: Sendable where Element: Sendable {}
