import FractalDomain

/// Domain rules the queue's placeholders use, so a record made offline reads as the server's would.
enum FractalDomainBridge {
    static func noteCategory(_ contextType: String?) -> String? { NoteCategories.category(forContext: contextType) }
}
