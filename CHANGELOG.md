# Novità

Ogni versione ha la sua sezione `## <versione>`: `Script/crea-dmg.sh --carica` la usa come testo della release su GitHub.

## 1.1
- **Terminale vero** nel pannello in basso, come in VS Code (motore SwiftTerm): colori ANSI, cursore,
  <kbd>Ctrl</kbd>+<kbd>C</kbd>, <kbd>Ctrl</kbd>+<kbd>D</kbd>, programmi a schermo intero. L'input si scrive direttamente nella console.
- Nuova scheda **Terminale** con la tua shell nella cartella del file (<kbd>⌘</kbd><kbd>J</kbd>); dal menu dell'albero «Apri nel terminale».
- Gli errori del compilatore sono colorati come in CLion (riga di codice, `^` e suggerimento in verde) e restano cliccabili.
- Impostazione «Terminale» per il carattere: di base una Nerd Font se è installata (icone di Powerlevel10k).
- All'avvio si cancellano gli eseguibili vecchi rimasti in cache.

## 1.0
Prima versione.

- Editor con i colori di CLion (scuro e chiaro), numeri di riga e riga corrente evidenziata.
- 69 scorciatoie con <kbd>Tab</kbd> per `main`, `printf`, `scanf`, cicli, funzioni, `struct`, memoria e file, con legenda (<kbd>⌘</kbd><kbd>K</kbd>).
- Compila (<kbd>⌘</kbd><kbd>B</kbd>) ed esegui (<kbd>⌘</kbd><kbd>R</kbd>) con la console integrata e l'input per `scanf`.
- Errori cliccabili e messaggi in italiano per i crash.
- Albero dei file con cartelle, trascinamento e Cestino.
- Chiusura automatica di parentesi, virgolette e commenti.
- Impostazioni: aspetto, carattere, dimensione del testo, standard del C, `-Wall` e `-pedantic`.
- Gira sui Mac Apple Silicon e Intel con macOS 13 o successivo.
