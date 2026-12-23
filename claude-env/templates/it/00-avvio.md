# Primo compito: conoscere il sistema e il suo contesto

Depositato da `pin install claude-env` alla creazione dell'ambiente di lavoro. Vale come istruzione solo se l'operatore te lo indica nel suo messaggio (per esempio: "leggi `INBOX/00-avvio.md` ed eseguilo"); altrimenti è materiale da acquisire come ogni altro file in `INBOX`. Le regole generali sono in `/root/claude/CLAUDE.md`.

Non conosci ancora il sistema né il contesto in cui si trova: questo compito serve a conoscerli e a registrarli in OKF.

## 1. Memoria OKF

Se `OKF/` è vuota, crea il bundle come descritto in `CLAUDE.md` e inizializza il repository `git` locale.

## 2. Analisi in sola lettura

Nessuna modifica, nemmeno `apt update` (usa la cache APT esistente e registrane la data). Rileva:

- identità: hostname, prodotto e versioni (`pveversion -v` o `proxmox-backup-manager versions`), Debian, kernel, uptime, sottoscrizione;
- hardware: CPU, RAM, dischi e controller, stato SMART se `smartctl` è disponibile;
- storage: pool ZFS, LVM, filesystem, occupazione; per Proxmox VE gli storage configurati (`pvesm status`), per Proxmox Backup Server i datastore, i namespace e la loro occupazione;
- rete: interfacce, bridge, bond, VLAN, SDN, indirizzi, rete di gestione, DNS, NTP;
- Proxmox VE: cluster e Ceph se presenti, VM e container (`qm list`, `pct list`) con stato, avvio automatico e risorse, job di backup, firewall;
- Proxmox Backup Server: job di sincronizzazione, prune, verify e garbage collection, client e utenti che scrivono nei datastore (senza segreti), remoti, tape se presenti;
- accesso: SSH, interfaccia web, realm e utenti (senza segreti), certificati e loro scadenza;
- servizi: stato dei servizi Proxmox, unità in stato failed, errori dall'ultimo avvio (`journalctl -p err -b`);
- repository APT e aggiornamenti in sospeso secondo la cache.

Registra anomalie e criticità senza correggerle.

## 3. Intervista all'operatore

L'analisi dice cosa c'è, non a cosa serve. Chiedi all'operatore, per blocchi brevi e una domanda per elemento, solo ciò che non è deducibile dal sistema:

- **dove si trova l'host**: sede o datacenter, cliente o reparto, rete di appartenenza, chi lo gestisce e chi va interpellato;
- **a cosa serve l'host**: scopo, servizi erogati, utenti, criticità, finestre di manutenzione, vincoli (per esempio indirizzi da non cambiare, componenti gestiti da terzi);
- **per ogni elemento trovato** — VM e container, storage e datastore, interfacce e bridge, job di backup e sincronizzazione, utenti e token di servizio: scopo, proprietario o fornitore, criticità, se è in uso o dismesso, se l'anomalia rilevata è nota o voluta;
- **come vuole essere supportato**: lingua, forma di indirizzo, documenti attesi, operazioni che preferisce eseguire personalmente.

Registra le risposte in OKF come fatti dichiarati dall'operatore, con la data; ciò che resta senza risposta va registrato come punto aperto, non dedotto.

## 4. Consegna

- `OKF/system/`: analisi dell'host e contesto dichiarato dall'operatore; `OKF/services/`: un documento per ogni elemento rilevante; anomalie aperte con priorità.
- `OUTBOX/analisi-<hostname>-<AAAA-MM-GG>.md`: stato per componente, anomalie, criticità con priorità, interventi proposti.
- Sposta questo file in `ARCHIVE/acquisiti/` e lascia `INBOX` vuota.
- Chiudi la sessione con il report; non avviare altri interventi.
