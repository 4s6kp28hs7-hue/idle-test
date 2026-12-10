# Idle Pro build 29 — test e bug

Sorgente testato: repo `idle-pro`, commit `25432e8` (= Release build-29, 8 dic 2026).
Ambiente: simulatore iPad Pro 13" (M4), iOS 26.2, runner GitHub `macos-15-intel` con Xcode 26, repo pubblico temporaneo `idle-test`.
Regola: qui si annotano soltanto i bug. Le correzioni si fanno tutte insieme alla fine dei test, partendo da questo file.

Legenda gravità: **A** = blocca o rovina il lavoro · **M** = fastidioso o sbagliato rispetto a VS Code · **B** = minore o cosmetico
Stato: `aperto` · `da verificare su iPad` (potrebbe dipendere dal simulatore) · `corretto in build N`

---

## BUG-001 — Numeri di riga e linee di indentazione spariscono sotto una certa riga
- **Gravità:** A · **Stato:** aperto — **causa confermata** (log DBG, notte 9→10 dic)
- **CAUSA (dai log):** il margine (`GutterView`) e le linee (`IndentGuideView`) sono viste figlie del text view, posizionate solo in `layoutSubviews()` con `y = contentOffset.y`. Durante la digitazione, a editor già scorso, a volte `layoutSubviews` gira mentre `contentOffset` vale **temporaneamente 0** (UIKit, mentre il testo e gli attributi cambiano). Il margine viene quindi messo a `y = 0`. Quando l'offset torna al valore vero (es. 242), `layoutSubviews` non viene rieseguito e il margine **resta in cima al documento**.
  - Log tipico: `GUTTER frame=(0, 0, 78, 892) off=(0, 242.5) visible=(0, -2, 556, 896) lines=1...43 total=54` → disegna le righe 1–43 nella parte alta del documento. Con l'editor scorso se ne vedono solo le ultime, e sotto la 43 non c'è più margine (è alto 892 punti, cioè 43 righe).
  - Su 175 ridisegni, il margine aveva `frame.y = 0` 123 volte; molti con l'offset diverso da 0.
- **CORREZIONE (da applicare a fine test):**
  1. In `CodeTextView` riposizionare margine e linee anche quando cambia l'offset: `override var contentOffset { didSet { positionOverlays() } }` (e su `bounds`), con `positionOverlays()` estratta da `layoutSubviews()`.
  2. In `GutterView.draw` e `IndentGuideView.draw` usare `tv.contentOffset.y` invece di `frame.minY`. Se differiscono, correggere il frame e ridisegnare al ciclo successivo.
  3. Verifica: rifare lo scenario qui sotto e controllare che nei log `frame.y == off.y` sempre.
- **Area:** Editor, margine (GutterView) e linee di indentazione (IndentGuideView)
- **Come si riproduce (riuscito 1 volta su 3):**
  1. In `main.py` scrivere un blocco con indentazione e un errore di sintassi in evidenza (Error Lens). Esempio:
     ```
     def f(x):
         if x > 0:
             return x
            return -x      ← indentazione sbagliata (vedi BUG-002) → SyntaxError
     for i in range(3):
         print(f(i))
     ```
  2. Sotto, scrivere a macchina 44 righe (`a1 = 1` … `a44 = 44`) finché l'editor scorre da solo verso il basso.
- **Risultato atteso:** ogni riga ha il suo numero e le sue linee di indentazione.
- **Risultato ottenuto:** con il file a 46–52 righe, numeri e linee di indentazione si fermano entrambi alla **riga 43**. Le righe 44–52 hanno il testo ma il margine è vuoto. Restano così anche dopo 2–3 secondi di pausa e dopo uno scroll su/giù.
  - Per un istante (subito dopo un tasto) il margine era giusto (fino a 52). Poi, dopo la ricolorazione al termine della digitazione, è tornato a fermarsi alla 43.
