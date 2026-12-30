import TrieDictionary

@usableFromInline enum PrefixComparison {
    case equal
    case firstIsPrefix
    case secondIsPrefix
    case divergent
}

@inlinable func compareArrayPrefixes(_ a: [String], _ b: [String]) -> PrefixComparison {
    let sliceA = ArraySlice(a)
    let sliceB = ArraySlice(b)
    let commonPrefix = sliceA.longestCommonPrefix(sliceB)

    if commonPrefix.count == a.count && commonPrefix.count == b.count {
        return .equal
    } else if commonPrefix.count == a.count {
        return .firstIsPrefix
    } else if commonPrefix.count == b.count {
        return .secondIsPrefix
    } else {
        return .divergent
    }
}

public struct ArrayTrie<Value> {
    @usableFromInline typealias Node = ArrayTrieNode<Value>
    @usableFromInline typealias ChildMap = TrieDictionary<ArrayTrieNode<Value>>

    @usableFromInline var rootValue: Value?
    @usableFromInline var children: ChildMap

    @inlinable init(children: ChildMap) {
        self.rootValue = nil
        self.children = children
    }

    @inlinable init(rootValue: Value?, children: ChildMap) {
        self.rootValue = rootValue
        self.children = children
    }

    @inlinable public init() {
        self.rootValue = nil
        self.children = [:]
    }

    @inlinable public var isEmpty: Bool {
        children.count == 0 && rootValue == nil
    }

    @inlinable public func childValues() -> [Value] {
        children.values().filter { $0.prefix.isEmpty && $0.value != nil }.map { $0.value! }
    }

    @inlinable mutating func updateChildren(_ children: ChildMap) {
        self.children = children
    }

    @inlinable mutating func updateChild(_ key: String, _ node: Node?) {
        children[key] = node
    }

    @inlinable func with(child: String, node: Node?) -> Self {
        var newChildren = children
        newChildren[child] = node
        return Self(rootValue: rootValue, children: newChildren)
    }

    @inlinable func with(rootValue: Value?) -> Self {
        Self(rootValue: rootValue, children: children)
    }

    @inlinable public func traverse(_ path: [String]) -> Self? {
        guard let firstKey = path.first else { return self }
        guard let childNode = children[firstKey], let (subtrie, valueAtPath) = childNode.traverse(ArraySlice(path).dropFirst()) else { return nil }
        return Self(rootValue: valueAtPath, children: subtrie)
    }

    @inlinable public func get(_ path: [String]) -> Value? {
        guard let firstKey = path.first else { return rootValue }
        guard let root = children[firstKey] else { return nil }
        return root.get(ArraySlice(path.dropFirst()))
    }

    @inlinable public mutating func set(_ path: [String], value: Value) {
        guard let firstKey = path.first else {
            rootValue = value
            return
        }
        if children[firstKey] == nil {
            updateChild(firstKey, Node(prefix: Array(path.dropFirst()), value: value, children: [:]))
            return
        }
        updateChild(firstKey, children[firstKey]!.setting(keys: ArraySlice(path).dropFirst(), to: value))
    }

    @inlinable public func valuesAlongPath(_ path: String) -> [(Self, Value)] {
        children.getValuesAlongPath(path)
            .filter { $0.prefix.isEmpty }
            .filter { $0.value != nil }
            .map { (Self(rootValue: nil, children: $0.children), $0.value!) }
    }

    @inlinable public func traverseChild(_ char: Character) -> Self? {
        guard let newChildren = children.traverseChild(char) else { return nil }
        return Self(rootValue: rootValue, children: newChildren)
    }

    @inlinable public func childCharacters() -> [Character] {
        children.getAllChildCharacters()
    }

    @inlinable public func childKeys() -> [String] {
        children.keys()
    }

    @inlinable public func childPrefix(for char: Character) -> String? {
        children.getChildPrefix(char)
    }

    @inlinable public func valuesExcludingPrefix(_ key: String) -> [Value] {
        if key.isEmpty { return [] }
        let firstChar = key.first!
        var result = [Value]()
        let otherChars = childCharacters().filter { $0 != firstChar }
        for char in otherChars {
            result.append(contentsOf: traverseChild(char)!.allValues())
        }
        guard let prefix = childPrefix(for: firstChar) else { return result }
        guard let traversed = traverse(path: prefix) else { return result }
        traversed.collectValuesExcludingPrefix(ArraySlice(key).dropFirst(prefix.count), into: &result)
        return result
    }

