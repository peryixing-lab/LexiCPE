//
//  CPEXML.swift
//  LexiCPE
//
//  Gateway response reader.
//
//  Structure and entity decoding come from XMLParser; the legacy string-scan
//  implementation is kept as a fallback because gateway responses are not
//  guaranteed to be well-formed XML.
//
//  rawStr() deliberately does NOT decode entities; it exists for the legacy
//  string-scan fallback and for tests. Anything that feeds crypto must use the
//  DECODED value from str(): the firmware escapes '/' as &#x2F; and compares
//  decoded text, so hashing the escaped form makes the SCRAM proof mismatch.
//

import Foundation

// MARK: - Element tree

final class CPEXMLNode {
    let name: String
    var text: String = ""
    var children: [CPEXMLNode] = []

    init(name: String) {
        self.name = name
    }

    /// First descendant with this name, in document order.
    func firstDescendant(named key: String) -> CPEXMLNode? {
        for child in children {
            if child.name == key { return child }
            if let found = child.firstDescendant(named: key) { return found }
        }
        return nil
    }

    /// All direct children with this name.
    func children(named key: String) -> [CPEXMLNode] {
        children.filter { $0.name == key }
    }

    /// Every node with this name at any depth, in document order, without descending into a
    /// match.
    ///
    /// Gateway responses wrap repeated blocks in a container element (`<Messages>`,
    /// `<Hosts>`), so looking at direct children of the root finds nothing and the list comes
    /// back empty. Not descending into a match keeps nested same-name tags behaving like the
    /// legacy string scan.
    func outermostDescendants(named key: String) -> [CPEXMLNode] {
        var out: [CPEXMLNode] = []
        for child in children {
            if child.name == key {
                out.append(child)
            } else {
                out.append(contentsOf: child.outermostDescendants(named: key))
            }
        }
        return out
    }
}

private final class CPEXMLTreeBuilder: NSObject, XMLParserDelegate {
    private var stack: [CPEXMLNode] = []
    private(set) var root: CPEXMLNode?

    func parser(_ parser: XMLParser,
                didStartElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        let node = CPEXMLNode(name: elementName)
        if let parent = stack.last {
            parent.children.append(node)
        } else if root == nil {
            root = node
        }
        stack.append(node)
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        stack.last?.text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let s = String(data: CDATABlock, encoding: .utf8) {
            stack.last?.text += s
        }
    }

    func parser(_ parser: XMLParser,
                didEndElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?) {
        if !stack.isEmpty { stack.removeLast() }
    }
}

// MARK: - Document

struct CPEXML {
    /// Original text of this document (or sub-document).
    let raw: String
    let isError: Bool

    /// Parsed subtree. nil when XMLParser rejected the text, in which case
    /// every accessor falls back to the legacy string scan.
    private let node: CPEXMLNode?

    /// True when this instance was built from a parsed node rather than from
    /// source text; rawStr() is unavailable in that case.
    private let isNodeBacked: Bool

    /// Escape character data before interpolating it inside an XML element.
    static func escape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    init(raw: String, isError: Bool) {
        self.raw = raw
        self.isError = isError
        self.node = CPEXML.parseTree(raw)
        self.isNodeBacked = false
    }

    private init(node: CPEXMLNode, isError: Bool) {
        self.raw = ""
        self.isError = isError
        self.node = node
        self.isNodeBacked = true
    }

    private static func parseTree(_ raw: String) -> CPEXMLNode? {
        guard let data = raw.data(using: .utf8) else { return nil }
        let parser = XMLParser(data: data)
        let builder = CPEXMLTreeBuilder()
        parser.delegate = builder
        guard parser.parse(), let root = builder.root else { return nil }
        return root
    }

    // MARK: Legacy string scan (fallback + raw access)

    private func legacyRange(_ key: String) -> String? {
        guard let range = raw.range(of: "<\(key)>") else { return nil }
        let rest = raw[range.upperBound...]
        guard let end = rest.range(of: "</\(key)>") else { return nil }
        return String(rest[..<end.lowerBound])
    }

    /// Extract <tag>value</tag> WITHOUT XML entity decoding.
    ///
    /// Only available on text-backed documents; sub-documents returned by
    /// children() have no preserved source text and return nil.
    func rawStr(_ key: String) -> String? {
        guard !isNodeBacked else { return nil }
        return legacyRange(key)
    }

    private func legacyStr(_ key: String) -> String? {
        guard let v = legacyRange(key) else { return nil }
        return v
            .replacingOccurrences(of: "&#x2F;", with: "/")
            .replacingOccurrences(of: "&#x2B;", with: "+")
            .replacingOccurrences(of: "&#x3D;", with: "=")
            .replacingOccurrences(of: "&#40;", with: "(")
            .replacingOccurrences(of: "&#41;", with: ")")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Accessors

    /// Extract <tag>value</tag> from the response body.
    func str(_ key: String) -> String? {
        if let node {
            guard let match = node.firstDescendant(named: key) else { return nil }
            return match.text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return legacyStr(key)
    }

    func int(_ key: String) -> Int? { str(key).flatMap { Int($0) } }
    func double(_ key: String) -> Double? { str(key).flatMap { Double($0) } }

    func exists(_ key: String) -> Bool {
        if let node { return node.firstDescendant(named: key) != nil }
        return raw.contains("<\(key)>")
    }

    /// Repeated <tag>…</tag> blocks as sub-documents.
    func children(_ tag: String) -> [CPEXML] {
        if let node {
            return node.outermostDescendants(named: tag).map { CPEXML(node: $0, isError: false) }
        }

        var out: [CPEXML] = []
        var cursor = raw.startIndex
        while let s = raw.range(of: "<\(tag)>", range: cursor..<raw.endIndex),
              let e = raw.range(of: "</\(tag)>", range: s.upperBound..<raw.endIndex) {
            out.append(CPEXML(raw: String(raw[s.upperBound..<e.lowerBound]), isError: false))
            cursor = e.upperBound
        }
        return out
    }

    /// Parse repeated <Host> blocks.
    var hostBlocks: [[String: String]] {
        let keys = ["HostName", "ActualName", "IpAddress", "MacAddress",
                    "InterfaceType", "Active", "AssociatedTime", "AssociatedSsid"]
        return children("Host").map { block in
            var d: [String: String] = [:]
            for k in keys { d[k] = block.str(k) ?? "" }
            return d
        }
    }
}