- **Non succede** con un file semplice di sole righe `aN = N`, senza blocchi né errori: numeri corretti fino a 51.
- **Prove:** screenshot `c38`, `c40`, `c42`, `c50`–`c53` (sessione del 9 dic). **Riprodotto di nuovo nel test notturno** (`b1_60`: numeri fino a 42, codice fino a 46).
- **Ipotesi sulla causa:** numeri e linee usano entrambi `CodeTextView.visibleLines(in:)` (`Editor.swift`), e infatti si fermano insieme. Il ciclo esce con `if r0.minY > visible.maxY { break }`, quindi o `visible` è troppo corto o `r0` è sbagliato. Possibili motivi:
  - layout ancora non valido dopo `rehighlight()` / `Highlighter.apply` (layout non contiguo);
  - `frame`/`bounds` di GutterView e IndentGuideView non aggiornati (vengono ridisegnati solo se cambia il frame o la dimensione del contenuto);
  - interferenza delle note in linea (Error Lens) o dello Sticky Scroll, presenti solo nel caso che fallisce.
- **Diagnostica preparata:** nella copia `idle-test` c'è un log `DBG` in `GutterView.draw` e `visibleLines`. Non è stato letto perché `fputs(stderr)` non arriva in `/tmp/app.err`. Da rifare scrivendo il log in un file del contenitore dell'app (`simctl get_app_container … data`).
- **Correzione da valutare:** in `visibleLines` chiamare `lm.ensureLayout(forBoundingRect:in:)` prima di calcolare; ricavare `visible` da `tv.contentOffset`/`tv.bounds` invece che dal frame della vista; in `rehighlight`/`rehighlightEdited` ridisegnare margine e linee anche al ciclo successivo (`DispatchQueue.main.async`).

## BUG-002 — Backspace nell'indentazione cancella 1 spazio invece di un livello (4)
- **Gravità:** A · **Stato:** aperto
- **Area:** Editor, digitazione
- **Come si riproduce:** scrivere `if x > 0:`, Invio, `return x`, Invio. Ora il cursore è a 8 spazi: premere Backspace una volta e scrivere `return -x`.
- **Atteso (VS Code, `editor.useTabStops`):** il Backspace torna alla tabulazione precedente (da 8 a 4 spazi). Il codice resta valido.
- **Ottenuto:** viene tolto un solo spazio (rimangono 7) e compare `SyntaxError: unindent does not match any outer indentation level`.
- **Prove:** screenshot `b04`→`b05`→`b06`.

## BUG-003 — Il popup dei suggerimenti resta aperto dopo `)` e Invio accetta un suggerimento sbagliato
- **Gravità:** A · **Stato:** aperto
- **Area:** Editor, completamento (`Completion.swift`, `handleKey(.accept)` in `shouldChangeTextIn`)
- **Come si riproduce:** dentro un ciclo scrivere `print(c)` a macchina, poi premere Invio.
  - Con la chiusura automatica, `(` inserisce `()`, poi si digita `c` e la `)` scritta "sovrascrive" quella automatica.
- **Atteso:** Invio va a capo. Il popup, aperto su `c`, deve chiudersi appena si scrive un carattere che non fa parte di un nome (`)`, spazio, `:`…).
- **Ottenuto:** il popup è ancora aperto e Invio accetta `continue`. La riga diventa `print(continue`, l'a capo non viene inserito e la `)` automatica resta dopo il cursore, spinta avanti da tutto il testo scritto dopo (es. `z18 = )`).
- **Prove:** screenshot `a10` (`print(continuereturn msg`), `final` della prima sessione (`z27 =)`).
- **Da verificare anche:** se la `)` scritta a mano sovrascrive davvero quella automatica, o se ne inserisce una seconda.

## BUG-004 — SyntaxError mostrato mentre si sta ancora scrivendo
- **Gravità:** B · **Stato:** aperto
- **Area:** Lint / Error Lens
- **Come si riproduce:** scrivere `def f(x):` e premere Invio.
- **Atteso (VS Code/Pylance):** nessun errore finché si scrive. La diagnostica arriva dopo una pausa e non segnala un blocco appena aperto e ancora vuoto sulla riga del cursore.
- **Ottenuto:** compare subito `SyntaxError: expected an indented block after function definition on line 1` sulla riga nuova, ancora vuota.
- **Prove:** screenshot `b02`, `b03`.

