import Foundation

enum Failure: String, Error { case atomicEditorRequired, target, source, permission, ambiguous, size, contents, selection, expired, host, timeout, file, interrupted, clipboard, oracle, cleanup, transport }
func check(_ ok: Bool, _ why: Failure) throws { if !ok { throw why } }
enum Position {
    case empty, end, before(String), after(String)
    func offset(_ original: String) throws -> Int {
        switch self {
        case .empty: try check(original.isEmpty, .contents); return 0
        case .end: return original.utf16.count
        case .before(let key), .after(let key):
            let text = original as NSString
            let first = text.range(of: key, options: .literal)
            try check(!key.isEmpty && first.location != NSNotFound &&
                      first == text.range(of: key, options: [.literal, .backwards]), .ambiguous)
            if case .before = self { return first.location }
            return NSMaxRange(first)
        }
    }
}
