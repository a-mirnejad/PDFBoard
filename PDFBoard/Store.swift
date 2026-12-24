import UIKit

/// Everything lives in the app's Documents folder, which the Files app shows:
///   Library/<document id>/document.json + the imported PDFs
///   Recordings/*.mp4
final class Store {
    static let shared = Store()

    private let files = FileManager.default
    private let queue = DispatchQueue(label: "pdfboard.store")
    private let root: URL
    let recordings: URL

    private init() {
        let documents = files.urls(for: .documentDirectory, in: .userDomainMask)[0]
        root = documents.appendingPathComponent("Library", isDirectory: true)
        recordings = documents.appendingPathComponent("Recordings", isDirectory: true)
        try? files.createDirectory(at: root, withIntermediateDirectories: true)
        try? files.createDirectory(at: recordings, withIntermediateDirectories: true)
    }

    func folder(_ id: String) -> URL {
        root.appendingPathComponent(id, isDirectory: true)
    }

    private struct Ink: Codable { let strokes: [Stroke] }

    private func inkFile(_ id: String) -> String { "ink-" + id + ".plist" }

    /// The index stays small; each page's ink has its own file, and only pages that changed are written.
    func save(_ document: Document, wait: Bool = false) {
        let folder = self.folder(document.id)
        let work = { [files] in
            do {
                try files.createDirectory(at: folder, withIntermediateDirectories: true)
                let present = Set(try files.contentsOfDirectory(atPath: folder.path))
                var needed: Set<String> = []
                var index = document
                let encoder = PropertyListEncoder()
                encoder.outputFormat = .binary
                for i in index.pages.indices {
                    let page = index.pages[i]
                    guard !page.strokes.isEmpty else { continue }
                    let name = self.inkFile(page.inkID)
                    needed.insert(name)
                    if !present.contains(name) {
                        try encoder.encode(Ink(strokes: page.strokes)).write(to: folder.appendingPathComponent(name), options: .atomic)
                    }
                    index.pages[i] = page.withoutInk()
                }
                try JSONEncoder().encode(index).write(to: folder.appendingPathComponent("document.json"), options: .atomic)
                for old in present where old.hasPrefix("ink-") && !needed.contains(old) {
                    try? files.removeItem(at: folder.appendingPathComponent(old))
                }
            } catch {
                NSLog("PDFBoard: save failed: %@", error.localizedDescription)
            }
        }
        if wait { queue.sync(execute: work) } else { queue.async(execute: work) }
    }

    private func index(_ id: String) -> Document? {
        guard let data = try? Data(contentsOf: folder(id).appendingPathComponent("document.json")) else { return nil }
        return try? JSONDecoder().decode(Document.self, from: data)
    }

    /// Names and page counts only; the ink is not read.
    func all() -> [Document] {
        queue.sync {
            let names = (try? files.contentsOfDirectory(atPath: root.path)) ?? []
            return names.compactMap { index($0) }.sorted { $0.modified > $1.modified }
        }
    }

    /// The whole document with its ink.
    func load(_ id: String) -> Document? {
        queue.sync {
            guard var document = index(id) else { return nil }
            for i in document.pages.indices where !document.pages[i].inkID.isEmpty {
                let page = document.pages[i]
                guard let data = try? Data(contentsOf: folder(id).appendingPathComponent(inkFile(page.inkID))),
                      let ink = try? PropertyListDecoder().decode(Ink.self, from: data) else { continue }
                document.pages[i] = page.with(strokes: ink.strokes, inkID: page.inkID)
            }
            return document
        }
    }

    func delete(_ id: String) {
        queue.sync { try? files.removeItem(at: folder(id)) }
    }

    enum ImportError: LocalizedError {
        case unreadable, locked

        var errorDescription: String? {
            switch self {
            case .unreadable: return "This file could not be read as a PDF."
            case .locked: return "This PDF is password protected. Make an unlocked copy first."
            }
        }
    }

    /// Copies a PDF into a document's folder and returns its pages.
    func importPDF(_ url: URL, into id: String) throws -> [Page] {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let folder = self.folder(id)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = UUID().uuidString + ".pdf"
        let target = folder.appendingPathComponent(name)
        try files.copyItem(at: url, to: target)

        guard let pdf = CGPDFDocument(target as CFURL), pdf.numberOfPages > 0 else {
            try? files.removeItem(at: target)
            throw ImportError.unreadable
        }
        if !pdf.isUnlocked && !pdf.unlockWithUserPassword("") {
            try? files.removeItem(at: target)
            throw ImportError.locked
        }
        var pages: [Page] = []
        for i in 0..<pdf.numberOfPages {
            guard let page = pdf.page(at: i + 1) else { continue }
            let size = PageRenderer.displaySize(of: page)
            pages.append(Page(source: name, index: i, width: size.width, height: size.height))
        }
        if pages.isEmpty { throw ImportError.unreadable }
        return pages
    }
}
