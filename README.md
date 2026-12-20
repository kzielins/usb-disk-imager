# usb-disk-imager

**Author:** Krzysztof Zielinski ([github.com/kzielins](https://github.com/kzielins)) | **License:** MIT | **Version:** 2.3.1

Non-destructive CLI/TUI: compressed, SHA256-verified USB disk images over SSH or on the NAS.

## Prosta ścieżka (zalecana)

Pełny opis: **[docs/HOWTO-MAC-TO-NAS.md](docs/HOWTO-MAC-TO-NAS.md)**

**v2.2.9:** po podsumowaniu menu TAK/NIE (strzałki) → detach na NAS z weryfikacją `dd`/`gzip` → auto `udi-status`. `udi-diag` = jeden dump diagnostyczny. Live size w statusie (dowód że plik rośnie).

```bash
cd ~/src/usb-disk-imager
git fetch origin && git checkout main && git reset --hard origin/main

./bin/usb-disk-imager --host kznas3-1 --user admin --lang pl

./bin/udi-status --host kznas3-1 --user admin \
  --dir /share/homes/kzielins/images_vmware/kznas3-1-sdc-Windows-EFI-20261126 --watch

./bin/udi-diag --host kznas3-1 --user admin \
  --dir /share/homes/kzielins/images_vmware/kznas3-1-sdc-Windows-EFI-20261126
```

**v2.3.1 (boot na Macu):** obraz zostaje na NAS. Mac startuje QEMU z lokalnej nakładki (`make mac-boot`). Stary `.img.gz` najpierw `make mac-convert`. Instrukcja: **[docs/HOWTO-MAC-BOOT.md](docs/HOWTO-MAC-BOOT.md)**.

```bash
cd ~/src/usb-disk-imager && git fetch origin main && git switch main && git pull --ff-only && make mac-boot HOST=<nas> USER=admin DIR=/share/homes/<user>/images_vmware/<katalog>
```

**v2.3.0 (qcow2 / QNAP Virtualization Station):** obraz `*.qcow2.img` skompresowany w środku — startuje w Virtualization Station **bez rozpakowania** (`--image-format auto|qcow2|stream`). Inspekcja tylko do odczytu (GPT/MBR, UEFI/BIOS, Windows/Linux, BitLocker) → `<obraz>.inspect.txt`, instrukcja VM `<obraz>.vm.md` i `<obraz>.libvirt.xml`. Nowe: `bin/udi-inspect`, `bin/udi-to-qcow2` (stare `.img.gz/.img.zst` → qcow2 z weryfikacją SHA-256), `bin/udi-vm-def`. Wnioski i źródła: **[docs/WNIOSKI-QCOW2-QNAP.md](docs/WNIOSKI-QCOW2-QNAP.md)**, komendy: [HOWTO §5](docs/HOWTO-MAC-TO-NAS.md#5-v230--obraz-qcow2-startuje-w-virtualization-station-bez-rozpakowania).

## Notes
- Do `/dev/sdX` użyj **`admin`/`root`**.
- Default = dry-run; zapis po TAK w menu / `--execute`.
- Brak `zstd` na QTS → `.img.gz` (OK).
- Brak `qemu-img` na hoście → tryb `auto` wraca do `.img.zst`/`.img.gz`; później `bin/udi-to-qcow2`.
- Slimming: [docs/IMAGE-SLIMMING.md](docs/IMAGE-SLIMMING.md)
