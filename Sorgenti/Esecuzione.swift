import Foundation

struct ErroreIDE: LocalizedError {
    let messaggio: String
    var errorDescription: String? { messaggio }
}

// MARK: - Compilazione con clang

struct RisultatoCompilazione {
    let ok: Bool
    let uscita: String
    let eseguibile: URL
}

enum Compilatore {
    /// Opzioni passate a clang, prese dalle Impostazioni (standard del C, avvisi).
    static var opzioni: [String] {
        ["-std=" + Impostazioni.standardC, "-fno-color-diagnostics"]
            + (Impostazioni.avvisi ? ["-Wall"] : [])
            + (Impostazioni.pedantico ? ["-pedantic"] : [])
    }

    /// Compila una copia del testo nella cartella `cache` (fuori dal vault).
    /// `include` è la cartella del file vero, per i #include "…" dei tuoi .h.
    static func compila(testo: String, nome: String, cache: URL, include: URL) -> RisultatoCompilazione {
        let eseguibile = cache.appendingPathComponent((nome as NSString).deletingPathExtension)
        do {
            try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
            try testo.write(to: cache.appendingPathComponent(nome), atomically: true, encoding: .utf8)
        } catch {
            return RisultatoCompilazione(ok: false, uscita: "Non riesco a preparare il file: \(error.localizedDescription)",
                                         eseguibile: eseguibile)
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/clang")
        p.arguments = opzioni + ["-I", include.path, nome, "-o", eseguibile.lastPathComponent, "-lm"]
        p.currentDirectoryURL = cache
        let tubo = Pipe()
        p.standardOutput = tubo
        p.standardError = tubo
        do {
            try p.run()
        } catch {
            return RisultatoCompilazione(ok: false,
                uscita: "clang non trovato. Installa gli strumenti da Terminale con:  xcode-select --install",
                eseguibile: eseguibile)
        }
        let dati = tubo.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return RisultatoCompilazione(ok: p.terminationStatus == 0,
                                     uscita: String(decoding: dati, as: UTF8.self), eseguibile: eseguibile)
    }
}

// L'esecuzione dei programmi è in Terminale.swift: girano in un terminale vero (SwiftTerm).
