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

## BUG-011 — Terminale: i comandi della shell non mostrano nessuna uscita
- **Gravità:** A · **Stato:** aperto
- **Area:** Terminale (`ContentView.runShell`)
- **Come si riproduce:** nel terminale zsh scrivere `echo "ciao mondo"`, `pwd`, `ls`, `ls -la`, `cat main.py`, `history`, `help`, `whoami`, `date`, `nonesiste`.
- **Atteso:** `ciao mondo`, il percorso, l'elenco dei file, il contenuto del file, oppure "command not found".
- **Ottenuto:** compare solo la riga del comando, seguita da una riga vuota. Nessuna uscita, nemmeno l'errore per `nonesiste` (sessione 10 dic, screenshot `u1`, `u2`). `python3 file.py`, `node`, `sqlite3` e `pip` invece stampano normalmente.
- **Codice:** `pwd`, `ls` ed `echo` chiamano `py.log(…, .out)`. Da capire perché quelle righe non compaiono nella vista del terminale (filtro, terminale sbagliato tra più terminali, o aggiunta ma disegnata vuota).

## BUG-012 — Terminale: `python3` interattivo impiega minuti a mostrare `>>>` e perde i comandi scritti prima
- **Gravità:** M · **Stato:** aperto (forse più veloce su iPad)
- **Come si riproduce:** nel terminale scrivere `python3` e Invio, poi subito `2 ** 10`, `exit()`.
- **Ottenuto:** l'intestazione (Python 3.12.1 … emscripten) compare subito, ma il prompt `>>>` arriva solo dopo circa 3 minuti. Quello che si scrive nel frattempo non viene mostrato né eseguito, e il terminale sembra bloccato (`u3`–`u10`, `n1`).
- **Atteso:** `>>>` entro pochi secondi, oppure un messaggio "Starting Python…" e i comandi in coda eseguiti dopo.

## BUG-013 — Fuoco della tastiera che resta "attaccato" all'elemento sbagliato
- **Gravità:** A · **Stato:** aperto (in parte da verificare su iPad)
- **Area:** gestione del primo responder (editor, terminale, campi di input)
- **Casi osservati:**
  1. **Rinomina in Explorer:** Rename… apre il campo inline sul nome del file, ma il fuoco della tastiera resta all'elemento precedente. Il nome digitato ("grafico.py") è finito **dentro una cella del Notebook** aperto e il file non è stato rinominato (`q4`, `q5`, `v0`).
  2. **Dopo ⌘R / terminale** (intermittente): toccando l'editor, ⌘A, Canc e il testo non arrivano (`l2`, `n4`–`n6`). Poco dopo, gli stessi tocchi funzionano (`f1`–`f4`).
  3. **Terminale:** a volte toccare l'area sotto il prompt non gli dà il fuoco (primo tentativo `t1`–`t7`). Toccando sulla riga del prompt funziona.
  4. Collegato a BUG-008: dopo F5 i tasti F non arrivano.
  5. **New Profile** (Accounts): crea e attiva subito "Profile 2", ma il nome digitato ("Scuola") non entra nel campo del nome (`pf2`, `pf3`).
- **Atteso (VS Code):** un campo che si apre (rinomina, input box) prende subito il fuoco con il testo selezionato; un clic su editor o terminale sposta lì la tastiera.

