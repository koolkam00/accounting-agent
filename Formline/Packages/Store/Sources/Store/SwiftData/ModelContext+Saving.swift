#if canImport(SwiftData)
import Foundation
import SwiftData

extension ModelContext {
    /// Saves, and when the save fails discards the pending changes before rethrowing.
    ///
    /// Every repository method is one unit of work: it either reaches the store file or leaves no trace. Without
    /// the rollback, an insert, edit or delete whose save failed would stay pending in the context of its model
    /// actor. The next successful save of anything else would then write it after all, and counts taken in
    /// between (fetches include pending changes) would report an erase as done that never reached the file.
    func saveOrRollBack() throws {
        do {
            try save()
        } catch {
            rollback()
            throw error
        }
    }
}
#endif
