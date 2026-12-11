import Foundation

/// Links an Office window to a document. Office titles a window with the document name without
/// its extension, sometimes followed by a status such as " [Skrivebeskyttet]" or " - Kompatibilitetsmodus".
public enum DocumentMatcher {
    public static func matches(windowTitle: String, documentName: String) -> Bool {
        isExact(windowTitle: windowTitle, documentName: documentName)
            || isVariant(windowTitle: windowTitle, documentName: documentName)
    }

    /// The title is the name, or the name without its extension.
    public static func isExact(windowTitle: String, documentName: String) -> Bool {
        let (title, name, base) = parts(windowTitle, documentName)
        return title == name || title == base
    }

    /// The title is the base name followed by a status, e.g. " [Skrivebeskyttet]".
    public static func isVariant(windowTitle: String, documentName: String) -> Bool {
        let (title, _, base) = parts(windowTitle, documentName)
        return title.hasPrefix(base + " [") || title.hasPrefix(base + " - ")
    }

    /// Pairs documents with windows: exact titles first, then status variants, never one window twice.
    /// So "Plan.xlsx" never takes the window of "Plan - Kopi.xlsx". Result: per document, a window index or nil.
    public static func assign(windowTitles: [String], documentNames: [String]) -> [Int?] {
        var result = [Int?](repeating: nil, count: documentNames.count)
        var used = Set<Int>()
        for exact in [true, false] {
            for (d, name) in documentNames.enumerated() where result[d] == nil {
                let found = windowTitles.indices.first { w in
                    !used.contains(w) && (exact ? isExact(windowTitle: windowTitles[w], documentName: name)
                                                : isVariant(windowTitle: windowTitles[w], documentName: name))
                }
                if let found {
                    result[d] = found
                    used.insert(found)
                }
            }
        }
        return result
    }

    private static func parts(_ windowTitle: String, _ documentName: String) -> (String, String, String) {
        let title = windowTitle.lowercased()
        let name = documentName.lowercased()
        let base = (name as NSString).pathExtension.isEmpty ? name : (name as NSString).deletingPathExtension
        return (title, name, base)
    }
}
