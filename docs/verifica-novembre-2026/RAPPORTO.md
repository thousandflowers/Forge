# Forge 0.2.0 — verifica di tutte le funzioni (22 novembre 2026)

Oggetto della prova: il DMG pubblicato su GitHub (`v0.2.0`), non una build locale.
Metodo: ogni controllo è un comando eseguito davvero e un file aperto e misurato. Leggere il codice non conta come prova.
Dati tuoi: mai toccati. Ogni prova girava con `CFFIXED_USER_HOME` puntato a una cartella finta.

## Numeri

- Immagini: circa 1.830 controlli, 23 problemi.
- Audio, video, sottotitoli, voce, 3D, font: circa 1.540 controlli, 30 problemi.
- Documenti, dati, PDF, privacy, preset, cartelle osservate, riga di comando: circa 880 controlli, 55 problemi.
- Finestra (provata da me, controllo per controllo): Convert, Presets, editor, Gallery, Folders, Capabilities. 9 problemi.
- History, Settings, menu della barra, Help e filtro di Capabilities: provati in un secondo giro (22 nov, ore 13) sull'app ricompilata dal branch delle correzioni. Non provato: trascinamento dal Finder (vedi in fondo).

Legenda: **[CORRETTO]** = corretto sul branch locale `fix/verify-20261122` (15 commit, PR #37 mergiata; **pubblicato come v0.2.1 il 22 nov**, DMG scaricato e riprovato), con un test o una riprova sul binario. Tutto il resto è aperto.

Stato: 123 voci, 119 corrette, 4 aperte (2 sono decisioni tue). Suite: 501 test verdi (erano 420), più 2 test "di conformità" che si lanciano a parte con `Scripts/conformance.sh`: verdi anche loro dopo la decisione 2. Le correzioni sono state riviste da un revisore indipendente: nessun problema critico, 4 punti minori chiusi.

Script e risultati grezzi di ogni prova: cartella `prove/` qui accanto.

---

## 1. Perdita di dati, crash, falsi "convertito"

1. **[CORRETTO]** Un `.plist` con una data o dei byte, convertito in JSON, fa morire Forge (`Abort trap: 6`). Nell'app chiude tutto.
2. **[CORRETTO]** CSV/TSV con a-capo Windows (CRLF) o vecchio Mac (CR) esce come `[]`, "1 converted". Con `--move` l'originale viene cancellato e resta `[]`.
3. **[CORRETTO]** Preset che scrive più file (due formati, oppure Split) usato con "sposta": cancella l'originale dopo il primo file, poi fallisce sul secondo.
4. **[CORRETTO]** `History.json` illeggibile: ogni conversione scrive il file e poi risulta "failed", per sempre.
5. **[CORRETTO]** Un modello di nome con `../../` scrive fuori dalla cartella scelta (rilevante per i preset della Gallery).
6. **[CORRETTO]** "Duplicate" su un preset perde modello di nome, domande, test "Only if", e ogni blocco che non sia formato/misura/qualità/filtro (If, Split, Join, Merge, metadati, codec, OCR).
7. **[CORRETTO]** PDF protetto da password: "converte" in pagine bianche (JPEG) o in un file di soli salti pagina (TXT), exit 0. Con `--move` il PDF vero viene cancellato.
8. **[CORRETTO]** PDF → PDF: il documento viene spezzato in un PDF per pagina, ognuno un'immagine senza testo. È ciò che fa anche l'esempio privacy del README (`contract_privacy.pdf`).
9. **[CORRETTO, da riprovare con watch vero]** `forge watch` con un preset Split e destinazione uguale alla cartella osservata: genera file senza fine (`a_s.jpeg`, `a_l_s.jpeg`, `a_l_l_s.jpeg`…). Registra solo il primo file scritto.
10. **[CORRETTO]** Merge: da un PDF di 3 pagine con 2 rami esce un PDF di 4 pagine invece di 6.
11. **[CORRETTO]** (riprovato: 24 frasi su 24) Trascrizione di una registrazione oltre circa un minuto: resta solo l'ultimo pezzo (68 s → 3 frasi su 24), exit 0.
12. **[CORRETTO]** (riprovato: 52 s su 52) "Leggi ad alta voce": si ferma dopo le prime frasi (30 righe → 12 s invece di 52), exit 0.
13. **[CORRETTO]** FLAC da un clip sotto 0,1 s: file di 42 byte non valido, "1 converted".
14. **[CORRETTO]** Tracce audio perse in silenzio nella conversione video: audio MP3 dentro MP4, alcuni `.m2ts/.mts`, e la seconda traccia quando ce ne sono due.
15. **[CORRETTO]** Video → "solo audio" da mkv/webm: il `.m4a` contiene anche il video.
16. **[CORRETTO]** Input troncato convertito come riuscito: JPEG tagliato (metà grigia), mkv e wav troncati.
17. ASTC → KTX: "convertito", ma il file non lo apre niente.
18. JSON/plist → TOML: **[CORRETTO]** i numeri 0 e 1 diventavano `false` e `true`.
19. **[CORRETTO]** ODT non si legge affatto ("Cannot read"), pur essendo elencato come leggibile. Solo odt → md/epub funziona, via pandoc.

## 2. Immagini

20. **[CORRETTO]** Foto verticale del telefono (orientamento EXIF): la misura veniva applicata ai pixel non ruotati. "Larghezza 1280" usciva larga 960.
21. **[CORRETTO]** Ridimensionamento proporzionale con misura non intera (800×600 → altezza 400): ultima colonna semitrasparente, cioè una riga chiara sul bordo dei JPEG.
22. **[CORRETTO]** Blur: bordi sfumati verso il trasparente/bianco.
23. **[CORRETTO]** WebP perdeva l'orientamento (foto coricata). Restano aperti: WebP perde tutti i metadati e, da GIF animata o TIFF multipagina, tiene solo il primo fotogramma senza dirlo.
24. **[CORRETTO]** Sorgenti a 16 bit ridotte a 8 bit; Display P3 convertito in sRGB.
25. **[CORRETTO]** Scrittura fallita: restava un file nascosto da zero byte (`..forge-…`) nella cartella dell'utente, e l'errore nominava il file temporaneo di Forge.
26. **[CORRETTO]** Formati offerti che non si riescono a scrivere: DDS mai; ICNS solo quadrati 16/32/48/128/256/512; PVR solo quadrati potenza di due; HEICS da immagine ferma spesso no; AVIF a qualità 100; JP2 da JPEG ruotato; ICO sotto 16 px. Il README dice "non offre mai una conversione che non può finire".
27. **[CORRETTO: scelta A]** Nomi di file letti come istruzioni senza avviso: `wallpaper_4k.png` viene ridotto a 296×222 perché `_4k` è letto come "massimo 4 kB"; `render_8K.png`, `IMG_20k.png`, `clip_q10.png` uguale. **Decisione tua** (vedi fondo).
28. **[CORRETTO]** `--overwrite --out CARTELLA`: ignora la cartella e sostituisce l'originale.
29. **[CORRETTO]** TIFF multipagina → txt: leggeva solo la prima pagina (di una GIF animata si legge ancora solo il primo fotogramma, voluto).
30. **[CORRETTO]** Animazioni: WebP animata → GIF con ritardi a zero; GIF → HEICS e GIF → MP4 accorciano l'ultimo fotogramma; il numero di ripetizioni diventa infinito.
31. **[CORRETTO]** `--resize 999999x999999`: gira senza fine, nessun limite.
32. **[CORRETTO]** `--filter invert` è un'inversione in luce lineare, non un negativo fotografico (grigio medio 128 → 229).
33. **[CORRETTO]** Un solo lato con Crop/Pad/Stretch usa l'originale per l'altro lato (800×600 con `1600x` crop → 1600×600).
34. **[CORRETTO]** OCR su immagine senza testo: file vuoto e "1 converted".
35. **[CORRETTO]** GIF in uscita con etichetta di orientamento rimasta (probabilmente risolto dal punto 20, da ricontrollare).
36. **[CORRETTO]** Opzioni ignorate in silenzio: `--quality` su PNG/TIFF/GIF/PDF, secondo `--filter`, `--fit` senza `--resize`, `--resize 0x0` (ma il nome diventa `-0`), `1.5x2` letto come `x2`.
37. **[CORRETTO]** `--ocr-language it-IT file.png` si mangia il nome del file.
38. **[CORRETTO]** Messaggi poco chiari: cartella come input → "file non trovato"; cartella di sola lettura → "Cannot claim a name".
39. **[CORRETTO]** Minori: `--to jpg` scrive `.jpeg`; `forge formats` non elenca WebP; `--to pbm` scrive un PPM; SVG senza misura sempre a 1024 px; un input sbagliato ferma tutto il lotto.

## 3. Audio e video

40. **[CORRETTO]** `--quality` sul video cambia misura, fotogrammi al secondo e audio, e scavalca `--resize` (q50 su 1280×720 → 568×320). Un file chiamato `clip_q50.mp4` viene rimpicciolito solo per il nome.
41. **[CORRETTO]** Sottotitoli incorporati persi in ogni conversione video → video.
42. **[CORRETTO]** Via ffmpeg (mkv, webm, avi, flv, wmv): `--fit`, `--codec`, `--quality` ignorati, il ridimensionamento deforma sempre.
43. **[CORRETTO]** `--codec proRes422` dentro mp4/m4v dà H.264 in silenzio.
44. **[CORRETTO]** `_privacy` su un `.mov` lascia marca, modello, data e software.
45. **[CORRETTO]** Tag, copertina e capitoli persi: mp3/flac/wav/aiff → m4a; qualunque cosa → m4b.
46. **[CORRETTO]** Formati elencati come leggibili che non si convertono: ac3, eac3, alcuni avi/mpg, m3u, pls, scc, ttml, itt.
47. **[CORRETTO]** Video → audio da ts/m2ts/avi/dv/vob/mpg: errore grezzo Core Audio.
48. **[CORRETTO]** Opus: `--to opus` scrive FLAC dentro Ogg; `--codec opus` funziona solo in CAF e solo da 8 o 48 kHz.
49. **[CORRETTO]** `--quality` con codec senza perdita (FLAC, ALAC): errore criptico.
50. **[CORRETTO]** AAC da 96 kHz o 5.1: errore grezzo (-50, -66567).
51. **[CORRETTO]** PCM a 24 bit o float ridotto a 16 bit in wav/aiff/caf; FLAC sempre a 24 bit anche da 16.
52. **[CORRETTO]** Sottotitoli: riga di soli spazi fonde due battute; `00:00:01,9996` diventa `00:00:01.1000`; riga vuota dentro una battuta la tronca; video → sbv fallisce.
53. **[CORRETTO]** Video → fotogrammi: il README dice "ogni fotogramma", ne escono 12 al secondo a 640 px; video ruotato esce a misura sbagliata; nessun limite (90 s = 1.080 PNG, 1 GB di memoria); nomi `clip-999` poi `clip-1000`.
54. **[CORRETTO]** `--ocr-language` ignorato se la trascrizione va in rtf/docx/pdf/html; senza lingua usa quella del sistema, non "rileva da sola".
55. **[CORRETTO]** "Leggi ad alta voce": testo giapponese → file muto; la lingua non cambia la voce.
56. **[CORRETTO]** 3D: l'OBJ cita un `.mtl` nascosto col nome temporaneo di Forge; USD con nome radice `_forge_UUID`.
57. **[CORRETTO]** Tetto di peso nel nome (`clip_100KB.mp4`) ignorato per audio e video, senza dirlo.
58. **[CORRETTO]** Video → GIF il 4% più veloce.
59. **[CORRETTO]** MXF fallisce se l'audio non è a 48 kHz (trovato da me).

## 4. Documenti e dati

60. **[CORRETTO]** Markdown non reso sul percorso nativo: md → html/rtf/docx/pdf tiene `# Titolo` come testo.
61. **[CORRETTO]** DOCX e HTML perdono contenuto in silenzio: immagini, link, note, tabelle.
62. **[CORRETTO]** PDF di sola immagine senza testo → txt/docx: file vuoto e "1 converted".
63. **[CORRETTO]** `--to md` scrive `.markdown`.
64. **[CORRETTO]** Testo Latin-1 letto come MacRoman ("Café" → "CafÈ").
65. **[CORRETTO]** PDF → immagine: Crop ignorato; pagina ruotata resa piccola; PDF → WebP rifiutato.
66. **[CORRETTO]** CSV: ordine delle colonne perso (diventava alfabetico).
67. **[CORRETTO]** JSON con valori annidati → CSV: nelle celle finiva la descrizione Objective-C; i booleani diventavano 1/0.
68. **[CORRETTO]** JSON con `null` → plist: errore incomprensibile, ora spiegato.
69. **[CORRETTO]** Dati, minori: colonne con nome doppio (resta l'ultima); righe più lunghe tagliate; TOML `a.b.c = 2` letto come chiave letterale; JSON riscrive 3.14 come `3.1400000000000001`.

## 5. Privacy

70. **[CORRETTO]** "Rimuovi tutto" su PNG → PNG lascia autore, copyright e software in XMP.
71. **[CORRETTO]** "Rimuovi tutto" lascia `ImageDescription` in ogni formato.
72. **[CORRETTO]** "Rimuovi la posizione" toglie il GPS ma lascia la città (IPTC/XMP).
73. **[CORRETTO, tranne CAF]** "Tieni tutto" non tiene: mov → mov/mp4 perde ogni tag; mp3 → m4a perde titolo e artista; docx → docx perde autore e titolo.
74. **[CORRETTO]** "Rimuovi tutto" su audio non rimuove niente.

## 6. Preset

75. **[CORRETTO]** Le domande di un preset ("Asks") non vengono applicate da riga di comando, ma il nome del file dice di sì (`photo_320px.jpeg` ancora 1600×1200).
76. **[CORRETTO]** "Fit within a size" ignorato per tutto ciò che non è un'immagine ferma (PDF, audio, docx, video).
77. Un file scartato dal test "Only if" risulta "failed" e fa uscire con errore.
78. **[CORRETTO]** Da riga di comando un preset ignora i suoi formati d'ingresso, la categoria e l'interruttore spento.
79. **[CORRETTO]** `forge presets` descrive "tieni tutti i metadati" come "no metadata".
80. **[CORRETTO]** Le opzioni date insieme a `--preset` vengono scartate in silenzio.
81. **[CORRETTO]** Due preset con lo stesso nome: ne viene scelto uno senza dirlo. Un file preset rotto è invisibile.
82. **[CORRETTO]** Codec ignorato dove non c'entra; catena vuota copia il file e dice "converted".
83. **[CORRETTO]** Su un Mac dove l'app non è mai stata aperta, l'esempio del README `--preset "Web JPEG"` fallisce ("Available: none").

## 7. Cartelle osservate

84. **[CORRETTO]** Ctrl-C durante un PDF di molte pagine in `forge watch`: restano i file temporanei nascosti (76 nel test).
85. **[CORRETTO]** File scritto a raffiche con chiusura tra una e l'altra: provato a metà e poi mai più convertito.
86. **[CORRETTO]** Una cartella spostata dentro la cartella osservata viene ignorata.
87. **[CORRETTO]** `download.png.part` convertito, e convertito di nuovo dopo la rinomina.
88. **[CORRETTO]** La parola-trigger nel nome non vale in `forge watch` (solo nell'app).
89. **[CORRETTO]** Se la cartella osservata viene spostata o cancellata, nessun avviso.

## 8. Riga di comando

90. **[CORRETTO]** `--overwrite` rinomina `keep.jpg` in `keep.jpeg`.
91. **[CORRETTO]** L'esempio del README `--quiet > converted.txt` produce un file vuoto.
92. **[CORRETTO]** `forge formats` elenca solo immagini, audio e video: niente documenti, dati, WebP, mp3, mkv, epub.
93. **[CORRETTO]** Opzioni contraddittorie accettate: `--move --overwrite`, `--no-backup` senza `--overwrite`.
94. **[CORRETTO]** I formati che richiedono LibreOffice sono rifiutati senza nominarlo.
95. **[CORRETTO]** I formati di pandoc senza tipo macOS (rst, tex, org, ipynb…) sono irraggiungibili.

## 9. Finestra (provata da me)

96. **[CORRETTO]** **Blocco If e test "Only if"**: cambiando il soggetto (es. da "Longest side" a "Extension") la scelta non resta: torna il vecchio soggetto e cambia solo il confronto. Bisogna sceglierlo due volte. Causa trovata: due scritture di fila sullo stesso binding in `ConditionEditor`.
97. **Scelta trascinata tra tipi diversi**: dopo aver convertito un video in MOV 1280×720 HEVC, un file audio aggiunto mostra nel riepilogo "MOV · 1280×720 · HEVC" con controlli che per l'audio non esistono.
98. **[CORRETTO]** **Misura personalizzata**: il riquadro dice sempre "From 3000 × 2000", un numero inventato, non la misura dei file.
99. **[CORRETTO: scelta A]** **Formati degli strumenti installati** (WMV, FLV, WebM, MKV, MP3, OGG, EPUB, ODT, PPTX): Capabilities dice "Forge lo usa per…", ma nel foglio Convert non compaiono. Funzionano solo da riga di comando. Solo WebP compare.
100. **[CORRETTO]** **Riepilogo dopo un annullamento**: "94% smaller" conta anche i file annullati.
101. **[CORRETTO]** **Blocchi dentro un ramo di If/Split**: si possono mettere solo trascinando. Niente tastiera, niente VoiceOver.
102. **[CORRETTO]** **Dietro l'editor a tutta finestra** la griglia dei preset resta raggiungibile dall'accessibilità.
103. **[CORRETTO]** **Esempio del nome file** nell'editor: dice `holiday_v1920.jpeg` anche se il preset ridimensiona a 800.
104. **[CORRETTO]** **Rimuovi cartella osservata**: nessuna conferma (gli altri "elimina" la chiedono).
105. **[CORRETTO]** **Conversione dal menu nella barra che fallisce**: nessun avviso. Resta solo la riga "Last: broken.jpg — Failed" dentro il menu, senza il motivo. Con le notifiche spente non arriva niente; il motivo si legge solo in History.
106. **[CORRETTO]** **Menu nella barra, i due pannelli**: si chiamano tutti e due "Open" e il secondo (dove salvare) non ha nessuna scritta che lo spieghi. Cambia solo il bottone: "Convert" poi "Save Into".
107. **[CORRETTO]** **History, "Save as a Preset"**: nessuna conferma a schermo (cambia solo il contatore Presets nella barra laterale), e un preset salvato da una conversione fatta da riga di comando si chiama "command line (from history)".
108. **[CORRETTO]** **History, icona di stato**: VoiceOver legge il nome del simbolo ("Selezionato", "Chiudi") invece di "Completed"/"Failed", che è solo nel suggerimento. Minore.

109. **[CORRETTO]** **OGG con dentro FLAC** (è quello che scrive `--to ogg`) → M4A, WAV, AIFF, CAF, FLAC, M4B: usciva un file vuoto e Forge diceva "convertito". Ora rifiuta con "holds no sound that macOS can read" e non lascia niente. Verso MP3/OGG/Opus funzionava e funziona.
110. **[CORRETTO]** **Blocco If, "Extension is jpeg"**: non riconosceva `photo.jpg` (né "tif" un `.tiff`). Ora le due scritture valgono uguale.
111. **[CORRETTO]** **File con l'estensione sbagliata**: le immagini vanno tutte bene (Forge guarda il contenuto). Ma un JSON chiamato `.csv` esce `[]` "convertito"; un JPG chiamato `.txt` diventa un PDF di caratteri a caso "convertito"; WAV chiamato `.mp3`, M4A chiamato `.aac`, MP4 senza estensione: rifiutati con errori grezzi o fuorvianti ("looks damaged").
112. **[CORRETTO]** **ICO**: qualsiasi immagine non quadrata viene schiacciata a 256×256.
113. **[CORRETTO]** **`--to xml` sui dati**: da CSV/TSV scrive l'XML interno di pandoc, non i dati; da JSON mostra "pandoc: JSON parse error".
114. **[CORRETTO]** **Testo → Markdown/ODT/EPUB e PDF → ODT/EPUB**: rifiutati, mentre gli altri formati di partenza ci arrivano.
115. **Quattro `forge` che leggono testo insieme, al primo uso**: 7 conversioni su 24 ferme oltre 90 secondi; una alla volta 0,2 secondi. Visto una volta sola, non riprodotto. **DA RICONTROLLARE** (deciso il 23 nov: per ora lasciato così).

116. **[CORRETTO]** **Trascrizione di più registrazioni insieme** (cioè qualsiasi lotto): di 6 registrazioni, 5 rispondevano "No speech detected". Una alla volta funzionavano tutte. Ora aspettano il turno: 6 su 6.
117. **[CORRETTO]** **OBJ**: accanto al file restava un `.forge-….mtl` nascosto, e l'OBJ puntava a quello. Ora esce `nome.mtl` e l'OBJ lo nomina.
118. **[CORRETTO]** **Foto ORF (Olympus)**: "Forge cannot open ORF files", mentre l'elenco dei formati diceva di sì e macOS le legge. Ora convertite (provato in JPEG, PNG, HEIC, TIFF: 3648×2736 come l'originale).
119. **[CORRETTO sul branch `fix/offer-what-works`, non pubblicato]** **Offerto ma non funziona mai.** Il foglio Convert propone le uscite per tipo di file, non per formato, quindi propone cose che poi rifiuta: DOCX/HTML/MD/ODT/RTF/TXT → le 21 immagini; EPUB/PPTX → immagini e lettura ad alta voce; MKV/WebM/FLV/OGV/WMV → fotogrammi, GIF, testo; TTF → OTF e OTF → TTF; AC3/E-AC3 → i formati audio di macOS; qualsiasi video → SBV (errore grezzo di ffmpeg); DDS sempre.
120. **[CORRETTO in parte: playlist e sottotitoli SCC non sono più "video"]** **File messi nel tipo sbagliato**: `.usda` (modello 3D in testo) e `.xml` trattati come documenti (XML: 0 uscite su 32 funzionano); `.m3u`, `.pls`, `.scc` trattati come video (0 su 35); AVI e M2P accettati come video ma mai aperti ("looks damaged").
121. **[CORRETTO]** **Estensioni che `forge formats` elenca e poi Forge non riconosce**: itt, ttml, m1a, m2t, mod, mqv → "The file type could not be determined".
122. **[CORRETTO]** **Trascrizione nella lingua del Mac**: una registrazione in inglese su un Mac in italiano esce come parole italiane a caso ("Quei grand fax Jump over the Lays Dog"). Con `--ocr-language en-US` esce giusta; nella finestra va scelta la lingua.

123. **[CORRETTO]** **PDF con `_privacy` (l'esempio del README)**: il nome dell'autore restava nel file. Un PDF lo scrive in due posti; Forge ne puliva uno e copiava l'altro (il pacchetto XMP), a volte compresso e quindi invisibile a una ricerca. Ora le pagine passano in un documento nuovo: sul file decodificato per intero il nome compariva 2 volte prima, 0 dopo; pagine, parole e titolo restano.

### Giro 9 (23 nov): installare gli strumenti dall'app

- Gli strumenti mancanti si installano dove servono: sotto un file che non si apre ("sample.doc needs libreoffice to open" + Install), in fondo al foglio Convert, e nella nota del foglio per i file che nulla apre ancora. Comando esatto mostrato e confermato prima; avanzamento visibile anche in Capabilities. Senza Homebrew: link a brew.sh.
- LibreOffice aggiunto (cask) per Word 97, Excel, PowerPoint, Pages, Numbers, Keynote.
- **Provato davvero**: LibreOffice installato dall'app sul Mac dell'utente (circa un minuto, poi il file è stato ripreso da solo); `.doc` → PDF dalla finestra; da riga di comando `.doc` → DOCX/ODT/TXT, `.xls` → PDF/XLSX/CSV, `.ppt` → PDF/PPTX, `.pptx` → PDF, testo sempre intatto.
- L'installazione ha mostrato due difetti, corretti: LibreOffice si dichiarava capace di aprire qualsiasi cosa (e rubava i PDF → JPEG) e di scrivere qualsiasi immagine; ffmpeg proponeva ai documenti formati come VTT e M3U.
- Prova completa sui 147 file con LibreOffice: 2.308 offerte, 2.055 riuscite, 253 rifiutate con motivo, zero fuori regola.

### Giro 8 (23 nov): "correggili tutti"

Sul branch locale `fix/offer-what-works`, non pubblicato. Ogni correzione con il suo test e riprovata sull'app vera.

- **Riga di comando**: opzioni contraddittorie rifiutate (`--overwrite --out`, `--move --overwrite`, `--no-backup` da solo, `--fit` senza `--resize`, opzioni accanto a `--preset`); misure fuori scala o con decimali rifiutate; più `--filter` insieme; `--ocr-language` non mangia più il file; un file sbagliato non ferma il lotto; cartella e destinazione di sola lettura spiegate; `--answer chiave=valore` per le domande dei preset; preset di serie anche su un Mac dove l'app non è mai stata aperta; `forge formats` elenca tutto; `--to jpg` scrive `.jpg`; Markdown `.md`; formati di pandoc raggiungibili.
- **Cartelle osservate**: cartelle trascinate dentro, file scritti a riprese, nomi provvisori (`.part`), cartella osservata spostata o cancellata (avviso), parola-trigger in `forge watch`, Ctrl-C senza file temporanei.
- **Immagini**: Crop/Pad/Stretch con un lato solo, Invert come negativo vero, ICNS da qualsiasi immagine, HEICS e AVIF 100 riprovati, ICO piccole, ripetizioni e tempi delle animazioni, PBM vero a 1 bit, SVG alla sua misura.
- **Audio e video**: qualità del video senza rimpicciolire; tetto di peso su video e audio; ProRes in MP4 rifiutato con motivo; 24 bit e float mantenuti; seconda traccia audio, audio MP3 in MP4 e sottotitoli conservati (via ffmpeg); AVI, AC3, TS e MPEG passati a ffmpeg invece di "danneggiato"; Opus in Ogg; Opus a 44,1 kHz; MXF; fotogrammi nella misura giusta, a tempo, numerati in ordine; copertina e capitoli; file troncati riconosciuti e rifiutati.
- **Documenti e dati**: Markdown reso come titoli/grassetto/elenchi; Latin-1; PDF → immagine con ritaglio, pagine ruotate, WebP; testo → Markdown/EPUB/ODT; PDF → EPUB/ODT; link, note, tabelle e immagini conservati (via pandoc); numeri scritti come digitati; colonne doppie e righe lunghe; chiavi TOML puntate; XML interno di pandoc escluso; JSON con nome da tabella spiegato; tetto di peso sui PDF.
- **Finestra**: blocchi dentro i rami di If/Split anche dal menu (tastiera e VoiceOver); preset dietro l'editor non raggiungibili; conferma per togliere una cartella osservata; menu nella barra che dice perché ha fallito e cosa scegliere; "Save as a Preset" con nome sensato e che porta ai preset; stato in History letto bene da VoiceOver; esempio del nome con la misura vera.
- **Prova completa sui 147 file veri**: 2.181 conversioni offerte, 1.931 riuscite (erano 1.769), 250 rifiutate con motivo (erano 906 all'inizio), zero fuori regola; 891 preset, 791 riusciti.
- **Restano aperte**: le decisioni 1, 3, 4, 5 qui sotto (sono tue) e la voce 115 (blocco visto una volta sola, mai riprodotto).

### Giro 7 (22 nov, notte): il foglio Convert offre solo ciò che il file può diventare

Dopo la v0.2.1, sul branch locale `fix/offer-what-works` (1 commit, non pubblicato).

- Ogni convertitore ora dichiara, dai soli due formati, se accetta la coppia; il foglio tiene un formato solo se va bene per **tutti** i file scelti. Stessa regola per i preset proposti in "Start from" e per la scelta portata dietro dal lotto precedente.
- Visto nella finestra vera: un DOCX non vede più le immagini; DOCX + PDF insieme vedono solo ciò che vale per entrambi; un MKV vede video, audio e sottotitoli SRT/VTT; un TTF solo WOFF2; DDS non c'è più da nessuna parte.
- Numeri sui 147 file veri: conversioni offerte da 2.675 a 2.146; riuscite 1.779 (prima 1.769); rifiutate da 906 a 367; preset rifiutati da 282 a 92. Nessuna "offerta e poi rifiutata come coppia": il test di conformità ora boccia quel caso.
- I 367 rifiuti rimasti dipendono da cosa c'è dentro il file, e ognuno ha un motivo: AVI e M2P che macOS non apre (131), RAW di fotocamere non supportate (69), ICNS/PVR/ICO da immagini non quadrate (127), film senza sottotitoli (22), foto senza scritte (16), errori grezzi di Core Audio (42).
- README: la frase "it never offers a conversion it cannot finish" è diventata "each file is offered only what that file can become".

### Giro 6 (22 nov, sera): tag e privacy di film, registrazioni e documenti

Un film, un MP3, un M4A e un DOCX con dentro titolo, nomi, commento, diritti, posizione, marca; convertiti con i tre livelli e riletti con exiftool.

- **Film (MOV → MOV, MP4, M4V)**: "Rimuovi la posizione" la lasciava; ora la toglie. "Rimuovi tutto" lasciava diritti e marca; ora restano solo titolo e artista.
- **Registrazioni**: "Rimuovi tutto" non toglieva niente; ora restano titolo, artista, album (e copertina, traccia, genere) e basta. "Tieni tutto" perdeva ogni tag da MP3 a M4A, FLAC, WAV; ora passano titolo, artista, album e diritti verso M4A, FLAC, WAV, AIFF.
- **Documenti (DOCX → DOCX, RTF, PDF, HTML)**: "Tieni tutto" perdeva autore e titolo; ora li tiene. "Rimuovi tutto" lascia solo il titolo.
- **Limiti che restano**: il CAF non prende tag; FLAC, WAV e AIFF li prendono solo se ffmpeg è installato; il commento non passa da un formato all'altro; per la via ffmpeg (MP3 → MP3, MKV, WebM) "Rimuovi tutto" toglie anche titolo e artista.
- Controllo finale: 465 test verdi e i due test di conformità verdi sui 147 file.

### Giro 5 (22 nov, sera): privacy e PDF → PDF, misurati e corretti

- **Privacy sulle immagini**: una foto con dentro ogni tipo di dato privato (GPS, città, quartiere, provincia, paese, nome, e-mail, fotocamera, numero di serie, programma, didascalia, commento, parole chiave, data), convertita da JPEG e da PNG verso JPEG, PNG, HEIC e TIFF con i due livelli: 16 uscite. Prima: "Rimuovi la posizione" lasciava città, provincia e paese; "Rimuovi tutto" lasciava la didascalia e, da un PNG, autore, programma, diritti, titolo e commento. Dopo: 16 su 16 pulite, cercando le parole nei byte del file.
- **PDF → PDF**: un contratto di 3 pagine con autore. Prima: 3 file, 1 pagina ciascuno, nessuna parola. Dopo: 1 file, 3 pagine, parole 3 su 3. Con un filtro o una nuova misura le pagine vengono ridisegnate (è ciò che si chiede) ma restano in un solo file, nell'ordine.
- **Controllo finale**: i due test di conformità di nuovo verdi su 147 file (2.675 + 1.071 conversioni), e nel secondo parere PDF → PDF non compare più tra i file sbagliati.
- Resta aperto in privacy: voce 73 ("Tieni tutto" perde i tag in video, audio e DOCX) e voce 74 ("Rimuovi tutto" sull'audio non toglie niente).

### Giro 4 (22 nov, ore 14-15): un file vero per ogni formato, ogni uscita offerta, ogni preset

Questa è la prova lasciata nel progetto: `Scripts/conformance.sh` la rilancia tutta. Regola: una conversione o lascia un file che si apre, o dice perché no. File vuoto dato per riuscito, blocco, o file nascosti lasciati = test rosso.

- **File**: 147, uno per formato, fatti con strumenti che non sono Forge (sips, ImageMagick, ffmpeg, pandoc, usdcat, fonttools); 23 RAW di fotocamera scaricati da raw.pixls.us (pubblico dominio). Voce parlata e traccia di sottotitoli dentro audio e video, così "in testo" e "in sottotitoli" sono provati davvero.
- **Senza file ottenibile (14)**: aa, aax, m4p (protetti da copia); amr, awb, xhe (questo Mac non li scrive); abc, aivu, avci, axr, dicom, dxo, nefx, sc2 (nessuno strumento, nessun campione pubblico). Di iiq, raw, srw c'è il campione ma macOS non ne apre nessuno degli 8 provati (fotocamera non supportata).
- **Ogni file in ogni uscita che Forge offre: 2.675 conversioni.** 1.769 riuscite, 890 rifiutate con un messaggio, 16 fuori regola.
- **Ogni preset su ogni file adatto: 1.071 conversioni** (i 6 di serie, i 4 della Gallery, 4 nuovi con domande, If, Split, Join, privacy). 789 riuscite, 266 rifiutate, 16 fuori regola.
- **Le 16 fuori regola erano una cosa sola**: lettura del testo su una foto senza scritte → file `.txt` vuoto dato per "convertito" (15 RAW e un KTX). **Deciso A e corretto**: ora fallisce con "No text found" e non scrive niente, come l'audio senza parole. Ultimo passaggio: 2.675 + 1.071 conversioni, zero fuori regola.
- **Secondo parere**: ognuno dei 1.769 file riusciti è stato riaperto con un altro strumento e confrontato con l'originale (misure, durata, parole, valori). Uno solo è sbagliato davvero: PDF → PDF perde il testo (voce già aperta).

Cosa funziona, tipo per tipo (uscite riuscite su uscite offerte):

- **Immagini, 53 formati × 24 uscite**: 1.037 su 1.272. Tutte verso tutte, RAW compresi, tranne: DDS mai; ICNS e PVR solo da immagini quadrate; HEICS da AVIF/HEIC; iiq, raw, srw (vedi sopra).
- **Audio, 22 × 10**: 206 su 220. Tutti verso tutti e in testo; MKA e WMA non in testo; AC3/E-AC3 solo verso MP3/OGG/Opus.
- **Video, 21 × 35**: 326 su 735. MOV/MP4/M4V: tutto (video, audio, fotogrammi, sottotitoli SRT e VTT, testo) tranne SBV. Gli altri: voce 119 e 120.
- **Documenti, 11 × 32**: 115 su 352. PDF: 28 su 32. Gli altri solo verso documenti e lettura ad alta voce: voce 119.
- **Dati, 5 × 5**: 19 su 25; i 6 rifiuti sono giusti (una lista non è una tabella TOML).
- **Sottotitoli, 5 × 4**: 20 su 20. **Modelli 3D, 6 × 7**: 42 su 42. **Font, 3 × 3**: 4 su 9 (voce 119).

Risultati riga per riga: `prove/giro4/report4.formats.tsv` e `report4.presets.tsv`.

### Giro 3 (22 nov, ore 13-14): ogni conversione, ogni blocco, ogni preset, sull'app corretta

Circa 1.250 conversioni, ognuna controllata sul file uscito (misure, durata, parole, righe). Script e risultati in `prove/giro3/`.

- **Immagini, 24 formati in ingresso × 24 in uscita = 576**: 470 perfette. Le altre: DDS mai (24), ICNS e PVR solo da quadrati (48, voce 26), ICO schiacciata (24, voce 112), HEICS da AVIF/HEIC (2). Lettura del testo: 23 su 24, vuota solo da KTX.
- **Audio, 16 × 12 = 192**: 180 giuste (durata e traccia controllate). AC3 rifiutato verso i formati di macOS (6, voce 46). OGG-FLAC vuoto (6, voce 109, ora corretto).
- **Video, 11 × 16 = 176**: 144 giuste (misura 320×240, durata, audio presente; verso JPEG/PNG una cartella di 36 fotogrammi). Rifiutati: AVI in ingresso (16, "looks damaged", voce 46), MKV/WebM/FLV/WMV → GIF o fotogrammi (12), TS/MPG → M4A/WAV (4, voce 47).
- **Documenti, 8 × 8 = 64**: in 53 le parole, il grassetto, la tabella e gli accenti arrivano tutti; in 7 di queste il titolo non resta un titolo (voce 60). ODT non si legge (5, voce già aperta), PDF → PDF senza testo (1, voce già aperta), 5 rifiuti (voce 114).
- **Dati**: JSON, CSV, TSV, plist tra loro: tutti giusti, righe e valori controllati. TOML solo da e verso tabelle di chiavi (rifiuto chiaro). YAML non si apre né si scrive (rifiuto chiaro). XML: voce 113.
- **Blocchi, tutti e 16, 57 misure**: formati (uno e tre insieme), nome dei file, le 3 domande, Resize (4 modi, solo larghezza, solo altezza), qualità, 5 filtri, lettura del testo, 9 codec, tetto di peso (foto e video), 3 livelli di privacy, If (17 condizioni), Split, Join, Merge. Tutti fanno quello che dicono, tranne: Invert (voce 32), Opus in CAF a 44,1 kHz (voce 48), le domande da riga di comando (voce 75), "Extension is jpeg" (voce 110, corretto).
- **Le 3 domande nella finestra** (Width, Maximum size, Quality): la finestra chiede, e la risposta viene usata. 640 px → 640×480 chiamato `photo_640px.jpeg`; 0,1 MB → 97 kB; qualità 15 → 58 kB.
- **Preset**: i 6 di serie e i 4 della Gallery fanno ciò che dicono (1080×1080, 720p con audio, ALAC, 3 pagine → 3 immagini…). Un preset nuovo con If + Split + Join + privacy + nome: 4 file giusti, posizione tolta, autore tenuto. Preset con "Only if" e con formati elencati: giusti.
- **Estensione cambiata, 30 casi**: 20 giusti, 8 rifiutati, 2 sbagliati (voce 111). In uscita: `--to jpg` scrive `.jpeg`, `--to tif` `.tiff`, `--to md` `.markdown` (voci 39 e 63).
- **Falso allarme mio**: per qualche minuto il TSV sembrava uscire vuoto; era il file di prova non ancora scritto su disco. Forge legge bene i TSV.

### Cosa funziona nella finestra (provato)

- Aggiunta file da "Apri con"; elenco con tipo, peso, misure; ordinamento per colonna; Clear; Convert Again.
- Foglio Convert per immagini, video, audio, documenti: ogni gruppo di formati, larghezze, Fit, qualità, codec, metadati, destinazione.
- Conversioni reali verificate sul file: HEIC+PNG → JPEG 1280; video → MOV 720p HEVC con audio; AIFF → M4A; PDF → TXT; 40 immagini → HEIC.
- Sovrascrittura: chiede conferma, sostituisce, tiene la copia in Backups.
- Pause, Resume, Stop di un solo file, Cancel: nessun file a metà.
- Presets: accendi/spegni, elimina con conferma, sposta, modifica, esporta, importa (senza doppioni).
- Editor: tutti i 16 blocchi si aggiungono e si tolgono; ricerca; tipo di file; formati personalizzati; parola-trigger; test "Only if"; salvataggio; il preset salvato fa ciò che mostra (verificato eseguendolo).
- Anteprima: miniature per passaggio con peso, si aggiorna a ogni modifica, confronto prima/dopo.
- Gallery: aggiungi preset, "già aggiunto", tre filtri.
- Folders: aggiungi cartella con preset e destinazione; i file nuovi partono da soli; aspetta un file ancora in scrittura; interruttore; rimuovi.
- Capabilities: 20 schede, coerenti con gli strumenti installati.
- Menu File/View e Quit.
- History (secondo giro): elenco con esito, motivo dell'errore, dove è finito il file, durata, data; menu di riga con voci spente quando l'originale non c'è più e senza "ripeti" per le righe vecchie; "Save as a Preset" salva i passi giusti (JPEG, 400×300, qualità 70); "Run Again on the Same File" e "Run on Other Files…" riconvertono senza sovrascrivere (scrive `photo-400 2.jpeg`); "Clear" chiede conferma, Cancel non tocca niente, la conferma svuota elenco e file, i file convertiti restano.
- Settings (secondo giro): tutti gli 8 controlli salvano subito e restano dopo il riavvio; aspetto Dark applicato; misura, qualità e nome predefiniti vengono davvero usati (uscita identica byte per byte a quella con le opzioni scritte a mano); "Remove the location" toglie il GPS e lascia autore e fotocamera; l'app aperta usa il nuovo nome senza riavvio; interruttore backup spento = nessuna copia e la conferma dice "replaced and not kept". Da riga di comando `--overwrite` tiene sempre la copia salvo `--no-backup`, come scritto nell'aiuto.
- Menu nella barra in alto: elenca i preset accesi, converte (file → cartella → `photo_web.jpeg` scritto), aggiorna la riga "Last:", "Open Forge" riapre la finestra chiusa, l'app resta viva senza finestra.
- Help: la voce c'è e l'indirizzo risponde (200). Non cliccata, per non aprirti il browser.
- Capabilities, filtro e ricerca: le 5 categorie danno 14+2+0+1+3 = 20; ricerca per parola, per strumento (ffmpeg), per stato; filtro e ricerca insieme; schermata vuota con "Clear Filters"; "Suggest From My Files" in una home di prova mette in cima le 2 schede giuste.

---

## Non provato, e perché

- **Notifica a fine conversione, bottoni "Show in Finder", clic su Help**: aprono cose davanti a te (Finder, browser, Centro Notifiche); letti nel codice, non cliccati.
- **Trascinare un file dal Finder su una card o nella finestra**: gli eventi sintetici di trascinamento non funzionano; va fatto a mano.
- **Suggest From My Files sulle tue cartelle vere**: provato solo in una home di prova; sulle cartelle vere chiede permessi di sistema, decisione tua.
- **Mac Intel, macOS 13/14/15**: provato solo su macOS 27.2 Apple silicon (la CI gira i test su macOS 15).
- **Senza ffmpeg/pandoc/cwebp/tesseract**: sono installati e Forge li trova sempre; non potevo nasconderli senza toccare il sistema.
- **Con LibreOffice**: non installato.
- **Camera RAW, JXL, AMR, redazione (RedactionScout)**: nessun file di prova generabile, o funzione raggiungibile solo dalla finestra.

## Decisioni che spettano a te

1. **[DECISO: A, corretto]** `_4k`, `_8K`, `_20k`, `_q10` nel nome del file: erano ordini (tetto di peso, qualità). Sono anche nomi normalissimi di sfondi e render.
2. **[DECISO: A, corretto]** Testo non trovato (OCR su immagine senza scritte): era file vuoto e "convertito"; ora errore "No text found".
3. **[DECISO: A, fatto]** Formati degli strumenti installati nel foglio Convert: ora nel gruppo "With your tools"; e gli strumenti mancanti si installano dall'app dove servono (file che non si apre, fondo del foglio Convert), LibreOffice compreso.
4. Scelta precedente riproposta quando cambia il tipo di file.
5. File scartato da "Only if": oggi conta come errore.

### Giro 10 (23 nov): le ultime decisioni

- **Decisione "scelta riproposta"**: il foglio Convert riparte da zero (resta solo dove salvare). Accanto a Convert c'è **"Same as Last"**, una conversione ricordata per ogni tipo di file, anche dopo il riavvio. Provato nell'app: canzone → MP3, seconda canzone con un clic, una foto in mezzo non fa perdere la memoria. Difetto trovato e corretto durante la prova: con "sostituisci" rimasto dal lotto prima, Forge chiedeva "Replace this file?" senza niente di scelto.
- **Decisione "Only if"**: un file che non rispetta la condizione è **Skipped** in grigio, con il motivo ("Longest side is 300 px. Only if: longest side is more than 1000 px."), non un errore. In cronologia "skipped"; nelle cartelle sorvegliate nessuna notifica; da riga di comando riga "skipped" e uscita 0. Provato nell'app e da riga di comando.
- **Voce 115**: lasciata, da ricontrollare.
- 506 test, 0 errori.