    /// Goes down `key` a step at a time, so a long key takes no more stack
    /// than a short one.
    @inlinable func collectValuesExcludingPrefix(_ key: ArraySlice<Character>, into values: inout [Value]) {
        var trie = self
        var key = key
        while let firstChar = key.first {
            if let value = trie.rootValue {
                values.append(value)
            }
            let otherChars = trie.childCharacters().filter { $0 != firstChar }
            for char in otherChars {
                values.append(contentsOf: trie.traverseChild(char)!.allValues())
            }
            guard let prefix = trie.childPrefix(for: firstChar) else { return }
            guard let traversed = trie.traverse(path: prefix) else { return }
            key = key.dropFirst(prefix.count)
            trie = traversed
        }
    }

    @inlinable public func deleting(path: [String]) -> Self {
        guard let firstKey = path.first else { return with(rootValue: nil) }
        guard let childNode = children[firstKey] else { return self }
        return with(child: firstKey, node: childNode.deleting(ArraySlice(path).dropFirst()))
    }

    @inlinable public func traverse(path: String) -> Self? {
        let traversed = children.traverse(path)
        return traversed.isEmpty ? nil : Self(rootValue: get([path]), children: traversed)
    }

    @inlinable public func merging(with other: ArrayTrie<Value>, mergeRule: (Value, Value) -> Value) -> ArrayTrie<Value> {
        let mergedChildren = children.merge(other: other.children) { selfChild, otherChild in
            selfChild.merging(with: otherChild, mergeRule: mergeRule)
        }

        let mergedRootValue: Value?
        if let selfRootValue = self.rootValue, let otherRootValue = other.rootValue {
            mergedRootValue = mergeRule(selfRootValue, otherRootValue)
        } else {
            mergedRootValue = self.rootValue ?? other.rootValue
        }

        return ArrayTrie(rootValue: mergedRootValue, children: mergedChildren)
    }

    @inlinable public static func mergeAll(tries: [Self], mergeRule: (Value, Value) -> Value) -> ArrayTrie<Value> {
        tries.reduce(Self()) { partialResult, next in
            partialResult.merging(with: next, mergeRule: mergeRule)
        }
    }

    @inlinable public func allValues() -> [Value] {
        var values = [Value]()
        collectAllValues(into: &values)
        return values
    }

    @inlinable func collectAllValues(into values: inout [Value]) {
        if let rootValue = rootValue {
            values.append(rootValue)
        }
        for child in children.values() {
            child.collectAllValues(into: &values)
        }
    }
}

@usableFromInline internal final class ArrayTrieNode<Value> {
    @usableFromInline typealias ChildMap = TrieDictionary<ArrayTrieNode<Value>>

    @usableFromInline var prefix: [String]
    @usableFromInline var value: Value?
    @usableFromInline var children: ChildMap

    @inlinable init(prefix: [String], value: Value?, children: ChildMap) {
        self.prefix = prefix
        self.value = value
        self.children = children
    }

    @inlinable func getChild(_ key: String) -> ArrayTrieNode<Value>? {
        children[key]
    }

    @inlinable func updatePrefix(_ prefix: [String]) {
        self.prefix = prefix
    }

    @inlinable func updateValue(_ value: Value?) {
        self.value = value
    }

    @inlinable func updateChildren(_ children: ChildMap) {
        self.children = children
    }

    @inlinable func updateChild(_ key: String, _ node: ArrayTrieNode<Value>?) {
        children[key] = node
    }

    @inlinable func with(prefix: [String]?, children: ChildMap?) -> ArrayTrieNode<Value> {
        ArrayTrieNode(prefix: prefix ?? self.prefix, value: value, children: children ?? self.children)
    }

    @inlinable func with(value: Value?) -> ArrayTrieNode<Value> {
        ArrayTrieNode(prefix: prefix, value: value, children: children)
    }

