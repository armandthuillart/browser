import AppKit
import Combine

extension MailCodes {
    enum State: String { case fresh, copied, expired, used }
}

/// Which codes were already used or copied, so a code goes in once.
@MainActor
final class MailCodeState: ObservableObject {
    static let shared = MailCodeState()
    @Published private(set) var revision = 0
    private var uses = Set<String>()
    private(set) var copyTimes: [String: Date] = [:]

    /// A page started or stopped waiting for a code (Tab.waitingCode).
    static let codeBoxMoved = PassthroughSubject<Void, Never>()

    /// Told on the next turn of the main loop: a page can be built while a view is drawn.
    static func boxMoved() {
        DispatchQueue.main.async { codeBoxMoved.send() }
    }
    private var boxes: AnyCancellable?

    init() {
        boxes = Self.codeBoxMoved.sink { [weak self] in self?.revision &+= 1 }
    }

    /// The clipboard no longer holds the code copied: it reads fresh again.
    func clipboardMoved() { revision &+= 1 }

    func available(_ code: SentCode) -> Bool {
        code.made || !uses.contains(code.id)
    }

    func copied(_ id: String, count: Int) {
        let since = Date()
        copyTimes[id] = since
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            guard let self, self.copyTimes[id] == since else { return }
            self.copyTimes[id] = nil
            self.revision &+= 1
        }
        revision &+= 1
    }

    func used(_ code: SentCode, site: String) {
        guard !code.made else { return }
        guard uses.insert(code.id).inserted else { return }
        revision &+= 1
    }
}

@MainActor
extension CodeClip {
    static let shared = CodeClip(onCopy: { MailCodeState.shared.copied($0, count: $1) },
                                 onUse: { MailCodeState.shared.used($0, site: $1) },
                                 canKeep: { MailCodeState.shared.available($0) },
                                 onForget: { MailCodeState.shared.clipboardMoved() })
}