## BUG-014 — ⌘F e ⌥⌘F non aprono Trova/Sostituisci nell'editor
- **Gravità:** A · **Stato:** aperto (da verificare su iPad)
- **Come si riproduce:** cursore nell'editor, premere ⌘F e scrivere `return`.
- **Ottenuto:** non si apre nessuna barra di ricerca e "return" viene scritto nel codice (`if x > 1:return`, screenshot `ed1`). Anche ⌥⌘F non apre Sostituisci (`ed2`).
- **Codice:** l'editor usa `isFindInteractionEnabled` (`Editor.swift` ~1608) e il menu Edit dice che "Find…" viene dal sistema (`AppMenus.swift` ~48). Nel simulatore non compare nulla.
- **Correzione:** un widget Trova/Sostituisci in stile VS Code (in alto a destra nell'editor: Aa, ab, .*, frecce, Sostituisci/Sostituisci tutto) con ⌘F, ⌥⌘F, ⌘G, ⇧⌘G registrati esplicitamente.

## BUG-015 — Search nei file: mancano regex, Sostituisci e include/exclude
- **Gravità:** M · **Stato:** aperto
- **Ottenuto:** la vista Search ha solo Aa (Match Case) e ab (Match Whole Word). La ricerca in sé funziona ("TODO" trovato in `cartella/modulo.py`, screenshot `l1`).
- **Mancano rispetto a VS Code:** Use Regular Expression (.*), la freccia per Replace / Replace All, i campi "files to include / exclude", "Open in editor".

## BUG-016 — Explorer: pulsanti New File / New Folder irraggiungibili al tocco
- **Gravità:** M · **Stato:** da verificare con trackpad o mouse sull'iPad
- **Ottenuto:** toccando dove stanno New File…, New Folder…, Refresh e Collapse (intestazione LOCAL) si chiude o riapre la sezione e non viene creato niente (`m1`, `m2`). Le icone compaiono solo al passaggio del puntatore, come in VS Code.
- **Proposta:** al tocco mostrarle sempre (o quando la sezione è selezionata), oppure aggiungere New File/New Folder al menu contestuale della cartella.

## BUG-017 — Explorer: Delete non si può annullare
- **Gravità:** B · **Stato:** aperto
- **Ottenuto:** Delete chiede "Are you sure you want to delete 'prova.js'? You can't undo this action."
- **VS Code:** sposta nel Cestino e si può annullare con ⌘Z. Si può usare la cartella "Recently Deleted" di File o un cestino interno.

## BUG-018 — Debugger: manca la sezione WATCH
- **Gravità:** M · **Stato:** aperto
- **Ottenuto:** la vista Run and Debug ha VARIABLES, CALL STACK e BREAKPOINTS (`WorkbenchSideBar.swift` ~308), ma non WATCH.
- **Funziona bene:** breakpoint, pausa, variabili, call stack, Step Into/Out/Back, Continue, Restart, Stop dai pulsanti, e Debug Console (`b * 100` → 100, `area(3, 4)` → 6.0, NameError corretto).

## BUG-019 — Notebook bloccato da un debug in pausa su un altro file
- **Gravità:** M · **Stato:** aperto
- **Come si riproduce:** mettere in pausa il debug di `debug_test.py`, poi aprire un notebook e fare Run All.
- **Ottenuto:** ogni cella dice "Python is busy with another program." e il pulsante **Restart** del kernel non risolve (`j1`, `j2`). Dopo Stop del debug, il notebook funziona benissimo, grafici matplotlib compresi (`k1`).
- **Atteso:** kernel del notebook separato, come in VS Code. Altrimenti almeno un pulsante "Stop debugging" nel messaggio, e Restart che fermi davvero ciò che occupa Python.

## BUG-020 — matplotlib: `plt.show()` in un file non mostra il grafico
- **Gravità:** M · **Stato:** funzione mancante (dichiarata nelle Impostazioni: "Plots from matplotlib are not displayed yet")
- **Ottenuto:** `np_plot.py` eseguito con ⌘R stampa `media 3.0` ma il grafico non compare (`r1b`). Nel Notebook invece compare.
- **Atteso:** il grafico in un pannello o in una scheda (come la finestra dei grafici di VS Code / Jupyter).

## BUG-021 — Pannello stretto: le schede PROBLEMS/OUTPUT/DEBUG CONSOLE/TERMINAL spariscono
- **Gravità:** M · **Stato:** aperto
- **Come si riproduce:** in verticale aprire Live Preview a lato (Go Live).
- **Ottenuto:** la barra del pannello mostra solo "PROBLE" troncato. OUTPUT, DEBUG CONSOLE e TERMINAL non sono raggiungibili (`h5`).
- **VS Code:** le schede in eccesso vanno in un menu "…".

## BUG-022 — Barra di stato affollata e troncata con molte estensioni
- **Gravità:** M · **Stato:** aperto
- **Ottenuto:** con tutte le estensioni attive, in verticale le voci sono troncate ("Spa…", "UTF…") e si sovrappongono (`y0`, `z0`).
- **VS Code:** le voci hanno una priorità e quelle meno importanti vengono nascoste quando non c'è spazio, senza troncarne il testo.

## BUG-023 — Prestazioni: l'app consuma ~90% di CPU anche da ferma
- **Gravità:** M · **Stato:** causa trovata → **BUG-029**
- **Ottenuto:** nel simulatore il processo Idle restava all'80–90% di CPU anche senza digitazione né programmi in esecuzione. A volte, scrivendo velocemente, si perdevano caratteri ("import numpy" → "ipy"). Collegato a BUG-005.
- **Sospetti:** timer o animazioni sempre attivi (orologio, statistiche, pet, minimappa, polling del runtime), ridisegni continui.

## BUG-024 — Schede non ripristinate al riavvio
- **Gravità:** B · **Stato:** aperto
- **Ottenuto:** al riavvio dell'app non vengono riaperte le schede di prima (c'era `main.py`). Si apre invece `cartella/modulo.py`, il primo file in ordine alfabetico (`w1`).