    @inlinable func with(child: String, node: ArrayTrieNode<Value>?) -> ArrayTrieNode<Value> {
        var newChildren = children
        newChildren[child] = node
        return with(prefix: nil, children: newChildren)
    }

    @inlinable func get(_ keys: ArraySlice<String>) -> Value? {
        if !keys.starts(with: prefix) { return nil }
        let suffix = keys.dropFirst(prefix.count)
        guard let firstValue = suffix.first else { return value }
        guard let childNode = getChild(firstValue) else { return nil }
        return childNode.get(suffix.dropFirst())
    }

    /// A copy of this node with `value` set at `keys`. Nodes are shared by
    /// every copy of a trie, so an update copies the nodes on its path and
    /// leaves the ones it was given untouched.
    @inlinable func setting(keys: ArraySlice<String>, to value: Value) -> ArrayTrieNode<Value> {
        let copy = ArrayTrieNode(prefix: prefix, value: self.value, children: children)
        copy.set(keys: keys, to: value)
        return copy
    }

    /// Sets `value` in place: only for a node no trie shares yet (`setting`).
    @inlinable func set(keys: ArraySlice<String>, to value: Value) {
        if keys.count >= prefix.count && keys.starts(with: prefix) {
            let suffix = keys.dropFirst(prefix.count)

            guard let firstSuffixValue = suffix.first else {
                updateValue(value)
                return
            }

            if children[firstSuffixValue] == nil {
                updateChild(firstSuffixValue, Self(prefix: Array(suffix.dropFirst()), value: value, children: [:]))
                return
            }

            updateChild(firstSuffixValue, children[firstSuffixValue]!.setting(keys: suffix.dropFirst(), to: value))
            return
        }

        if prefix.count > keys.count && prefix.starts(with: keys) {
            let suffix = prefix.dropFirst(keys.count)
            var newChild: ChildMap = [:]
            newChild[suffix.first!] = with(prefix: Array(suffix.dropFirst()), children: children)
            updatePrefix(Array(keys))
            updateValue(value)
            updateChildren(newChild)
            return
        }

        let prefixSlice = ArraySlice(prefix)
        let parentPrefix = keys.longestCommonPrefix(prefixSlice)
        let newPrefix = keys.dropFirst(parentPrefix.count)
        let oldPrefix = prefixSlice.dropFirst(parentPrefix.count)

        let newNode = Self(prefix: Array(newPrefix.dropFirst()), value: value, children: [:])
        let oldNode = with(prefix: Array(oldPrefix.dropFirst()), children: children)
        var newChildren: ChildMap = [:]
        newChildren[newPrefix.first!] = newNode
        newChildren[oldPrefix.first!] = oldNode

        updatePrefix(parentPrefix)
        updateValue(nil as Value?)
        updateChildren(newChildren)
    }

    @inlinable func traverse(_ path: ArraySlice<String>) -> (children: ChildMap, value: Value?)? {
        if prefix.starts(with: path) {
            let suffix = prefix.dropFirst(path.count)
            guard let firstSuffix = suffix.first else { return (children, value) }
            var newChild: ChildMap = [:]
            newChild[firstSuffix] = Self(prefix: Array(suffix.dropFirst()), value: value, children: children)
            return (newChild, nil)
        }

        if !path.starts(with: prefix) { return nil }

        let suffix = path.dropFirst(prefix.count)
        guard let firstSuffix = suffix.first else { return (children, value) }
        guard let child = children[firstSuffix] else { return nil }
        return child.traverse(suffix.dropFirst())
    }

