// Apple's Translate for lyrics (iOS 18 and later): FZLyricsTranslator.m calls it by name. On iOS 18 Apple's
// TranslationSession only comes from SwiftUI's .translationTask, so an invisible 1 × 1 SwiftUI view runs it and goes
// away again. Only with both languages already downloaded in Apple's Translate app: it never asks to download
// (the caller then uses Google). Nothing leaves the phone. Below iOS 18 it answers nil at once.
import Foundation
import SwiftUI
import UIKit
#if canImport(Translation)
import Translation
#endif

@objc(FZAppleTranslate)
public final class FZAppleTranslate: NSObject {
    /// One translation per text ("" for an empty text or one that comes back unchanged), or nil.
    @objc public static func translate(_ texts: [String], source: String, target: String,
                                       completion: @escaping ([String]?) -> Void) {
        #if canImport(Translation)
        if #available(iOS 18.0, *) {
            DispatchQueue.main.async { FZAppleTranslateRunner.shared.run(texts, source: source, target: target, completion: completion) }
            return
        }
        #endif
        completion(nil)
    }
}

#if canImport(Translation)
@available(iOS 18.0, *)
private struct FZTranslateTaskView: View {
    let configuration: TranslationSession.Configuration
    let work: (TranslationSession) async -> Void
    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .translationTask(configuration) { session in await work(session) }
    }
}

@available(iOS 18.0, *)
@MainActor
private final class FZAppleTranslateRunner {
    static let shared = FZAppleTranslateRunner()
    private var host: UIViewController?
    private var finished = true

    func run(_ texts: [String], source: String, target: String, completion: @escaping ([String]?) -> Void) {
        guard finished else { completion(nil); return }   // one at a time
        finished = false
        var answered = false
        let finish: ([String]?) -> Void = { [weak self] result in
            guard !answered else { return }
            answered = true
            self?.finished = true
            self?.host?.willMove(toParent: nil)
            self?.host?.view.removeFromSuperview()
            self?.host?.removeFromParent()
            self?.host = nil
            completion(result)
        }
        let from = Locale.Language(identifier: source), to = Locale.Language(identifier: target)
        Task { @MainActor in
            let status = await LanguageAvailability().status(from: from, to: to)
            guard status == .installed else { finish(nil); return }
            guard let root = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .flatMap({ $0.windows }).first(where: { $0.isKeyWindow })?.rootViewController else { finish(nil); return }
            let view = FZTranslateTaskView(configuration: .init(source: from, target: to)) { session in
                var requests: [TranslationSession.Request] = []
                for (index, text) in texts.enumerated() where !text.isEmpty {
                    requests.append(TranslationSession.Request(sourceText: text, clientIdentifier: String(index)))
                }
                do {
                    let responses = try await session.translations(from: requests)
                    var out = Array(repeating: "", count: texts.count)
                    for response in responses {
                        guard let id = response.clientIdentifier, let index = Int(id), index < out.count else { continue }
                        out[index] = response.targetText == texts[index] ? "" : response.targetText
                    }
                    await MainActor.run { finish(out) }
                } catch {
                    await MainActor.run { finish(nil) }
                }
            }
            let controller = UIHostingController(rootView: view)
            controller.view.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
            controller.view.alpha = 0.011
            controller.view.isUserInteractionEnabled = false
            root.addChild(controller)
            root.view.addSubview(controller.view)
            controller.didMove(toParent: root)
            self.host = controller
            // Never longer than 30 s.
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { finish(nil) }
        }
    }
}
#endif
