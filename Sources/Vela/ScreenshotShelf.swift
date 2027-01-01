import AgentBridge
import AppKit
import AVFoundation
import ImageIO

struct Shot: Identifiable, Equatable {
    let url: URL
    let date: Date
    let image: NSImage
    let isVideo: Bool
    let duration: Double
    var id: URL { url }
    static func == (a: Shot, b: Shot) -> Bool { a.url == b.url }
}

/// Ce qu'un effacement de l'étendoir va retirer, figé au moment de la question. Un fichier de l'utilisateur n'est jamais touché.
struct ShelfPlan: Equatable {
    /// Copies faites par Vela d'une capture du presse-papiers : elles vont à la corbeille.
    var copies: Set<URL> = []
    /// Captures de l'utilisateur : retirées de l'étendoir, le fichier reste dans son dossier.
    var originals: Set<URL> = []
    /// Copies encore utilisées par le dépôt de fichiers ou l'historique : elles restent.
    var kept = 0

    var count: Int { copies.count + originals.count }
}

/// Surveille le dossier des captures (images et enregistrements d'écran) ainsi que les captures
/// copiées dans le presse-papiers, et garde les plus récentes.
@MainActor
final class ScreenshotShelf: ObservableObject {
    @Published private(set) var shots: [Shot] = []
    @Published private(set) var accessDenied = false

    nonisolated static let capacity = 30

    /// Appelé quand une nouvelle capture arrive : elle reste retenue jusqu'à `release`.
    var arrivalHandler: ((Shot) -> Void)?
    /// Chemins que l'app utilise ailleurs (dépôt de fichiers, historique) : leurs copies ne sont jamais supprimées.
    var inUse: @MainActor @Sendable () -> Set<String> = { [] }
    var isPaused: () -> Bool = { Settings.shared.enableClipboard && Settings.shared.pauseCapture }
    /// Met des fichiers à la corbeille et rend ceux qui n'ont pas pu y aller.
    var discard: ([URL]) async -> [URL] = { urls in
        let moved = await withCheckedContinuation { c in NSWorkspace.shared.recycle(urls) { done, _ in c.resume(returning: Set(done.keys)) } }
        return urls.filter { !moved.contains($0) }
    }

    private let pasteboard: NSPasteboard
    private let folder: () -> URL
    private let ownFolder: URL
    private let hiddenFile: URL
    private let scanner = ShelfScanner()

    private var enabled = false
    private var timer: Timer?
    private var pasteTimer: Timer?
    private var watcher: DispatchSourceFileSystemObject?
    private var watchedPath: String?
    private var pendingScan: DispatchWorkItem?
    private var scanning: Task<Void, Never>?
    private var scanAgain = false
    /// Retirés de l'étendoir, d'un lancement à l'autre, tant que le fichier existe.
    private var hidden: Set<String>
    private var known = Set<URL>()
    private var held = Set<URL>()
    /// Toutes les captures présentes, y compris celles qui ne tiennent pas dans les plus récentes.
    private var present: [URL] = []
    private var latest: [Shot] = []
    private var firstScanDone = false
    /// Après un refus d'accès, on n'insiste pas (ça relancerait la demande d'autorisation).
    private var deniedUntil = Date.distantPast
    private var lastPasteCount: Int
    private var ignoredPasteCount = -1

    private static let imageOnlyTypes: Set<String> = [
        "public.png", "public.tiff", "public.jpeg", "Apple PNG pasteboard type", "NeXT TIFF v4.0 pasteboard type",
    ]

    /// `base`, `pasteboard` et `folder` : ceux de l'app, sauf dans les tests, qui ne doivent jamais toucher aux vrais.
    init(base: URL = AppData.directory,
         pasteboard: NSPasteboard = .general, folder: @escaping () -> URL = ScreenshotShelf.directory) {
        self.pasteboard = pasteboard
        self.folder = folder
        lastPasteCount = pasteboard.changeCount
        ownFolder = base.appendingPathComponent("Captures", isDirectory: true)
        hiddenFile = base.appendingPathComponent("shelf.json")
        try? FileManager.default.createDirectory(at: ownFolder, withIntermediateDirectories: true)
        hidden = (try? JSONDecoder().decode(Set<String>.self, from: Data(contentsOf: hiddenFile))) ?? []
        hidden = Set(hidden.map { AppData.current($0) })
    }

    nonisolated static func directory() -> URL {
        if let o = TestSwitch.value("SHELF_DIR"), !o.isEmpty {
            return URL(fileURLWithPath: o)
        }
        if let loc = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location") {
            return URL(fileURLWithPath: (loc as NSString).expandingTildeInPath)
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
    }

    // MARK: Surveillance