    @inlinable func merging(with other: ArrayTrieNode<Value>, mergeRule: (Value, Value) -> Value) -> ArrayTrieNode<Value> {
        let comparison = compareArrayPrefixes(self.prefix, other.prefix)

        switch comparison {
        case .equal:
            let mergedValue: Value?
            if let selfValue = self.value, let otherValue = other.value {
                mergedValue = mergeRule(selfValue, otherValue)
            } else {
                mergedValue = self.value ?? other.value
            }

            let mergedChildren = self.children.merge(other: other.children) { selfChildren, otherChildren in
                selfChildren.merging(with: otherChildren, mergeRule: mergeRule)
            }

            return ArrayTrieNode(prefix: self.prefix, value: mergedValue, children: mergedChildren)

        case .firstIsPrefix:
            let otherSuffix = Array(other.prefix.dropFirst(self.prefix.count))
            let otherChildKey = otherSuffix.first!
            let otherChildNode = ArrayTrieNode(prefix: Array(otherSuffix.dropFirst()), value: other.value, children: other.children)

            let mergedChildren: ChildMap
            if let existingChild = self.children[otherChildKey] {
                let mergedChild = existingChild.merging(with: otherChildNode, mergeRule: mergeRule)
                var result = self.children
                result[otherChildKey] = mergedChild
                mergedChildren = result
            } else {
                var result = self.children
                result[otherChildKey] = otherChildNode
                mergedChildren = result
            }

            return ArrayTrieNode(prefix: self.prefix, value: self.value, children: mergedChildren)

        case .secondIsPrefix:
            let selfSuffix = Array(self.prefix.dropFirst(other.prefix.count))
            let selfChildKey = selfSuffix.first!
            let selfChildNode = ArrayTrieNode(prefix: Array(selfSuffix.dropFirst()), value: self.value, children: self.children)

            let mergedChildren: ChildMap
            if let existingChild = other.children[selfChildKey] {
                let mergedChild = existingChild.merging(with: selfChildNode, mergeRule: mergeRule)
                var result = other.children
                result[selfChildKey] = mergedChild
                mergedChildren = result
            } else {
                var result = other.children
                result[selfChildKey] = selfChildNode
                mergedChildren = result
            }

            return ArrayTrieNode(prefix: other.prefix, value: other.value, children: mergedChildren)

        case .divergent:
            let commonPrefix = ArraySlice(self.prefix).longestCommonPrefix(ArraySlice(other.prefix))
            let selfSuffix = Array(self.prefix.dropFirst(commonPrefix.count))
            let otherSuffix = Array(other.prefix.dropFirst(commonPrefix.count))

            let selfChildKey = selfSuffix.first!
            let otherChildKey = otherSuffix.first!

            let selfChildNode = ArrayTrieNode(prefix: Array(selfSuffix.dropFirst()), value: self.value, children: self.children)
            let otherChildNode = ArrayTrieNode(prefix: Array(otherSuffix.dropFirst()), value: other.value, children: other.children)

            var newChildren: ChildMap = [:]
            newChildren[selfChildKey] = selfChildNode
            newChildren[otherChildKey] = otherChildNode

            return ArrayTrieNode(prefix: commonPrefix, value: nil, children: newChildren)
        }
    }

    @inlinable func deleting() -> ArrayTrieNode<Value>? {
        if children.isEmpty { return nil }
        if children.count > 1 { return with(value: nil as Value?) }
        let onlyChild = children.values().first!
        return Self(prefix: prefix + onlyChild.prefix, value: onlyChild.value, children: onlyChild.children)
    }

    @inlinable func deleting(_ path: ArraySlice<String>) -> ArrayTrieNode<Value>? {
        if !path.starts(with: prefix) { return self }
        let suffix = path.dropFirst(prefix.count)
        guard let firstValue = suffix.first else { return deleting() }
        guard let child = getChild(firstValue) else { return self }

        guard let childResult = child.deleting(suffix.dropFirst()) else {
            if value != nil || children.count > 2 {
                return with(child: firstValue, node: nil)
            }
            let remainingChildKey = children.keys().filter { $0 != firstValue }.first!
            let remainingChild = children[remainingChildKey]!
            return Self(prefix: prefix + [remainingChildKey] + remainingChild.prefix, value: remainingChild.value, children: remainingChild.children)
        }

        return with(child: firstValue, node: childResult)
    }

    @inlinable func allValues() -> [Value] {
        var values = [Value]()
        collectAllValues(into: &values)
        return values
    }

    @inlinable func collectAllValues(into values: inout [Value]) {
        if let value = value {
            values.append(value)
        }
        for child in children.values() {
            child.collectAllValues(into: &values)
        }
    }
}

extension ArraySlice where Element: Equatable {
    @inlinable public func longestCommonPrefix(_ other: Self) -> Array<Element> {
        zip(self, other).prefix { $0 == $1 }.map(\.0)
    }
}
