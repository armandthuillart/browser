import AppKit

/// The print sheet's end, for dark pages to come back after it.
final class PrintEnd: NSObject {
    private let done: @MainActor () -> Void
    private static var held: Set<PrintEnd> = []

    @MainActor init(_ done: @escaping @MainActor () -> Void) {
        self.done = done
        super.init()
        PrintEnd.held.insert(self)
    }

    @objc func printed(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
        MainActor.assumeIsolated {
            done()
            PrintEnd.held.remove(self)
        }
    }

    static let selector = #selector(printed(_:success:contextInfo:))
}
