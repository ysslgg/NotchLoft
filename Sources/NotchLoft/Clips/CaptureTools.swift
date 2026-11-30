import AppKit
import Vision

/// Petits outils du presse-papiers : pipette à couleur et capture de texte à l'écran (OCR).
@MainActor
enum CaptureTools {
    private static var sampler: NSColorSampler?

    /// Pipette : la couleur choisie est copiée en #RRGGBB et ajoutée à l'historique.
    static func pickColor(store: ClipboardStore) {
        let s = NSColorSampler()
        sampler = s
        s.show { color in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    sampler = nil
                    guard let color else { return }
                    store.addCaptured(text: ClipDetect.hex(color), kind: .color)
                }
            }
        }
    }

    /// Sélectionne une zone de l'écran ; le texte qu'elle contient est reconnu et copié.
    static func captureText(store: ClipboardStore) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("notchloft-ocr-\(UUID().uuidString).png")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-i", "-x", "-r", url.path]
        p.terminationHandler = { _ in
            DispatchQueue.global(qos: .userInitiated).async {
                defer { try? FileManager.default.removeItem(at: url) }
                guard let img = NSImage(contentsOf: url),
                      let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
                let req = VNRecognizeTextRequest()
                req.recognitionLevel = .accurate
                req.automaticallyDetectsLanguage = true
                try? VNImageRequestHandler(cgImage: cg).perform([req])
                let text = (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        if text.isEmpty { store.flash(tr("No text found in the selection")) }
                        else { store.addCaptured(text: text, kind: ClipDetect.kind(forText: text, app: nil)) }
                    }
                }
            }
        }
        try? p.run()
    }
}