    func setEnabled(_ on: Bool) {
        timer?.invalidate(); timer = nil
        pasteTimer?.invalidate(); pasteTimer = nil
        watcher?.cancel(); watcher = nil
        watchedPath = nil
        enabled = on
        guard on else { return }
        watch(folder())
        scan()
        let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.watch(self.folder())
                self.scan()
            }
        }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
        lastPasteCount = pasteboard.changeCount
        let p = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.pollPasteboard() } }
        p.tolerance = 0.1
        RunLoop.main.add(p, forMode: .common)
        pasteTimer = p
    }

    /// Réagit tout de suite aux changements du dossier plutôt que d'attendre le prochain tour.
    private func watch(_ dir: URL) {
        guard dir.path != watchedPath, Date() >= deniedUntil else { return }
        watcher?.cancel(); watcher = nil
        watchedPath = dir.path
        let fd = open(dir.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .extend],
                                                            queue: .main)
        src.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.scanSoon() } }
        src.setCancelHandler { close(fd) }
        src.resume()
        watcher = src
    }

    private func scanSoon() {
        pendingScan?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.scan() } }
        pendingScan = work
        // Court délai : juste de quoi regrouper les écritures du même fichier, l'animation suit la miniature macOS.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    /// Une capture copiée dans le presse-papiers (⌃⇧⌘3/4) ne contient que du PNG/TIFF, sans HTML ni URL.
    func pollPasteboard() {
        guard pasteboard.changeCount != lastPasteCount else { return }
        lastPasteCount = pasteboard.changeCount
        guard lastPasteCount != ignoredPasteCount else { return }
        // « Mettre en pause » vaut aussi ici : rien de ce qui est copié n'est enregistré.
        guard !isPaused(), Self.looksLikeCapture(pasteboard),
              let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) else { return }
        let dir = ownFolder
        Task { if await scanner.keep(data, in: dir) { scan() } }
    }

    static func looksLikeCapture(_ pb: NSPasteboard) -> Bool {
        let types = Set((pb.types ?? []).map(\.rawValue))
        return !types.isEmpty && types.isSubset(of: imageOnlyTypes)
    }

    // MARK: Actions

    func copy(_ shot: Shot) {
        // Une vidéo se copie comme un fichier : elle n'a pas d'image à donner.
        if shot.isVideo {
            pasteboard.clearContents()
            pasteboard.writeObjects([shot.url as NSURL])
        } else if let img = NSImage(contentsOf: shot.url) {
            pasteboard.clearContents()
            pasteboard.writeObjects([img])
            // Copiée par l'app elle-même : ce n'est pas une nouvelle capture.
            ignoredPasteCount = pasteboard.changeCount
        }
    }

    /// Copie enregistrée par Vela, et non un fichier de l'utilisateur.
    func isOwnCopy(_ shot: Shot) -> Bool { isOwn(shot.url) }

    private func isOwn(_ url: URL) -> Bool { url.deletingLastPathComponent().path == ownFolder.path }

    /// Met le fichier à la corbeille (récupérable) et le retire de l'étendoir, y compris du Bureau.
    func trash(_ shot: Shot) {
        hide([shot.url])
        discardSoon([shot.url])
    }

    func dismiss(_ shot: Shot) {
        hide([shot.url])
        scan()
    }

    /// Ce que « Vider l'étendoir » retirerait maintenant. `inUse` : copies à garder parce qu'elles servent ailleurs.
    func clearPlan(inUse: Set<String>) -> ShelfPlan {
        var p = ShelfPlan()
        for url in present where !hidden.contains(url.path) {
            if !isOwn(url) { p.originals.insert(url) } else if inUse.contains(url.path) { p.kept += 1 } else { p.copies.insert(url) }
        }
        return p
    }

    /// Retire exactement ce qui a été annoncé à l'utilisateur.
    func clear(_ plan: ShelfPlan) {
        hide(plan.copies.union(plan.originals))
        discardSoon(Array(plan.copies))
    }

    private func discardSoon(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        Task {
            let failed = await discard(urls)
            // Resté sur le disque : il redevient visible.
            if !failed.isEmpty { hidden.subtract(failed.map(\.path)); saveHidden() }
            scan()
        }
    }

    private func hide(_ urls: Set<URL>) {
        hidden.formUnion(urls.map(\.path))
        saveHidden()
        latest.removeAll { urls.contains($0.url) }
        publish()
    }

    private func saveHidden() {
        do {
            if hidden.isEmpty {
                if FileManager.default.fileExists(atPath: hiddenFile.path) { try FileManager.default.removeItem(at: hiddenFile) }
            } else {
                try JSONEncoder().encode(hidden).write(to: hiddenFile, options: .atomic)
            }
        } catch { NSLog("Vela: could not save the shelf") }
    }

    func release(_ url: URL) {
        guard held.remove(url) != nil else { return }
        publish()
    }

    private func publish() {
        let visible = latest.filter { !held.contains($0.url) }
        if shots.map(\.url) != visible.map(\.url) { shots = visible }
    }

    /// Relance l'accès au dossier après un refus (depuis le menu).
    func retryAccess() {
        deniedUntil = .distantPast
        accessDenied = false
        watch(folder())
        scan()
    }

    // MARK: Balayage

    func scan() {
        guard Date() >= deniedUntil else { return }
        // Un balayage à la fois : deux résultats ne se croisent jamais.
        guard scanning == nil else { return scanAgain = true }
        // Toutes les trois secondes, sans que personne n'attende : le travail de fond va aux cœurs économes.
        scanning = Task(priority: .utility) {
            repeat {
                scanAgain = false
                await readFolders()
            } while scanAgain
            scanning = nil
        }
    }

    /// Relit les dossiers et attend le résultat. Outil désactivé : seulement les copies de Vela, sans toucher au dossier des captures.
    func refresh() async {
        scan()
        while let s = scanning { await s.value }
    }

    private func readFolders() async {
        let found = await scanner.scan(enabled ? folder() : nil, own: ownFolder, hidden: hidden, inUse: inUse)
        ingest(found)
    }

    private func ingest(_ found: ShelfScanner.Found) {
        accessDenied = found.denied && found.captures.isEmpty
        if found.denied { deniedUntil = Date().addingTimeInterval(600) }
        present = found.present
        // Un fichier retiré puis supprimé ailleurs n'a plus à être retenu. Un dossier illisible ou changé ne prouve rien.
        let here = Set(found.present.map(\.path))
        let gone = hidden.filter { found.folders.contains(($0 as NSString).deletingLastPathComponent) && !here.contains($0) }
        if !gone.isEmpty { hidden.subtract(gone); saveHidden() }
        // Retiré pendant la lecture : il ne revient pas.
        let old = Dictionary(latest.map { ($0.url, $0) }, uniquingKeysWith: { a, _ in a })
        let result = found.captures.filter { !hidden.contains($0.url.path) }.map { c in
            old[c.url] ?? Shot(url: c.url, date: c.date, image: NSImage(cgImage: c.image, size: NSSize(width: c.image.width, height: c.image.height)),
                               isVideo: c.isVideo, duration: c.duration)
        }
        // « Nouveau » = jamais vu et très récent (un fichier plus ancien qui remonte dans le top n'en est pas un).
        let fresh = firstScanDone
            ? result.filter { !known.contains($0.url) && -$0.date.timeIntervalSinceNow < 30 }
            : []
        known.formUnion(result.map(\.url))
        #if DEBUG
        // Aide aux tests, absente de la version distribuée : VELA_TRASH_FIRST=1 met la première capture à la corbeille au premier balayage.
        if !firstScanDone, TestSwitch.value("TRASH_FIRST") == "1", let first = result.first {
            trash(first)
        }
        #endif
        firstScanDone = true
        latest = result
        if Settings.shared.animateArrivals, let handler = arrivalHandler, let newest = fresh.max(by: { $0.date < $1.date }) {
            held.insert(newest.url)
            publish()
            handler(newest)
            // Filet de sécurité : la capture finit toujours par apparaître.
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in MainActor.assumeIsolated { self?.release(newest.url) } }
        } else {
            publish()
        }
    }
}

