import AppKit
import SwiftTerm

/// Un terminale vero (emulatore xterm di SwiftTerm, come quello di VS Code): colori, cursore, Ctrl+C,
/// programmi a schermo intero. Usa il carattere e i colori del tema di IDE C e li aggiorna quando cambiano.
final class VistaTerminale: LocalProcessTerminalView {
    /// Clic su un link «ide-c://riga/N/C» (gli errori del compilatore).
    var suRiga: ((Int, Int) -> Void)?
    /// Il processo è finito. `stato` è quello di waitpid (nil se non si è potuto avviare).
    var suFine: ((Int32?) -> Void)?
    /// La shell è finita e aspetta Invio per ripartire.
    var suRiavvio: (() -> Void)?
    private var attendeInvio = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        linkHighlightMode = .hover
        optionAsMetaKey = false          // ⌥ scrive i caratteri speciali della tastiera italiana ({ } [ ] @ #)
        applicaTema()
        NotificationCenter.default.addObserver(self, selector: #selector(applicaTema), name: .dimensioneTesto, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("non usato") }

    var inCorso: Bool { process?.running ?? false }

    // MARK: Aspetto

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applicaTema()
    }

    /// I colori del tema sono «dinamici»: qui si fissano quelli dell'aspetto attuale (chiaro o scuro).
    @objc func applicaTema() {
        font = Impostazioni.fontTerminale(max(9, Impostazioni.dimensione - 1))
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let fisso = { (c: NSColor) in c.usingColorSpace(.sRGB) ?? c }
            nativeBackgroundColor = fisso(Tema.editor)
            nativeForegroundColor = fisso(Tema.testo)
            caretColor = fisso(Tema.cursore)
            selectedTextBackgroundColor = fisso(Tema.selezione)
        }
        let scuro = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        installColors((scuro ? VistaTerminale.paletteScura : VistaTerminale.paletteChiara).map {
            Color(red8: UInt16(($0 >> 16) & 0xFF), green8: UInt16(($0 >> 8) & 0xFF), blue8: UInt16($0 & 0xFF))
        })
    }

    /// I 16 colori ANSI dei temi JetBrains: «Dark» e «IntelliJ Light» (nero, rosso, verde, giallo, blu, viola,
    /// azzurro, bianco, poi le versioni chiare).
    static let paletteScura: [UInt32] = [
        0x1E1F22, 0xF75464, 0x5FB865, 0xD6AE58, 0x548AF7, 0xC77DBB, 0x2AACB8, 0xBCBEC4,
        0x6F737A, 0xFF7B87, 0x73D17A, 0xF2C55C, 0x7AA6FF, 0xE09FD6, 0x4FC9D4, 0xFFFFFF,
    ]
    static let paletteChiara: [UInt32] = [
        0x080808, 0xD13B3B, 0x208A3C, 0x9E6A00, 0x2E6BE6, 0x9E3DB3, 0x0E8A8A, 0x6C707E,
        0x5A5D63, 0xE55757, 0x2FA34A, 0xB07A00, 0x3574F0, 0xB64DC2, 0x16A0A0, 0x000000,
    ]

    // MARK: Avvio e testo

    /// Avvia un programma o una shell. Le variabili d'ambiente sono quelle di un terminale xterm a 256 colori.
    func avvia(_ eseguibile: String, nomeProcesso: String? = nil, cartella: String) {
        attendeInvio = false
        var ambiente = Terminal.getEnvironmentVariables(termName: "xterm-256color", trueColor: true)
        let sistema = ProcessInfo.processInfo.environment
        ambiente.append("PATH=" + (sistema["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"))
        ambiente.append("TERM_PROGRAM=IDE-C")
        if let s = sistema["SHELL"] { ambiente.append("SHELL=" + s) }
        startProcess(executable: eseguibile, args: [], environment: ambiente, execName: nomeProcesso,
                     currentDirectory: cartella)
    }

    /// Scrive a video (non al programma). Accetta i codici ANSI dei colori.
    func scrivi(_ testo: String) {
        feed(text: testo.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n"))
    }

    /// Manda al programma, come se fosse scritto sulla tastiera.
    func manda(_ testo: String) { send(txt: testo) }

    /// Pulisce lo schermo e la cronologia.
    func pulisci() {
        feed(text: "\u{1b}[H\u{1b}[2J\u{1b}[3J")
    }

    /// Finita la shell, Invio la fa ripartire.
    func aspettaInvioPerRipartire() { attendeInvio = true }

    override func send(source: TerminalView, data: ArraySlice<UInt8>) {
        if attendeInvio, !inCorso {
            if data.contains(13) { attendeInvio = false; suRiavvio?() }
            return
        }
        super.send(source: source, data: data)
    }

    override func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        // ide-c://riga/12/5 → riga 12, colonna 5
        if link.hasPrefix("ide-c://riga/") {
            let parti = link.dropFirst("ide-c://riga/".count).split(separator: "/")
            if let n = parti.first.flatMap({ Int($0) }) {
                suRiga?(n, parti.count > 1 ? Int(parti[1]) ?? 1 : 1)
            }
            return
        }
        super.requestOpenLink(source: source, link: link, params: params)
    }

    // MARK: Fine del processo

    override func processTerminated(_ source: LocalProcess, exitCode: Int32?) {
        super.processTerminated(source, exitCode: exitCode)
        DispatchQueue.main.async { [weak self] in self?.suFine?(exitCode) }
    }
}

/// Come è finito un processo, dallo stato di waitpid.
enum FineProcesso {
    case uscito(Int32)
    case segnale(Int32)
    case sconosciuto

    init(_ stato: Int32?) {
        guard let s = stato else { self = .sconosciuto; return }
        let segnale = s & 0x7F
        if segnale == 0 { self = .uscito((s >> 8) & 0xFF) }
        else if segnale != 0x7F { self = .segnale(segnale) }
        else { self = .sconosciuto }
    }
}