## BUG-025 — Piccoli difetti delle estensioni
- **Gravità:** B · **Stato:** aperto
- **Code Spell Checker:** segna come errori tutte le parole italiane corrette ("sistemare", "questa", "funzione"…). Serve un'impostazione della lingua o un dizionario italiano (`z0`).
- **Pets:** il papero si sovrappone alle intestazioni OUTLINE/TIMELINE e copre il testo (`y0`).
- **Quick Notes:** "Open Notes" quando `NOTES.md` non esiste ancora mostra "Couldn't read NOTES.md. If it's on iCloud…", che è fuorviante: dovrebbe creare il file o dire che non ci sono note (`c20b`).
- **Palette:** "Snippets: Insert" propone prima "Python Snippets: Insert Snippet" (ordinamento, vedi BUG-009).

## BUG-026 — ⌘Z (Annulla) non annulla le modifiche nell'editor
- **Gravità:** A · **Stato:** aperto
- **Come si riproduce:** nell'editor scrivere `# riga di prova`, poi ⌘Z (e anche ⇧⌘Z).
- **Ottenuto:** la riga resta (`u0`, `u1`, `u2`). Anche "return", entrato per errore nel codice (BUG-014), non si è potuto annullare.
- **Causa sospetta (dal codice):** `CodeTextView.replaceTextKeepingCursor` (`Editor.swift` ~261) termina con `undoManager?.removeAllActions()`. Viene chiamata da `updateUIView` (~1652) ogni volta che il testo del binding diverso da `coordinator.synced` arriva "da fuori" (Aula live, Git, estensioni, ricarica del file dopo il salvataggio automatico). Se succede dopo ogni modifica (es. un'estensione attiva che riscrive il testo, o il file riletto dal disco), la cronologia dell'annulla viene svuotata di continuo.
- **Da verificare insieme:** se lo stesso meccanismo riporta indietro il testo mentre si scrive veloce (caratteri persi, BUG-023).
- **Correzione:** non cancellare la cronologia; applicare le modifiche esterne come un'azione annullabile (o raggrupparle), e non riscrivere il testo se la differenza nasce dalla digitazione stessa.

## BUG-027 — Statistiche: "coding time" sempre 0 min
- **Gravità:** B · **Stato:** da verificare su iPad
- **Ottenuto:** in Accounts › This Week, dopo un'ora di uso con modifiche, 9 esecuzioni e 3 sessioni di debug, il tempo di programmazione risulta "0 min" (`pf1`).

## BUG-028 — ⇧⌥↓ (Copy Line Down) e ⌥⌘↓ (Add Cursor Below) non fanno nulla
- **Gravità:** M · **Stato:** aperto (da verificare con la tastiera dell'iPad)
- **Come si riproduce:** cursore sulla riga `tot = 0`, poi ⇧⌥↓; poi ⌥⌘↓ due volte e scrivere `X`.
- **Ottenuto:** nessuna riga duplicata (`ln2`). Con ⌥⌘↓ non compaiono altri cursori e la `X` non viene scritta da nessuna parte (`ln4`). Entrambe le scorciatoie sono elencate in Keyboard Shortcuts.
- **Funzionano:** ⌥↓ (Move Line Down, `ln1`) e ⌘/ (Toggle Line Comment, `ln3`).

## BUG-029 — CAUSA della CPU alta: ciclo infinito di notifiche dell'annulla (refreshUndo)
- **Gravità:** A · **Stato:** aperto — **causa confermata** con `sample` (10 dic): app ferma all'80–86% di CPU
- **Area:** `EditorController` (`Editor.swift` ~1318–1360)
- **Cosa succede:** in `EditorController.init()` viene registrato un osservatore, con `object: nil` (quindi su **tutti** gli undo manager dell'app), per `.NSUndoManagerDidUndoChange`, `DidRedoChange`, `DidOpenUndoGroup`, `DidCloseUndoGroup` e **`.NSUndoManagerCheckpoint`**. A ogni notifica chiama `refreshUndo()`, che al ciclo successivo legge `undoManager.canUndo` e **`canRedo`**. Ma leggere `canRedo` fa inviare da UIKit una nuova `NSUndoManagerCheckpoint`, e così all'infinito.
- **Prova:** nel campionamento del thread principale circa 60 campioni su 108 sono in `closure #1 in EditorController.refreshUndo()` (`Editor.swift:1356` → `-[_UITextUndoManager canRedo]`), richiamata dalla `closure #1 in EditorController.init()` (`Editor.swift:1332`). Il resto è attesa.
- **Conseguenze:** CPU alta da ferma (BUG-023), batteria e calore, probabilmente parte della lentezza nella digitazione (BUG-005). Con due gruppi di editor gli osservatori raddoppiano.
- **Correzione:**
  1. togliere `.NSUndoManagerCheckpoint` dall'elenco (non serve per aggiornare canUndo/canRedo);
  2. osservare solo l'undo manager del proprio text view (`object: textView?.undoManager`), non `nil`;
  3. aggiornare canUndo/canRedo anche da `textViewDidChange` e dopo undo/redo (lo fa già).
- **Verifica:** dopo la correzione, rifare `sample` con l'app ferma: CPU vicina allo 0%.

---

# Mancanze rispetto a VS Code (riepilogo)
Raccolte durante i test, non da un confronto sistematico. Il dettaglio è nei bug indicati.
- **Editor:** widget Trova/Sostituisci (⌘F, ⌥⌘F, ⌘G) → BUG-014 · Backspace che torna di un livello di indentazione → BUG-002 · Copy Line Down e Add Cursor Below → BUG-028 · Annulla affidabile → BUG-026
- **Search nei file:** regex (.*), Replace / Replace All, files to include/exclude → BUG-015
- **Debugger:** sezione WATCH → BUG-018 · scorciatoie F5/F10/F11/⇧F5 valide in tutta l'app → BUG-008
- **Esecuzione:** grafici matplotlib dai file (`plt.show()`) → BUG-020
- **Notebook:** kernel separato da quello del debug → BUG-019
- **Palette:** Create: New Jupyter Notebook, View: Toggle Zen Mode, View: Toggle Minimap, Local History; ordinamento che premia gli inizi di parola → BUG-009
- **Scorciatoie:** ⇧⌘X (Extensions) → BUG-007
- **Menu File:** Save As…, Save All, Open Recent, Revert File, Auto Save → BUG-006
- **Explorer:** azioni dell'intestazione raggiungibili al tocco → BUG-016 · eliminazione nel Cestino con ⌘Z → BUG-017 · New File/New Folder anche nel menu contestuale
- **Interfaccia:** menu "…" per le schede del pannello in eccesso → BUG-021 · priorità delle voci della barra di stato → BUG-022 · ripristino delle schede al riavvio → BUG-024
- **Terminale:** uscita dei comandi della shell → BUG-011 · `python3` interattivo pronto in pochi secondi → BUG-012
- **Lint:** diagnostica solo dopo una pausa, non mentre si scrive → BUG-004

# Checklist dei test

`[x]` testato e ok · `[!]` testato, bug trovato (vedi ID) · `[ ]` da testare · `[~]` parziale

## Editor
- [!] Digitazione, autoindentazione dopo `:` → BUG-002, BUG-005
- [!] Numeri di riga / linee di indentazione → BUG-001
- [!] Completamento automatico → BUG-003
- [x] Chiusura automatica di parentesi e virgolette (sovrascrittura della chiusa): `x = (1, 2)` e `s = "ab"` corretti
- [x] Folding: frecce sui blocchi, Fold All / Unfold All dalla palette
- [ ] Folding: chiudere/aprire un singolo blocco toccando la freccia
- [~] Sticky Scroll (compare; da verificare con il folding)
- [ ] Minimappa (clic e trascinamento)
- [!] Multi-cursore: Add Cursor Below → BUG-028 · [ ] ⌥ clic, ⌘D, selezione a colonna
- [!] Trova / Sostituisci (⌘F) → BUG-014
- [!] Undo / Redo → BUG-026 · [x] Move Line, Toggle Line Comment · [!] Copy Line Down → BUG-028
- [ ] Bracket Pair Colorization
- [x] Zoom del testo (⌘+ / ⌘−)
- [ ] Barra dei simboli touch (⇥ ( ) [ ] …)
- [x] Editor divisi (⌘\\, due colonne) · [ ] trascinare le schede tra gruppi
- [ ] Più finestre iPadOS
- [x] Orientamento orizzontale (layout corretto)

## Esecuzione e terminale
- [x] Run (⌘R), `print`, `input()`, traceback, "Go to line", Problems, ⌘. (interrompe con ^C)
- [!] Debugger: breakpoint, F5, pausa, Variables, Call Stack, Step Into/Out/Back, Continue, Restart, Stop, Debug Console ok · tasti F senza fuoco → BUG-008 · WATCH assente → BUG-018
- [!] Terminale: comandi shell senza uscita → BUG-011 · `python3` interattivo lento → BUG-012 · `python3 file.py`, `node`, `sqlite3`, `pip`, `clear` ok · [ ] testo selezionabile/copiabile
- [ ] Selezione interprete (versioni Pyodide 0.26 / 0.27 / 0.29 / 314)
- [~] numpy ok · matplotlib: grafico nei file → BUG-020, nel Notebook ok · [ ] pandas
- [x] File `.js` (node), `.sql` (sqlite3), HTML con Go Live / Live Preview

## Viste laterali e pannelli
- [!] Explorer: menu contestuale, Move to, Delete (BUG-017), Outline, Timeline ok · New File/Folder → BUG-016 · Rename → BUG-013 · [ ] Open Folder (iCloud)
- [!] Search: ricerca ok · regex/sostituisci mancanti → BUG-015
- [x] Source Control (schermata di accesso) · [ ] login GitHub, clone, commit, push, branch, diff
- [x] Run and Debug (apertura)
- [x] Extensions (elenco) · [!] ⇧⌘X → BUG-007
- [x] Aula live (apertura) · [ ] sessione tra due dispositivi
- [x] Cheat Sheet (apertura, ricerca)
- [x] PDF (pannello) · [ ] allegare e leggere un PDF
- [x] Visualize (Python Tutor, ⌥⌘V, attivato da Impostazioni): frame, frecce, oggetti, output, First/Prev/Next/Last, Esc
- [ ] Browser integrato (⇧⌘A non lo apre: forse va attivato nelle Impostazioni)
- [ ] Remote / SSH
- [!] Notebook: apertura, markdown, Run All, output, grafici, Clear, nuova cella ok · bloccato dal debug → BUG-019 · [ ] New Jupyter Notebook dal menu
- [ ] Local History

## Barra in alto e finestre
- [x] Pannello Claude app (apertura)
- [~] AI locale (Apple Foundation Models): nel simulatore "The model is downloading" → **da testare su iPad**
- [x] Focus (Study, Work, Deep Focus, Fun)
- [x] Accounts (profilo, profili, sync, statistiche) · [x] New Profile crea e attiva un profilo (nome → BUG-013) · [!] coding time → BUG-027
- [x] Settings (tutte le sezioni scorrono), Keyboard Shortcuts (editor) · [ ] ogni singola impostazione, settings.json
- [x] Temi colore: si applicano dalle Impostazioni · [ ] editor dei temi (Custom…)
- [!] Palette comandi: si apre e cerca · comandi mancanti → BUG-009
- [x] Menu File, Edit, Selection, View, Go, Run, Terminal, Help (aprono) · [ ] ogni voce
- [ ] Pet (Claude pet)
- [ ] Notifiche

## Estensioni (43) — installare, provare la funzione principale e le impostazioni
- [x] **Tutte e 43 installate** (10 dic). Funzionano: Better Comments, TODO Tree, Error Lens, Complexity, Trailing Spaces, Color Info, Spell (→ BUG-025), File Header, Bookmarks (Toggle/List), Pomodoro, Exam Timer, Pets (palla, premio), Sort Lines, Change Case ("Select some text first"), Python Snippets, Emoji, Lorem Ipsum, Insert Date/Time, Code Stats, Zen of Python, Regex, Flashcards (messaggio guida), Quick Notes (→ BUG-025), Auto Run, Read Aloud (senza selezione), Word Count / Clock / WPM / Run Streak nella barra di stato.
- [ ] Da verificare sull'iPad: suoni (Error Sound, Bruh), vibrazione, Confetti, Power Mode, Break Reminder, Daily Goal, Motivator, Typing Speed mentre si scrive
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

# Riepilogo sessione del 10 dic (mattina)
- Testati: terminale, esecuzione di Python/JS/SQL/HTML, Live Preview, debugger completo, Debug Console, Notebook, Explorer (menu contestuale, sposta, elimina, rinomina), Search, Impostazioni, temi, Keyboard Shortcuts, tutte le 43 estensioni (installazione + 26 comandi), Accounts e profili, Visualize, editor divisi, folding, zoom, orizzontale.
- Restano da testare sul simulatore: ogni voce dei menu, Source Control (serve un token GitHub di prova), browser integrato, PDF, Copy/Move Line, multi-cursore, temi personalizzati.
- Solo su iPad: AI locale, suoni/vibrazione, iCloud, Aula live tra due dispositivi, SSH, connettore Claude, conferma di BUG-005/023 (prestazioni) e BUG-014 (⌘F).

# Note sull'ambiente di test
- Avvio di una sessione: ~15 minuti sul runner Intel (compilazione ~8, avvio del simulatore ~5). `macos-26` spesso non ha posto.
- I tocchi di AXe si bloccano dopo un po' → si usano clic macOS con `cliclick` nella finestra del simulatore (senza cornice). Tasti e testo restano con AXe.
- Chiudere l'app Simulator spegne l'iPad virtuale.
- Test notturno 9→10 dic: durato 110 minuti, si è fermato a metà della parte estensioni. Dopo BUG-008 (debug rimasto in pausa) terminale, numpy/matplotlib, Notebook e installazione delle estensioni non sono stati testati davvero (i tasti finivano nel vuoto) → da rifare. Non eseguite: comandi delle estensioni, impostazioni, menu, orizzontale.
- Test notturno 9→10 dic: la lettura della struttura UI (`axe describe-ui` → JSON) è fallita, quindi i tocchi "per etichetta" (es. i pulsanti Install delle estensioni) potrebbero non essere andati a segno. Da correggere prima del prossimo giro.
- Metodo che funziona meglio (10 dic): file di prova scritti direttamente in `Documents/Python` del contenitore dell'app; estensioni attivate con `defaults write … ext.installed.v1`; impostazioni via `Documents/Settings/settings.json`; tocchi con cliclick; testo con `axe type` (cliclick perde caratteri); `axe describe-ui` lento (fino a 60 s).
- Prima di ogni batch: dare il fuoco all'editor giusto (dopo l'apertura di pannelli i tocchi possono finire altrove).
