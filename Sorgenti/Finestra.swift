import AppKit
import Symbols

extension NSToolbarItem.Identifier {
    static let alberoFile = Self("alberoFile")
    static let compila = Self("compila")
    static let esegui = Self("esegui")
    static let ferma = Self("ferma")
    static let scorciatoie = Self("scorciatoie")
}

/// Icona animata accanto allo stato della console.
enum IconaStato {
    case pronto, compila, esegue, ok, errore, avviso, fermo
    var simbolo: String {
        switch self {
        case .pronto: return "chevron.left.forwardslash.chevron.right"
        case .compila: return "hammer.fill"
        case .esegue: return "play.circle.fill"
        case .ok: return "checkmark.circle.fill"
        case .errore: return "xmark.octagon.fill"
        case .avviso: return "exclamationmark.triangle.fill"
        case .fermo: return "stop.circle.fill"
        }
    }
}

/// Vista piena di un colore del tema.
final class Sfondo: NSView {
    var colore: NSColor
    init(_ colore: NSColor) {
        self.colore = colore
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError("non usato") }
    override func draw(_ dirtyRect: NSRect) {
        colore.setFill()
        bounds.intersection(dirtyRect).fill()   // da macOS 14 dirtyRect può uscire dai bordi
    }
}

final class FinestraController: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSTextViewDelegate,
                                NSMenuItemValidation, NSToolbarItemValidation {
    let editor: EditorC
    private let colorazione = Colorazione()
    private let scrollEditor = NSScrollView()
    private let numeri: NumeriRiga
    /// Pannello in basso, come in VS Code: «Console» (dove girano i programmi) e «Terminale» (la shell).
    /// Tutte e due sono terminali veri.
    private let console = VistaTerminale(frame: NSRect(x: 0, y: 0, width: 600, height: 200))
    private let shell = VistaTerminale(frame: NSRect(x: 0, y: 0, width: 600, height: 200))
    private let schedaConsole = SchedaPannello("Console", simbolo: "play.rectangle")
    private let schedaTerminale = SchedaPannello("Terminale", simbolo: "terminal")
    private let bottonePulisci = NSButton()
    private var shellAvviata = false
    private let stato = NSTextField(labelWithString: "")
    private let simbolo = NSImageView()
    private let pannelloFile = PannelloFile(frame: NSRect(x: 0, y: 0, width: 240, height: 600))
    /// Colonna dei file (sidebar standard di macOS, traslucida) + editor e console.
    private let colonne = NSSplitViewController()
    private var voceFile: NSSplitViewItem!
    private let destra = Divisore()
    private var fileVisibili: Bool { !(voceFile?.isCollapsed ?? false) }
    /// C'è un programma in esecuzione nella console; `fermato` = l'hai fermato tu (⌘.).
    private var inEsecuzione = false
    private var fermato = false
    private let cache: URL

    init(documento: Documento) {
        cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("IDE C/\(UUID().uuidString)", isDirectory: true)

        // editor (TextKit 1, senza a capo automatico)
        let ts = NSTextStorage()
        let lm = NSLayoutManager()
        ts.addLayoutManager(lm)
        let tc = NSTextContainer(size: NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
        tc.widthTracksTextView = false
        lm.addTextContainer(tc)
        editor = EditorC(frame: NSRect(x: 0, y: 0, width: 800, height: 500), textContainer: tc)
        numeri = NumeriRiga(scrollView: scrollEditor, editor: editor)

        let finestra = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760),
                                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                backing: .buffered, defer: false)
        super.init(window: finestra)

        ts.delegate = colorazione
        preparaEditor()
        preparaConsole()
        preparaFinestra(finestra)
        editor.string = documento.testo
        numeri.aggiorna()
        pannelloFile.finestra = finestra
        pannelloFile.fileAttivo = documento.fileURL

        NotificationCenter.default.addObserver(self, selector: #selector(applicaFont),
                                               name: .dimensioneTesto, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("non usato") }

    deinit {
        console.terminate()
        shell.terminate()
        try? FileManager.default.removeItem(at: cache)
    }

    // MARK: - Costruzione

    private func preparaEditor() {
        let e = editor
        e.isRichText = false
        e.importsGraphics = false
        e.allowsUndo = true
        e.usesFindBar = true
        e.isIncrementalSearchingEnabled = true
        e.isAutomaticQuoteSubstitutionEnabled = false
        e.isAutomaticDashSubstitutionEnabled = false
        e.isAutomaticTextReplacementEnabled = false
        e.isAutomaticSpellingCorrectionEnabled = false
        e.isContinuousSpellCheckingEnabled = false
        e.isGrammarCheckingEnabled = false
        e.isAutomaticLinkDetectionEnabled = false
        e.isAutomaticDataDetectionEnabled = false
        e.isAutomaticTextCompletionEnabled = false
        e.smartInsertDeleteEnabled = false
        if #available(macOS 14.0, *) { e.inlinePredictionType = .no }
        if #available(macOS 15.0, *) { e.writingToolsBehavior = .none }
        e.textContainerInset = NSSize(width: 6, height: 10)
        e.isHorizontallyResizable = true
        e.isVerticallyResizable = true
        e.minSize = .zero
        e.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        e.autoresizingMask = [.width, .height]
        e.backgroundColor = Tema.editor
        e.insertionPointColor = Tema.cursore
        e.selectedTextAttributes = [.backgroundColor: Tema.selezione]
        e.delegate = self
        applicaFontEditor()

        scrollEditor.documentView = e
        scrollEditor.hasVerticalScroller = true
        scrollEditor.hasHorizontalScroller = true
        scrollEditor.autohidesScrollers = true
        scrollEditor.borderType = .noBorder
        scrollEditor.backgroundColor = Tema.editor
        scrollEditor.verticalRulerView = numeri
        scrollEditor.hasVerticalRuler = true
        scrollEditor.rulersVisible = true
        scrollEditor.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification,
                                               object: scrollEditor.contentView, queue: .main) { [weak self] _ in
            self?.numeri.needsDisplay = true
        }
    }

    private func preparaConsole() {
        console.suRiga = { [weak self] n, c in self?.vaiAllaRiga(n, colonna: c) }
        console.suFine = { [weak self] st in self?.finitoProgramma(st) }
        shell.suFine = { [weak self] _ in
            self?.shell.scrivi("\n\u{1b}[2mTerminale chiuso. Premi Invio per aprirne un altro.\u{1b}[0m\n")
            self?.shell.aspettaInvioPerRipartire()
        }
        shell.suRiavvio = { [weak self] in self?.avviaShell() }
        console.scrivi("\u{1b}[2mQui compaiono gli errori e girano i tuoi programmi (⌘R). Scrivi l'input direttamente qui.\u{1b}[0m\n")

        schedaConsole.target = self
        schedaConsole.action = #selector(mostraConsole(_:))
        schedaConsole.toolTip = "Dove girano i programmi (⌘R)"
        schedaTerminale.target = self
        schedaTerminale.action = #selector(mostraTerminale(_:))
        schedaTerminale.toolTip = "Una shell nella cartella del file (⌘J)"
        schedaConsole.selezionata = true

        bottonePulisci.image = NSImage(systemSymbolName: "trash", accessibilityDescription: "Pulisci")
        bottonePulisci.symbolConfiguration = .init(pointSize: 12, weight: .regular)
        bottonePulisci.isBordered = false
        bottonePulisci.contentTintColor = Tema.tenue
        bottonePulisci.toolTip = "Pulisci"
        bottonePulisci.target = self
        bottonePulisci.action = #selector(pulisciPannello(_:))

        stato.textColor = Tema.tenue
        stato.lineBreakMode = .byTruncatingTail
        stato.wantsLayer = true
        stato.font = .systemFont(ofSize: 12, weight: .medium)
        stato.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        simbolo.symbolConfiguration = .init(pointSize: 13, weight: .semibold)
        simbolo.image = NSImage(systemSymbolName: IconaStato.pronto.simbolo, accessibilityDescription: nil)
        simbolo.isHidden = true          // compare solo quando compili o esegui
        simbolo.contentTintColor = Tema.tenue
    }

    private func preparaFinestra(_ finestra: NSWindow) {
        // pannello in basso: schede Console / Terminale, stato, cestino; sotto il terminale scelto
        let pannello = Sfondo(Tema.pannello)
        let linea = Linea()
        let divisorio = Linea()
        let corpo = Sfondo(Tema.editor)
        for v in [schedaConsole, schedaTerminale, divisorio, simbolo, stato, bottonePulisci, linea, corpo] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            pannello.addSubview(v)
        }
        for t in [console, shell] {
            t.translatesAutoresizingMaskIntoConstraints = false
            corpo.addSubview(t)
            NSLayoutConstraint.activate([
                t.topAnchor.constraint(equalTo: corpo.topAnchor, constant: 6),
                t.leadingAnchor.constraint(equalTo: corpo.leadingAnchor, constant: 10),
                t.trailingAnchor.constraint(equalTo: corpo.trailingAnchor, constant: -4),
                t.bottomAnchor.constraint(equalTo: corpo.bottomAnchor, constant: -4),
            ])
        }
        shell.isHidden = true
        NSLayoutConstraint.activate([
            schedaConsole.topAnchor.constraint(equalTo: pannello.topAnchor),
            schedaConsole.leadingAnchor.constraint(equalTo: pannello.leadingAnchor, constant: 8),
            schedaConsole.heightAnchor.constraint(equalToConstant: 32),
            schedaTerminale.topAnchor.constraint(equalTo: pannello.topAnchor),
            schedaTerminale.leadingAnchor.constraint(equalTo: schedaConsole.trailingAnchor, constant: 2),
            schedaTerminale.heightAnchor.constraint(equalToConstant: 32),
            divisorio.leadingAnchor.constraint(equalTo: schedaTerminale.trailingAnchor, constant: 10),
            divisorio.centerYAnchor.constraint(equalTo: schedaConsole.centerYAnchor),
            divisorio.widthAnchor.constraint(equalToConstant: 1),
            divisorio.heightAnchor.constraint(equalToConstant: 14),
            simbolo.leadingAnchor.constraint(equalTo: divisorio.trailingAnchor, constant: 12),
            simbolo.centerYAnchor.constraint(equalTo: schedaConsole.centerYAnchor),
            simbolo.widthAnchor.constraint(equalToConstant: 16),
            simbolo.heightAnchor.constraint(equalToConstant: 16),
            stato.leadingAnchor.constraint(equalTo: simbolo.trailingAnchor, constant: 7),
            stato.centerYAnchor.constraint(equalTo: schedaConsole.centerYAnchor),
            stato.trailingAnchor.constraint(lessThanOrEqualTo: bottonePulisci.leadingAnchor, constant: -10),
            bottonePulisci.trailingAnchor.constraint(equalTo: pannello.trailingAnchor, constant: -12),
            bottonePulisci.centerYAnchor.constraint(equalTo: schedaConsole.centerYAnchor),
            bottonePulisci.widthAnchor.constraint(equalToConstant: 20),
            bottonePulisci.heightAnchor.constraint(equalToConstant: 20),
            linea.topAnchor.constraint(equalTo: schedaConsole.bottomAnchor),
            linea.leadingAnchor.constraint(equalTo: pannello.leadingAnchor),
            linea.trailingAnchor.constraint(equalTo: pannello.trailingAnchor),
            linea.heightAnchor.constraint(equalToConstant: 1),
            corpo.topAnchor.constraint(equalTo: linea.bottomAnchor),
            corpo.leadingAnchor.constraint(equalTo: pannello.leadingAnchor),
            corpo.trailingAnchor.constraint(equalTo: pannello.trailingAnchor),
            corpo.bottomAnchor.constraint(equalTo: pannello.bottomAnchor),
            pannello.heightAnchor.constraint(greaterThanOrEqualToConstant: 120),
            scrollEditor.heightAnchor.constraint(greaterThanOrEqualToConstant: 120),
            scrollEditor.widthAnchor.constraint(greaterThanOrEqualToConstant: 320),
        ])
        for v in [scrollEditor, pannello, destra] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
        }

        destra.isVertical = false
        destra.dividerStyle = .thin
        destra.addArrangedSubview(scrollEditor)
        destra.addArrangedSubview(pannello)
        destra.setHoldingPriority(.init(240), forSubviewAt: 0)
        destra.setHoldingPriority(.init(260), forSubviewAt: 1)

        // a destra: editor e console, sotto la barra in alto (la colonna dei file invece arriva fino in cima)
        let lato = Sfondo(Tema.pannello)
        lato.addSubview(destra)
        NSLayoutConstraint.activate([
            destra.topAnchor.constraint(equalTo: lato.safeAreaLayoutGuide.topAnchor),
            destra.leadingAnchor.constraint(equalTo: lato.leadingAnchor),
            destra.trailingAnchor.constraint(equalTo: lato.trailingAnchor),
            destra.bottomAnchor.constraint(equalTo: lato.bottomAnchor),
            lato.widthAnchor.constraint(greaterThanOrEqualToConstant: 360),
        ])
        let vcContenuto = NSViewController()
        vcContenuto.view = lato
        let vcFile = NSViewController()
        vcFile.view = pannelloFile

        // la colonna dei file è una «sidebar» vera: traslucida (si vede lo sfondo dietro), alta fino in cima,
        // si apre e chiude con l'animazione di sistema
        voceFile = NSSplitViewItem(sidebarWithViewController: vcFile)
        voceFile.minimumThickness = 170
        voceFile.maximumThickness = 420
        voceFile.canCollapse = true
        voceFile.isCollapsed = UserDefaults.standard.bool(forKey: "alberoNascosto")
        let voceContenuto = NSSplitViewItem(viewController: vcContenuto)
        voceContenuto.minimumThickness = 360
        colonne.addSplitViewItem(voceFile)
        colonne.addSplitViewItem(voceContenuto)

        finestra.contentViewController = colonne
        finestra.setContentSize(NSSize(width: 1180, height: 760))
        finestra.delegate = self
        finestra.minSize = NSSize(width: 640, height: 420)
        finestra.tabbingMode = .preferred
        finestra.tabbingIdentifier = "IDEC"
        finestra.initialFirstResponder = editor
        finestra.center()

        let barra = NSToolbar(identifier: "IDEC.barra")
        barra.delegate = self
        barra.displayMode = .iconOnly
        finestra.toolbar = barra
        finestra.toolbarStyle = .unified

        posizionaDivisori()
        DispatchQueue.main.async { [weak self] in self?.posizionaDivisori() }
    }

    private func posizionaDivisori() {
        colonne.splitView.layoutSubtreeIfNeeded()
        if fileVisibili, pannelloFile.frame.width < 200 { colonne.splitView.setPosition(250, ofDividerAt: 0) }
        destra.layoutSubtreeIfNeeded()
        let altezza = destra.bounds.height > 300 ? destra.bounds.height : (window?.contentLayoutRect.height ?? 700)
        destra.setPosition(altezza - 250, ofDividerAt: 0)
    }

    // MARK: - Caratteri

    private func applicaFontEditor() {
        let f = Impostazioni.font
        colorazione.font = f
        editor.font = f
        editor.typingAttributes = [.font: f, .foregroundColor: Tema.testo,
                                   .paragraphStyle: Impostazioni.paragrafo(f)]
        editor.defaultParagraphStyle = Impostazioni.paragrafo(f)
        if let ts = editor.textStorage { colorazione.colora(ts) }
    }

    @objc private func applicaFont() {
        applicaFontEditor()
        numeri.aggiorna()
    }

    @objc func ingrandisci(_ sender: Any?) { Impostazioni.dimensione += 1 }
    @objc func rimpicciolisci(_ sender: Any?) { Impostazioni.dimensione -= 1 }
    @objc func dimensioneNormale(_ sender: Any?) { Impostazioni.dimensione = Impostazioni.dimensioneNormale }

    // MARK: - Albero dei file

    /// Apre o chiude la colonna dei file con l'animazione di sistema (⇧⌘S o ⌘1).
    @objc func mostraNascondiFile(_ sender: Any?) {
        let chiudi = fileVisibili
        UserDefaults.standard.set(chiudi, forKey: "alberoNascosto")
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.25
            c.allowsImplicitAnimation = true
            voceFile.animator().isCollapsed = chiudi
        }
    }

    @objc func nuovoFileNelProgetto(_ sender: Any?) {
        if !fileVisibili { mostraNascondiFile(nil) }
        pannelloFile.nuovoFile(nil)
    }

    @objc func nuovaCartellaNelProgetto(_ sender: Any?) {
        if !fileVisibili { mostraNascondiFile(nil) }
        pannelloFile.nuovaCartella(nil)
    }

    @objc func scegliCartellaProgetto(_ sender: Any?) { pannelloFile.scegliRadice(nil) }

    private let puntinoScheda = Puntino()

    /// Puntino sulla scheda della finestra quando il file ha modifiche non salvate.
    func aggiornaPuntino() {
        guard let w = window, let doc = document as? Documento else { return }
        if doc.isDocumentEdited {
            if w.tab.accessoryView !== puntinoScheda {
                puntinoScheda.toolTip = "Modifiche non ancora salvate"
                puntinoScheda.isHidden = true
                w.tab.accessoryView = puntinoScheda
            }
            puntinoScheda.mostra(true)
            w.tab.toolTip = "\(doc.displayName ?? "") — modifiche non salvate"
        } else {
            puntinoScheda.mostra(false)
            w.tab.toolTip = doc.displayName
        }
    }

    func aggiornaFileAttivo() {
        pannelloFile.fileAttivo = (document as? Documento)?.fileURL
    }

    func windowDidBecomeKey(_ notification: Notification) { aggiornaFileAttivo() }

    // MARK: - Documento

    func ricarica() {
        guard let doc = document as? Documento else { return }
        editor.fineSessione()
        editor.string = doc.testo
        numeri.aggiorna()
    }

    func textDidChange(_ notification: Notification) {
        if (notification.object as? NSTextView) === editor { numeri.aggiorna() }
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        if (notification.object as? NSTextView) === editor { numeri.needsDisplay = true }
    }

    func windowWillClose(_ notification: Notification) {
        console.terminate()
        shell.terminate()
    }

    // MARK: - Barra in alto

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.alberoFile, .sidebarTrackingSeparator, .flexibleSpace, .compila, .esegui, .ferma, .space, .scorciatoie]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: id)
        let dati: (String, String, String, Selector, AnyObject?)
        switch id {
        case .alberoFile: dati = ("File", "sidebar.left", "Mostra o nascondi i file (⇧⌘S)", #selector(mostraNascondiFile(_:)), self)
        case .compila: dati = ("Compila", "hammer", "Compila e mostra gli errori (⌘B)", #selector(compila(_:)), self)
        case .esegui: dati = ("Esegui", "play.fill", "Compila ed esegui (⌘R)", #selector(esegui(_:)), self)
        case .ferma: dati = ("Ferma", "stop.fill", "Ferma il programma (⌘.)", #selector(ferma(_:)), self)
        case .scorciatoie:
            dati = ("Scorciatoie", "keyboard", "Elenco delle scorciatoie (⌘K)",
                    #selector(AppDelegate.mostraScorciatoie(_:)), NSApp.delegate as AnyObject?)
        default: return nil
        }
        item.label = dati.0
        item.paletteLabel = dati.0
        item.image = NSImage(systemSymbolName: dati.1, accessibilityDescription: dati.0)
        item.toolTip = dati.2
        item.action = dati.3
        item.target = dati.4
        item.isBordered = true
        return item
    }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool { valida(item.action) }
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(mostraNascondiFile(_:)) {
            item.title = fileVisibili ? "Nascondi i file" : "Mostra i file"
        }
        return valida(item.action)
    }

    private func valida(_ azione: Selector?) -> Bool {
        switch azione {
        case #selector(ferma(_:)), #selector(fineInput(_:)): return inEsecuzione
        default: return true
        }
    }

    // MARK: - Compila ed esegui

    @objc func compila(_ sender: Any?) { avvia(eseguire: false) }
    @objc func esegui(_ sender: Any?) { avvia(eseguire: true) }

    @objc func ferma(_ sender: Any?) {
        guard inEsecuzione else { return }
        fermato = true
        console.terminate()
    }

    /// Come Ctrl+D nel Terminale: il programma legge EOF.
    @objc func fineInput(_ sender: Any?) {
        guard inEsecuzione else { return }
        console.manda("\u{04}")
    }

    private func avvia(eseguire: Bool) {
        guard let doc = document as? Documento else { return }
        let nome = doc.fileURL?.lastPathComponent ?? "programma.c"
        guard nome.lowercased().hasSuffix(".c") else {
            impostaStato("Si compila solo un file .c: apri il file .c e compila quello.", colore: Tema.avviso, icona: .avviso)
            NSSound.beep()
            return
        }
        if doc.fileURL != nil, doc.isDocumentEdited { doc.save(nil) }
        if inEsecuzione {
            fermato = true
            console.terminate()
        }
        mostraScheda(console)

        let cartella = doc.fileURL?.deletingLastPathComponent() ?? Impostazioni.cartellaProgrammi
        let testo = editor.string
        let cache = self.cache
        console.pulisci()
        impostaStato("Compilo \(nome)…", colore: Tema.tenue, icona: .compila)

        DispatchQueue.global(qos: .userInitiated).async {
            let r = Compilatore.compila(testo: testo, nome: nome, cache: cache, include: cartella)
            DispatchQueue.main.async { [weak self] in
                self?.finitaCompilazione(r, nome: nome, cartella: cartella, eseguire: eseguire)
            }
        }
    }

    private static let rigaClang = try! NSRegularExpression(
        pattern: #"^[^:\n]+:(\d+):(\d+): (fatal error|error|warning|note):"#)

    /// Codici ANSI per colorare il testo nel terminale.
    private enum ANSI {
        static let fine = "\u{1b}[0m", tenue = "\u{1b}[2m", grassetto = "\u{1b}[1m"
        static let rosso = "\u{1b}[31m", verde = "\u{1b}[32m", giallo = "\u{1b}[33m", blu = "\u{1b}[34m"
        /// Link cliccabile (OSC 8) verso una riga del file.
        static func link(riga: Int, colonna: Int, _ testo: String) -> String {
            "\u{1b}]8;;ide-c://riga/\(riga)/\(colonna)\u{1b}\\" + testo + "\u{1b}]8;;\u{1b}\\"
        }
    }

    private func finitaCompilazione(_ r: RisultatoCompilazione, nome: String, cartella: URL, eseguire: Bool) {
        var errori = 0, avvisi = 0
        var segni: [Int: Bool] = [:]
        var uscita = ""
        for riga in r.uscita.components(separatedBy: "\n") where !riga.isEmpty {
            let ns = riga as NSString
            if let m = FinestraController.rigaClang.firstMatch(in: riga, range: NSRange(location: 0, length: ns.length)),
               let n = Int(ns.substring(with: m.range(at: 1))) {
                let c = Int(ns.substring(with: m.range(at: 2))) ?? 1
                let colore: String
                switch ns.substring(with: m.range(at: 3)) {
                case "warning":
                    avvisi += 1
                    if segni[n] == nil { segni[n] = false }
                    colore = ANSI.giallo
                case "note":
                    colore = ANSI.tenue
                default:
                    errori += 1
                    segni[n] = true
                    colore = ANSI.grassetto + ANSI.rosso
                }
                uscita += colore + ANSI.link(riga: n, colonna: c, riga) + ANSI.fine + "\n"
            } else if let barra = riga.firstIndex(of: "|"),
                      riga[..<barra].allSatisfy({ $0 == " " || $0.isNumber }) {
                // clang cita il codice così:  «  4 |     int x = 3»  e sotto  «    |             ^»
                let numero = riga[..<barra].trimmingCharacters(in: .whitespaces)
                let resto = String(riga[riga.index(after: barra)...])
                let gutter = ANSI.tenue + String(riga[...barra]) + ANSI.fine
                if numero.isEmpty {
                    uscita += gutter + ANSI.verde + ANSI.grassetto + resto + ANSI.fine + "\n"   // ^~~~ e il suggerimento
                } else {
                    uscita += gutter + resto + "\n"                                           // la riga di codice citata
                }
            } else if riga.trimmingCharacters(in: .whitespaces).allSatisfy({ "^~ ".contains($0) }) {
                uscita += ANSI.verde + ANSI.grassetto + riga + ANSI.fine + "\n"
            } else if riga.hasPrefix(" ") {
                uscita += riga + "\n"
            } else {
                uscita += ANSI.tenue + riga + ANSI.fine + "\n"
            }
        }
        console.scrivi(uscita)
        numeri.segni = segni

        if !r.ok {
            let parti = [errori > 0 ? "\(errori) \(errori == 1 ? "errore" : "errori")" : "errori",
                         avvisi > 0 ? "\(avvisi) \(avvisi == 1 ? "avviso" : "avvisi")" : nil].compactMap { $0 }
            impostaStato("Non compila: " + parti.joined(separator: ", ") + ". Clicca un errore per andare alla riga.",
                         colore: Tema.errore, icona: .errore)
            return
        }
        let avvisiTesto = avvisi > 0 ? " (\(avvisi) \(avvisi == 1 ? "avviso" : "avvisi"))" : ""
        guard eseguire else {
            if avvisi == 0 { console.scrivi(ANSI.verde + "Compilato senza errori." + ANSI.fine + "\n") }
            impostaStato("Compilato" + avvisiTesto, colore: avvisi > 0 ? Tema.avviso : Tema.bene,
                         icona: avvisi > 0 ? .avviso : .ok)
            return
        }
        lancia(r.eseguibile, nome: nome, cartella: cartella, avvisi: avvisiTesto)
    }

    private func lancia(_ eseguibile: URL, nome: String, cartella: URL, avvisi: String) {
        if avvisi.isEmpty { console.pulisci() } else { console.scrivi("\n") }
        console.scrivi(ANSI.tenue + "▶︎ " + nome + ANSI.fine + "\n")
        fermato = false
        inEsecuzione = true
        console.avvia(eseguibile.path, nomeProcesso: (nome as NSString).deletingPathExtension, cartella: cartella.path)
        impostaStato("In esecuzione" + avvisi + ": scrivi l'input direttamente nella console. ⌘. per fermare.",
                     colore: Tema.infoBlu, icona: .esegue)
        window?.toolbar?.validateVisibleItems()
        window?.makeFirstResponder(console)
    }

    private func finitoProgramma(_ st: Int32?) {
        guard inEsecuzione else { return }
        inEsecuzione = false
        let messaggio: String
        var coloreStato = Tema.bene
        var icona = IconaStato.ok
        var ansi = ANSI.tenue
        switch (fermato, FineProcesso(st)) {
        case (true, _):
            messaggio = "Processo fermato"
            coloreStato = Tema.tenue
            icona = .fermo
        case (_, .segnale(SIGINT)):
            messaggio = "Processo interrotto (Ctrl+C)"
            coloreStato = Tema.tenue
            icona = .fermo
        case (_, .segnale(let s)):
            switch s {
            case SIGSEGV, SIGBUS: messaggio = "Il programma si è bloccato: accesso a memoria non valida (segmentation fault)"
            case SIGFPE: messaggio = "Il programma si è bloccato: errore di calcolo (divisione per zero?)"
            case SIGABRT: messaggio = "Il programma si è interrotto (abort)"
            case SIGILL, SIGTRAP: messaggio = "Il programma si è bloccato: istruzione non valida"
            default: messaggio = "Il programma si è bloccato (segnale \(s))"
            }
            coloreStato = Tema.errore
            icona = .errore
            ansi = ANSI.rosso
        case (_, .uscito(let c)):
            messaggio = "Processo terminato con codice di uscita \(c)"
            if c != 0 { coloreStato = Tema.avviso; icona = .avviso; ansi = ANSI.giallo }
        case (_, .sconosciuto):
            messaggio = "Il programma non è partito"
            coloreStato = Tema.errore
            icona = .errore
            ansi = ANSI.rosso
        }
        fermato = false
        console.scrivi(ANSI.fine + "\n" + ansi + messaggio + ANSI.fine + "\n")
        impostaStato(messaggio, colore: coloreStato, icona: icona)
        window?.toolbar?.validateVisibleItems()
    }

    // MARK: - Pannello in basso

    @objc func mostraConsole(_ sender: Any?) { mostraScheda(console, fuoco: true) }

    /// Apre la scheda Terminale (la shell parte la prima volta, nella cartella del file).
    @objc func mostraTerminale(_ sender: Any?) {
        if !shellAvviata { avviaShell() }
        mostraScheda(shell, fuoco: true)
    }

    /// ⌘J (o ⌃`): come in VS Code, porta al terminale; se ci sei già, torna all'editor.
    @objc func alternaTerminale(_ sender: Any?) {
        if !shell.isHidden, window?.firstResponder === shell {
            window?.makeFirstResponder(editor)
        } else {
            mostraTerminale(nil)
        }
    }

    /// Apre il terminale in una cartella (dal menu dell'albero dei file).
    func apriTerminale(in cartella: URL) {
        if !shellAvviata {
            avviaShell(in: cartella)
        } else {
            shell.manda("cd " + virgolette(cartella.path) + "\r")
        }
        mostraScheda(shell, fuoco: true)
    }

    private func virgolette(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    private func avviaShell(in cartella: URL? = nil) {
        let doc = document as? Documento
        let dove = cartella ?? doc?.fileURL?.deletingLastPathComponent() ?? Progetto.radice
        let percorso = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        shellAvviata = true
        // «-zsh»: shell di login, carica PATH e impostazioni come il Terminale di macOS
        shell.avvia(percorso, nomeProcesso: "-" + (percorso as NSString).lastPathComponent, cartella: dove.path)
    }

    private func mostraScheda(_ t: VistaTerminale, fuoco: Bool = false) {
        console.isHidden = t !== console
        shell.isHidden = t !== shell
        schedaConsole.selezionata = t === console
        schedaTerminale.selezionata = t === shell
        if fuoco { window?.makeFirstResponder(t) }
    }

    @objc func pulisciPannello(_ sender: Any?) {
        if shell.isHidden {
            console.pulisci()
        } else {
            shell.pulisci()
            if shell.inCorso { shell.manda("\u{0c}") }   // Ctrl+L: la shell ridisegna il prompt
        }
    }

    // MARK: - Stato

    private func impostaStato(_ testo: String, colore: NSColor, icona: IconaStato) {
        // il testo cambia con una breve dissolvenza
        let dissolvenza = CATransition()
        dissolvenza.type = .fade
        dissolvenza.duration = 0.2
        stato.layer?.add(dissolvenza, forKey: "testo")
        stato.stringValue = testo
        stato.textColor = colore
        stato.toolTip = testo
        simbolo.isHidden = false

        // l'icona si trasforma; pulsa mentre lavora, rimbalza quando ha finito
        guard let immagine = NSImage(systemSymbolName: icona.simbolo, accessibilityDescription: nil) else { return }
        simbolo.contentTintColor = colore
        if #available(macOS 14.0, *) {
            simbolo.removeAllSymbolEffects()
            simbolo.setSymbolImage(immagine, contentTransition: .replace)
            switch icona {
            case .compila, .esegue: simbolo.addSymbolEffect(.pulse, options: .repeating)
            case .ok, .errore, .avviso: simbolo.addSymbolEffect(.bounce, options: .nonRepeating)
            default: break
            }
        } else {
            simbolo.image = immagine
        }
    }

    private func vaiAllaRiga(_ n: Int, colonna: Int) {
        let ns = editor.string as NSString
        var riga = 1, i = 0
        while riga < n, i < ns.length {
            i = NSMaxRange(ns.lineRange(for: NSRange(location: i, length: 0)))
            riga += 1
        }
        let lr = ns.lineRange(for: NSRange(location: min(i, ns.length), length: 0))
        let cursore = min(lr.location + max(0, colonna - 1), NSMaxRange(lr))
        window?.makeFirstResponder(editor)
        editor.setSelectedRange(NSRange(location: cursore, length: 0))
        editor.scrollRangeToVisible(lr)
        if lr.length > 0 { editor.showFindIndicator(for: lr) }
    }
}

/// Scheda del pannello in basso («Console», «Terminale»): icona e nome, sottolineata quando è quella aperta.
final class SchedaPannello: NSButton {
    var selezionata = false { didSet { aggiorna() } }
    private let nome: String

    init(_ nome: String, simbolo: String) {
        self.nome = nome
        super.init(frame: .zero)
        isBordered = false
        image = NSImage(systemSymbolName: simbolo, accessibilityDescription: nome)
        symbolConfiguration = .init(pointSize: 11, weight: .semibold)
        imagePosition = .imageLeading
        imageHugsTitle = true
        setButtonType(.momentaryChange)
        aggiorna()
    }

    required init?(coder: NSCoder) { fatalError("non usato") }

    override var intrinsicContentSize: NSSize {
        let s = super.intrinsicContentSize
        return NSSize(width: s.width + 20, height: 32)
    }

    private func aggiorna() {
        let colore = selezionata ? Tema.testoPannello : Tema.tenue
        attributedTitle = NSAttributedString(string: " " + nome, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: colore])
        contentTintColor = colore
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard selezionata else { return }
        Tema.lampo.setFill()
        NSBezierPath(roundedRect: NSRect(x: 8, y: isFlipped ? bounds.maxY - 2 : 0, width: bounds.width - 16, height: 2),
                     xRadius: 1, yRadius: 1).fill()
    }
}