## BUG-005 — Digitazione molto lenta (CPU ~70%) con file di ~50 righe
- **Gravità:** M · **Stato:** da verificare su iPad (il simulatore Intel è lento)
- **Area:** Editor, prestazioni
- **Come si riproduce:** scrivere a macchina circa 40 righe di seguito in un file con blocchi indentati.
- **Ottenuto:** i tasti vengono applicati con diversi secondi di ritardo. Gli screenshot mostrano il testo "indietro" rispetto a quanto digitato, e il processo `Idle` resta al 71% di CPU anche dopo la fine della digitazione.
- **Sospetti:** `rehighlight()` completo a ogni pausa (file < 6000 caratteri → sempre tutto il file); `updateCompletions`, `scheduleMarks` e lint a ogni tasto; minimappa e linee di indentazione ridisegnate a ogni tasto.
- **Verifica su iPad:** incollare 60 righe, scrivere velocemente alla fine e controllare se i caratteri compaiono in ritardo.

## BUG-006 — Menu File incompleto rispetto a VS Code
- **Gravità:** B · **Stato:** aperto
- **Ottenuto:** mancano `Save As…`, `Save All`, `Open Recent`, `Revert File`, `Auto Save`.
- **Prove:** screenshot `m01`.

## BUG-007 — ⇧⌘X (Mostra estensioni) non funziona
- **Gravità:** M · **Stato:** aperto
- **Area:** Scorciatoie da tastiera
- **Come si riproduce:** premere ⇧⌘X con una tastiera fisica, con il fuoco ovunque.
- **Atteso:** si apre la vista Extensions, come in VS Code. La palette mostra proprio "Extensions: Show Extensions ⇧⌘X".
- **Ottenuto:** non succede nulla (test notturno, screenshot `x0`: resta aperta la vista Run and Debug).
- **Causa (dal codice):** ⇧⌘X compare solo come testo in `CommandPalette.swift` (riga ~523) ma non è registrata da nessuna parte: in `AppMenus.swift` non c'è `.keyboardShortcut("x", modifiers: [.command, .shift])`.
- **Da controllare insieme:** tutte le scorciatoie mostrate nella palette e nei menu, che siano davvero registrate.

## BUG-008 — Durante il debug F5 / F10 / F11 / ⇧F5 non fanno nulla se il fuoco non è nell'editor
- **Gravità:** A · **Stato:** aperto (da confermare su iPad con tastiera)
- **Area:** Debugger, scorciatoie
- **Come si riproduce:** mettere un breakpoint alla riga 3 di una funzione, premere F5 (il debug parte e si ferma sulla riga 3, con le variabili b=1, h=2, r=1.0). Poi premere F10, F11, F5, ⇧F5.
- **Atteso (VS Code):** le scorciatoie del debug funzionano ovunque. F10 va alla riga successiva, F5 continua, ⇧F5 ferma.
- **Ottenuto:** nessun effetto. Gli screenshot `d1_f5`, `d1_f10`, `d1_f11`, `d1_cont`, `d1_cont2` e `d1_stop` sono identici: sempre in pausa alla riga 3 con b=1. Anche il testo digitato dopo (terminale, editor) non arriva da nessuna parte: per il resto del test l'app è rimasta in pausa nel debug.
- **Causa probabile (dal codice):** F10/F11/⇧F11 sono gestiti solo da `CodeTextView` (`Editor.swift`, `f10Key`/`f11Key`/`shiftF11Key`), quindi funzionano solo quando l'editor è il primo responder. Quando parte il debug, il fuoco passa alla vista Run and Debug o al terminale. Per F5/⇧F5 non c'è una scorciatoia a livello di app in `AppMenus.swift`.
- **Correzione da valutare:** registrare F5, ⇧F5, F9, F10, F11, ⇧F11 e ⌘⇧F5 nei comandi del menu Run (`AppMenus.swift`), validi in tutta l'app.