/// Lit les dossiers et fabrique les vignettes hors du fil principal.
actor ShelfScanner {
    struct Capture: Sendable { let url: URL, date: Date, image: CGImage, isVideo: Bool, duration: Double }
    struct Found: Sendable {
        /// Les plus récentes, prêtes à afficher.
        var captures: [Capture] = []
        /// Toutes, même retirées de l'étendoir.
        var present: [URL] = []
        /// Dossiers réellement lus.
        var folders: Set<String> = []
        var denied = false
    }
    private struct Thumb { let image: CGImage, isVideo: Bool, duration: Double }

    private var thumbs: [URL: Thumb] = [:]
    /// Une date de création ne change pas : elle n'est lue qu'une fois par fichier.
    private var dates: [URL: Date] = [:]

    private static let prefixes = [
        "screenshot", "screen shot", "capture d", "bildschirmfoto", "captura de pantalla", "schermata", "cleanshot",
        "screen recording", "enregistrement de l", "bildschirmaufnahme", "grabación de pantalla",
        "registrazione schermo",
    ]
    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "gif"]
    private static let videoExtensions: Set<String> = ["mov", "mp4", "m4v"]

    func scan(_ dir: URL?, own: URL, hidden: Set<String>, inUse: @MainActor @Sendable () -> Set<String>) async -> Found {
        var found = Found()
        let files = dir.map(Self.list) ?? []
        let copies = Self.list(own)
        if let dir, files != nil { found.folders.insert(dir.path) }
        if copies != nil { found.folders.insert(own.path) }
        let ownFiles = await prune(copies ?? [], inUse: inUse)
        found.denied = files == nil && ownFiles.isEmpty
        let supported = Self.imageExtensions.union(Self.videoExtensions)
        let all = (files ?? []).filter { url in
            let name = url.lastPathComponent.lowercased()
            return Self.prefixes.contains { name.hasPrefix($0) }
        } + ownFiles
        found.present = all.filter { supported.contains($0.pathExtension.lowercased()) }
        let recent = found.present.filter { !hidden.contains($0.path) }.map { ($0, date($0)) }
            .sorted { $0.1 > $1.1 }.prefix(ScreenshotShelf.capacity)
        for (url, date) in recent {
            guard let t = await thumbnail(for: url) else { continue }
            found.captures.append(Capture(url: url, date: date, image: t.image, isVideo: t.isVideo, duration: t.duration))
        }
        let shown = Set(recent.map(\.0))
        thumbs = thumbs.filter { shown.contains($0.key) }
        let present = Set(found.present)
        dates = dates.filter { present.contains($0.key) }
        return found
    }

    private static func list(_ d: URL) -> [URL]? {
        // Par noms, sous le chemin demandé : macOS rendrait sinon un autre chemin quand le dossier passe par un lien.
        try? FileManager.default.contentsOfDirectory(atPath: d.path).filter { !$0.hasPrefix(".") }.map { d.appendingPathComponent($0, isDirectory: false) }
    }

    /// Enregistre une capture copiée, si elle en a la taille.
    func keep(_ data: Data, in dir: URL) -> Bool {
        guard let rep = NSBitmapImageRep(data: data), rep.pixelsWide >= 200, rep.pixelsHigh >= 120,
              let png = rep.representation(using: .png, properties: [:]) else { return false }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let name = "Clipboard capture \(f.string(from: Date()))"
        var url = dir.appendingPathComponent(name + ".png"), n = 1
        // Deux copies dans la même seconde : la seconde n'écrase pas la première.
        while FileManager.default.fileExists(atPath: url.path) { n += 1; url = dir.appendingPathComponent("\(name) \(n).png") }
        do { try png.write(to: url, options: .atomic) } catch { NSLog("Vela: could not save a copied screenshot"); return false }
        return true
    }

    /// Garde seulement les captures de presse-papiers les plus récentes sur le disque, et celles qui servent ailleurs.
    private func prune(_ files: [URL], inUse: @MainActor @Sendable () -> Set<String>) async -> [URL] {
        guard files.count > ScreenshotShelf.capacity else { return files }
        // Demandé seulement ici : il faut parcourir tout l'historique.
        let inUse = await inUse()
        let old = files.map { ($0, date($0)) }.sorted { $0.1 > $1.1 }.dropFirst(ScreenshotShelf.capacity).map(\.0)
            .filter { !inUse.contains($0.path) }
        for url in old { try? FileManager.default.removeItem(at: url) }
        return files.filter { !old.contains($0) }
    }

    private func date(_ url: URL) -> Date {
        if let known = dates[url] { return known }
        guard let d = try? url.resourceValues(forKeys: [.creationDateKey]).creationDate else { return .distantPast }
        dates[url] = d
        return d
    }

    // MARK: Vignettes

    private func thumbnail(for url: URL) async -> Thumb? {
        if let cached = thumbs[url] { return cached }
        let t = Self.videoExtensions.contains(url.pathExtension.lowercased()) ? await videoThumbnail(url) : imageThumbnail(url)
        if let t { thumbs[url] = t }
        return t
    }

    private func imageThumbnail(_ url: URL) -> Thumb? {
        // Une capture tout juste prise peut être encore en cours d'écriture : on attend le balayage suivant.
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetStatus(src) == .statusComplete else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 360,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return Thumb(image: cg, isVideo: false, duration: 0)
    }

    private func videoThumbnail(_ url: URL) async -> Thumb? {
        let asset = AVURLAsset(url: url)
        // Enregistrement pas encore terminé : pas de durée.
        guard let seconds = try? await asset.load(.duration).seconds, seconds.isFinite, seconds > 0 else { return nil }
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 360, height: 360)
        let at = CMTime(seconds: min(0.4, seconds / 2), preferredTimescale: 600)
        guard let cg = try? await gen.image(at: at).image else { return nil }
        return Thumb(image: cg, isVideo: true, duration: seconds)
    }
}
