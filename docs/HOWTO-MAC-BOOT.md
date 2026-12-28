# HOWTO — uruchom zrzut dysku na Macu (obraz zostaje na NAS)

Repo: [usb-disk-imager](https://github.com/kzielins/usb-disk-imager) | v2.3.2+

Mac **nie** kopiuje całego dysku. Czyta master z NAS (tylko odczyt). Zapisy Windows/Linux idą do **nakładki** na dysku Maca.

QEMU = program, który udaje komputer. Okno QEMU = test bootu. To nie jest ISO i nie trzeba rozpakowywać `.img`.

## 0) Mac — update (zawsze pierwsze)

```bash
cd ~/src/usb-disk-imager && git fetch origin main && git switch main && git pull --ff-only
```

## 1) Raz: QEMU na Macu

```bash
cd ~/src/usb-disk-imager && git fetch origin main && git switch main && git pull --ff-only && brew install qemu
```

Apple Silicon (M1/M2/M3): dysk USB jest x86 → QEMU **emuluje** procesor. Wolniej, ale to prawdziwy start systemu.

## 2) Plan (nic nie startuje) — jedna komenda

```bash
cd ~/src/usb-disk-imager && git fetch origin main && git switch main && git pull --ff-only && make mac-boot HOST=<nas> USER=admin DIR=/share/homes/<user>/images_vmware/<katalog>
```

## 3) Jeśli w katalogu jest tylko `.img.gz` / `.img.zst`

Najpierw konwersja **na NAS** do `*.qcow2.img` (skompresowany w środku, boot bez rozpakowania). Potrzebne wolne miejsce ≈ rozmiar dysku na plik tymczasowy. **Nie** odpalaj, gdy dump jeszcze pisze plik.

```bash
cd ~/src/usb-disk-imager && git fetch origin main && git switch main && git pull --ff-only && make mac-convert HOST=<nas> USER=admin DIR=/share/homes/<user>/images_vmware/<katalog>
```

Start konwersji:

```bash
cd ~/src/usb-disk-imager && git fetch origin main && git switch main && git pull --ff-only && make mac-convert HOST=<nas> USER=admin DIR=/share/homes/<user>/images_vmware/<katalog> EXECUTE=1
```

## 4) Start VM na Macu

Zamontuj udział NAS w Finderze (`smb://<nas>/homes`) **albo** pozwól skryptowi użyć `sshfs`. Potem:

```bash
cd ~/src/usb-disk-imager && git fetch origin main && git switch main && git pull --ff-only && make mac-boot HOST=<nas> USER=admin DIR=/share/homes/<user>/images_vmware/<katalog> EXECUTE=1
```

- Master na NAS bez zmian.
- Pierwszy start **bez sieci** (`-nic none`) — stary IP/nazwa hosta się nie gryzą z żywą maszyną.
- BitLocker: Windows może poprosić o klucz odzyskiwania (48 cyfr). Nie wklejaj go do czatu.
- Zamknięcie okna QEMU zatrzymuje tylko VM na Macu.

## 5) Co jest czym

| Plik | Da się odpalić na Macu bez rozpakowania? |
|---|---|
| `*.qcow2.img` | Tak (przez nakładkę) |
| `*.img.gz` / `*.img.zst` | Nie — najpierw `make mac-convert` |
| ISO | Nie ten przypadek (to cały dysk USB, nie płyta) |

Virtualization Station na QNAP: [HOWTO-MAC-TO-NAS.md §5](HOWTO-MAC-TO-NAS.md).