## BUG-009 — Palette dei comandi: comandi di VS Code mancanti e ricerca imprecisa
- **Gravità:** M · **Stato:** aperto
- **Area:** Command Palette (`CommandPalette.swift`)
- **Ottenuto (test notturno, screenshot `p_*a`):**
  - "New Jupyter Notebook" → *No matching commands*, anche se la funzione esiste (c'è nel menu File). In VS Code è "Create: New Jupyter Notebook".
  - "Zen Mode" → nessun comando (VS Code: View: Toggle Zen Mode).
  - "Toggle Minimap" → nessun comando (VS Code: View: Toggle Minimap).
  - "Local History" → nessun comando (VS Code: Local History: Find Entry to Restore…).
  - "Pet" → primo risultato "View: Open Next Editor": le lettere p-e-t vengono cercate sparse, mentre VS Code dà priorità alle parole che iniziano così (Pets…).
- **Funzionano:** Color Theme, Split Editor, Fold All / Unfold All, Live Preview, Remote-SSH.
- **Correzione:** aggiungere i comandi mancanti (anche quelli del menu File/View) e ordinare i risultati premiando gli inizi di parola.

## BUG-010 — "Python failed · Retry" al primo avvio
- **Gravità:** B · **Stato:** da verificare su iPad (forse dovuto alla rete del runner)
- **Area:** Runtime Python (Pyodide)
- **Ottenuto:** nel test notturno, nei primi minuti dopo l'avvio, la barra di stato mostrava "Python failed · Retry". Più tardi Python funzionava (il debugger è partito). Nelle sessioni precedenti non era successo.
- **Da verificare:** se succede anche sull'iPad senza rete o con rete lenta, il messaggio dovrebbe dire cosa è andato storto e riprovare da solo.

---

# Checklist dei test

`[x]` testato e ok · `[!]` testato, bug trovato (vedi ID) · `[ ]` da testare · `[~]` parziale

## Editor
- [!] Digitazione, autoindentazione dopo `:` → BUG-002, BUG-005
- [!] Numeri di riga / linee di indentazione → BUG-001
- [!] Completamento automatico → BUG-003
- [x] Chiusura automatica di parentesi e virgolette (sovrascrittura della chiusa): `x = (1, 2)` e `s = "ab"` corretti
- [x] Folding: le frecce compaiono sui blocchi
- [ ] Folding: chiudere/aprire un blocco, Fold All / Unfold All
- [~] Sticky Scroll (compare; da verificare con il folding)
- [ ] Minimappa (clic e trascinamento)
- [ ] Multi-cursore (⌥ clic, ⌘D, Add Cursor Above/Below), selezione a colonna
- [ ] Trova / Sostituisci (⌘F), Find in Files
- [ ] Undo / Redo, Copy/Move Line Up/Down, Toggle Line Comment
- [ ] Bracket Pair Colorization
- [ ] Zoom del testo (⌘+ / ⌘−) e dimensione dalle impostazioni
- [ ] Barra dei simboli touch (⇥ ( ) [ ] …)
- [~] Editor divisi: il comando "View: Split Editor" c'è nella palette · [ ] layout a due colonne, trascinare le schede tra gruppi
- [ ] Più finestre iPadOS
- [ ] Orientamento orizzontale

## Esecuzione e terminale
- [x] Run (⌘R), `print`, `input()`, traceback, "Go to line", Problems
- [!] Debugger: breakpoint, F5, pausa, Variables e Call Stack ok · F10/F11/F5/⇧F5 → BUG-008 · [ ] Watch, Debug Console, Reverse/Step Back
- [ ] Terminale: `python3` interattivo (`>>>`), `ls`/`cd`, `pip install`, Clear, Kill, testo selezionabile/copiabile
- [ ] Selezione interprete (versioni Pyodide 0.26 / 0.27 / 0.29 / 314)
- [ ] numpy / pandas / matplotlib (grafici)
- [ ] File `.js`, `.sql`, web (HTML) con Live Preview

## Viste laterali e pannelli
- [x] Explorer (apertura) · [ ] nuovo file/cartella, rinomina, elimina, Open Folder (iCloud), Outline, Timeline
- [x] Search (apertura) · [ ] ricerca e sostituzione nei file
- [x] Source Control (schermata di accesso) · [ ] login GitHub, clone, commit, push, branch, diff
- [x] Run and Debug (apertura)
- [x] Extensions (elenco) · [!] ⇧⌘X → BUG-007
- [x] Aula live (apertura) · [ ] sessione tra due dispositivi
- [x] Cheat Sheet (apertura, ricerca)
- [x] PDF (pannello) · [ ] allegare e leggere un PDF
- [ ] Visualize (Python Tutor)
- [ ] Browser integrato
- [ ] Remote / SSH
- [ ] Notebook Jupyter (nuovo, celle, esecuzione, output, markdown)
- [ ] Local History

## Barra in alto e finestre
- [x] Pannello Claude app (apertura)
- [~] AI locale (Apple Foundation Models): nel simulatore "The model is downloading" → **da testare su iPad**
- [x] Focus (Study, Work, Deep Focus, Fun)
- [x] Accounts (profilo, profili, sync, statistiche)
- [x] Settings (apertura) · [ ] ogni impostazione, settings.json, Keyboard Shortcuts
- [~] Temi colore: elenco nella palette (Dark 2026, Dark Modern, Dark+, Black…) · [ ] applicarli, editor dei temi
- [!] Palette comandi: si apre e cerca · comandi mancanti → BUG-009
- [x] Menu File, Edit, Selection, View, Go, Run, Terminal, Help (aprono) · [ ] ogni voce
- [ ] Pet (Claude pet)
- [ ] Notifiche

## Estensioni (43) — installare, provare la funzione principale e le impostazioni
- [ ] Error Lens · [ ] Error Sound · [ ] Bruh Sound Effect · [ ] Confetti · [ ] Word Count
- [ ] TODO Tree · [ ] Pomodoro · [ ] File Header · [ ] Coding Time · [ ] Power Mode
- [ ] Pets · [ ] Rubber Duck Debugging · [ ] Motivator · [ ] Daily Goal · [ ] Bookmarks
- [ ] Better Comments · [ ] Trailing Spaces · [ ] Change Case · [ ] Sort Lines · [ ] Python Snippets
- [ ] Emoji Picker · [ ] Lorem Ipsum · [ ] Insert Date, Time & UUID · [ ] PEP 8 Helper · [ ] JSON Tools
- [ ] Code Spell Checker · [ ] Indent Rainbow Checker · [ ] Auto Run · [ ] Typing Speed · [ ] Clock
- [ ] Code Stats · [ ] Last Edited · [ ] Read Aloud · [ ] Run Streak · [ ] Quick Notes
- [ ] Color Info · [ ] Zen of Python · [ ] Regex Tester · [ ] Break Reminder · [ ] Flashcards
- [ ] Complexity · [ ] Course Snippets · [ ] Exam Timer
- [ ] Creare un'estensione propria ("My Extension")

## Da testare solo sul tuo iPad (il simulatore non può)
- AI locale (Apple Intelligence), vibrazione, suoni, iCloud Drive, accesso GitHub con il tuo account, Aula live tra due iPad, SSH verso un tuo server, connettore Claude (idle-bridge).

---

# Note sull'ambiente di test
- Avvio di una sessione: ~15 minuti sul runner Intel (compilazione ~8, avvio del simulatore ~5). `macos-26` spesso non ha posto.
- I tocchi di AXe si bloccano dopo un po' → si usano clic macOS con `cliclick` nella finestra del simulatore (senza cornice). Tasti e testo restano con AXe.
- Chiudere l'app Simulator spegne l'iPad virtuale.
- Test notturno 9→10 dic: durato 110 minuti, si è fermato a metà della parte estensioni. Dopo BUG-008 (debug rimasto in pausa) terminale, numpy/matplotlib, Notebook e installazione delle estensioni non sono stati testati davvero (i tasti finivano nel vuoto) → da rifare. Non eseguite: comandi delle estensioni, impostazioni, menu, orizzontale.
- Test notturno 9→10 dic: la lettura della struttura UI (`axe describe-ui` → JSON) è fallita, quindi i tocchi "per etichetta" (es. i pulsanti Install delle estensioni) potrebbero non essere andati a segno. Da correggere prima del prossimo giro.
- Prima di ogni batch: dare il fuoco all'editor giusto (dopo l'apertura di pannelli i tocchi possono finire altrove).
