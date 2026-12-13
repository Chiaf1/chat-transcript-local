# Copione della prova (inventato)

Una finta discovery di circa 5 minuti tra **A** (chi registra, al microfono) e **B** (l'altra persona, nella traccia in uscita). Nomi, azienda e numeri sono inventati.

Come si usa, a due voci da soli:
1. Registra solo le battute di B in un file, dal microfono fisico (come `registra.sh`): mentre registri, le battute di A le leggi a mente, così restano le pause giuste.
   `pw-record --target "$(sed -n 's/^microfono=//p' ~/.config/chat-transcript-local/config)" -P '{ node.dont-move=true }' ~/registrazioni/voce-b.wav` (Ctrl-C alla fine).
2. Avvia `scripts/registra.sh prova-finta`; in un altro terminale fai partire `pw-play ~/registrazioni/voce-b.wav` e leggi ad alta voce le battute di A nelle pause. Ctrl-C su `registra.sh` alla fine.

Si legge con calma, senza correre. Le battute numerate servono a ritrovare le frasi da controllare.

---

**A1.** Buongiorno, mi senti bene? Prima di cominciare: ti va bene se registro la chiamata? La uso solo per scrivere gli appunti, e resta sul mio computer.

**B1.** Sì, ti sento bene, e per me va bene registrare.

**A2.** Perfetto, grazie. Allora, oggi vorrei capire come è fatta una tua settimana di lavoro tipo, e quali attività ti portano via più tempo.

**B2.** Allora, io seguo la parte tecnica per una decina di clienti piccoli. Il lunedì mattina controllo sempre i backup del fine settimana, uno per uno, e di solito ci metto un paio d'ore.

**A3.** Un paio d'ore ogni lunedì. E come li controlli, a mano o con qualche strumento?

**B3.** Quasi tutto a mano. Apro i report che arrivano per email, guardo se ci sono errori, e quando qualcosa non torna entro nel server e rilancio il lavoro.

**A4.** Capito. Quante volte capita che qualcosa non torni?

**B4.** Diciamo una volta su cinque. Ma quando succede, può volerci anche mezza giornata, perché devo capire se è un problema di spazio, di rete o di permessi.

**A5.** Questo è interessante. Se un agente facesse il primo controllo e ti preparasse un riassunto, quanto tempo ti farebbe risparmiare, secondo te?

**B5.** Forse un'ora e mezza ogni lunedì. Però non vorrei che rilanciasse i lavori da solo, almeno all'inizio. Preferisco decidere io.

**A6.** Chiaro, quindi lettura sì e azioni no, finché non ti fidi. Passiamo ad altro: ci sono attività che fai di rado ma che ti spaventano?

**B6.** Sì, il rinnovo dei certificati. Lo faccio forse quattro volte l'anno, ma se sbaglio si ferma il sito del cliente. Ogni volta devo ritrovare gli appunti della volta prima.

**A7.** Gli appunti dove li tieni adesso?

**B7.** In un file di testo sul mio portatile. Non è il massimo, lo so, ma funziona.

**A7b.** E le richieste dei clienti come ti arrivano? Telefono, email, un sistema di ticket?

**B7b.** Un po' di tutto, purtroppo. La maggior parte arriva per email, ma i clienti più vecchi preferiscono telefonare, e allora devo scrivermi tutto io mentre parlo. Il martedì e il giovedì sono i giorni peggiori, perché arrivano le richieste accumulate.

**A7c.** Quante richieste ricevi in una settimana normale, più o meno?

**B7c.** Tra trenta e quaranta. Molte sono semplici, tipo reimpostare una password o aggiungere un utente a una cartella condivisa. Quelle mi prendono cinque minuti l'una, ma sommate fanno quasi mezza giornata.

**A7d.** E secondo te quali di queste potrebbe fare qualcun altro, o qualcosa d'altro, senza che tu debba controllare ogni volta?

**B7d.** Aggiungere un utente a una cartella, forse sì, se c'è una lista chiara di chi può vedere cosa. Reimpostare le password invece no, perché prima devo essere sicuro che dall'altra parte ci sia davvero la persona giusta.

**A8.** Ha senso, l'identità è il punto delicato. Tornando agli appunti: non ti giudico, anch'io faccio così. E l'ultima cosa: quali sono le operazioni che secondo te non si possono annullare?

**B8.** Cancellare dati, sicuramente. E cambiare le regole del firewall in produzione, perché se chiudi la porta sbagliata nessuno riesce più a entrare, nemmeno tu.

**A9.** Questa me la segno: il firewall in produzione è un'operazione da non lasciare all'agente. Ti torna se per la prossima volta preparo una mappa delle attività, con tempi e rischi, e tu la correggi?

**B9.** Mi torna. Mandamela entro venerdì, così la guardo con calma nel fine settimana.

**A10.** Perfetto. Allora riassumo: controllo dei backup il lunedì, circa due ore, candidato buono per un agente che legge e riassume. Certificati, quattro volte l'anno, rischiosi ma rari. Firewall e cancellazioni: fuori dal perimetro.

**B10.** Esatto, hai capito bene. Aggiungerei solo che i backup di tre clienti hanno un formato diverso dagli altri, quindi attenzione.

**A11.** Ottimo, me lo segno: tre clienti con un formato diverso. Grazie mille, ci sentiamo venerdì.

**B11.** Grazie a te, buona giornata.
