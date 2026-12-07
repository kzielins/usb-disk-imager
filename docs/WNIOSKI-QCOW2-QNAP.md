# Wnioski: obraz dysku USB, który QNAP uruchamia bez rozpakowania (qcow2)

Wersja narzędzia: **v2.3.0** · Stan wiedzy: 2026-12-07 · Status każdego faktu: ✅ zweryfikowane (źródło albo test), ⚠️ niezweryfikowane (sprawdź na NAS).

## TL;DR

1. **Tak, jest taki format: qcow2 z wewnętrzną kompresją.** To natywny format dysków QEMU/KVM, na którym stoi QNAP **Virtualization Station**. Każdy klaster (64 KiB) jest osobno skompresowany (zlib, opcjonalnie zstd), a QEMU czyta go wprost — **bez rozpakowania całego pliku**. ✅ [QEMU qemu-img][qemu-img]
2. Zapisy maszyny wirtualnej trafiają do pliku **już bez kompresji** („the compression is read-only”). Dlatego obraz-master zostaje tylko do odczytu, a VM pisze do **nakładki** (overlay qcow2 z `-b master`). ✅ [QEMU qemu-img][qemu-img], test w `tests/run-tests.sh`
3. Obecne `.img.gz` / `.img.zst` **nie** są montowalne ani bootowalne bez rozpakowania. ✅ (gzip/zstd to strumień, nie format dysku)
4. Virtualization Station sama trzyma dyski VM jako **qcow2 z rozszerzeniem `.img`** (`qemu-img info` na jej dysku pokazuje `file format: qcow2`). ✅ [Xeve][xeve] · Support QNAP: VS rozpoznaje `.img`, który w środku jest qcow2. ⚠️ (relacja z bloga) [cbtc][cbtc]
5. Okno **Use existing image / Add Existing Hard Disk** pokazuje tylko pliki `*.img`. ✅ [community 4.1.1.130][qcomm-img] → dlatego narzędzie zapisuje **`<nazwa>.qcow2.img`**.
6. Na QNAP jest gotowy `qemu-img` z Virtualization Station: **`/QVS/usr/bin/qemu-img`**, uruchamiany z `LD_LIBRARY_PATH=/QVS/usr/lib:/QVS/usr/lib64`. ✅ (3 niezależne relacje) [Xeve][xeve] [qnapclub][qnapclub] [cbtc][cbtc] · Wersja QEMU w VS: ⚠️ **nieznana** (QNAP jej nie publikuje) — sprawdź komendą z sekcji 5.

## 1. Formaty a Virtualization Station (VS 4.x, KVM/QEMU)

| Format | VS natywnie | Kompresja wewnętrzna | Start/montaż bez rozpakowania | Status / źródło |
|---|---|---|---|---|
| **qcow2** (jako `.img`) | Tak — własny format dysków VS | **Tak** (zlib; zstd od QEMU 5.1) | **Tak** (odczyt), zapis nieskompresowany | ✅ [QEMU][qemu-img], [Xeve][xeve]; ⚠️ przyjęcie *Twojego* pliku w **Use existing image** — sprawdź pierwszy raz na NAS |
| raw `.img` | Tak (**Use existing image**) | Nie (tylko sparse) | Tak | ✅ [FAQ QNAP IMG][qnap-img]; błąd importu raw naprawiony w VS 4.1.1.130 [notes][vs41130] |
| vmdk (monolithicSparse) | Przez **Tools → Image Converter** (.vmdk/.vdi → .img) | Nie | Nie w VS — wymaga konwersji | ✅ [VS4 tutorial][vs4] |
| vmdk **streamOptimized** | W OVA/OVF (import) | Tak (deflate) | Nie — format do przesyłania; import konwertuje | ✅ kompresja [QEMU][qemu-img]; ⚠️ zachowanie importu VS |
| vhd / vhdx | QEMU czyta (vpc / vhdx) | Nie | QEMU tak; VS UI — brak w dokumentacji | ✅ QEMU [block drivers][qemu-blk]; ⚠️ VS |
| OVA / OVF / VMX / QVM | **Import** (*Supported File Types for Import*) | OVA/OVF: streamOptimized; QVM: opcja **Compress images** przy eksporcie | Nie — import rozpakowuje/konwertuje do własnego katalogu | ✅ [VS4 tutorial][vs4] |
| `.img.gz` / `.img.zst` (stare wyniki tego narzędzia) | Nie | Tak (strumień) | **Nie** | ✅ — użyj `bin/udi-to-qcow2` |

VS 4.2.0.281 dodała **Instant Import** („starts a VM directly from its original disk files with no format conversion”) — lista obsługiwanych formatów nie jest opublikowana. ⚠️ [notes 4.2.0.281][vs420]

**Wniosek:** jedynym formatem, który jednocześnie (a) jest natywny dla VS, (b) jest skompresowany w środku i (c) startuje bez rozpakowania, jest **qcow2 z kompresją**.

## 2. Odpowiedzi na Twoje pytania

**Czy mogę eksportować i mapować dyski podłączone po USB?**
- Narzędzie robi obraz dysku USB **od razu w qcow2** (`--image-format qcow2`, domyślnie `auto`) — bez etapu `.img.gz`.
- VS potrafi też podać fizyczne urządzenie USB do VM (**USB passthrough**, „Maximum number of physical USB connections: up to 4 per VM”). ✅ [VS4 tutorial][vs4] **Nie polecam** tego dla dysków z danymi: VM pisze wtedy **na oryginał** (Windows przy starcie zapisuje dziennik, pagefile, aktualizacje). Do odzysku zawsze obraz + nakładka.

**Czy skrypt może sam rozpoznać Windows / Linux / inne, UEFI / BIOS i przygotować maszynę?**
Tak (v2.3.0):
- `bin/udi-inspect` — tylko odczyt, bez montowania: GPT/MBR, UEFI/BIOS, system (Windows/Linux/macOS), systemy plików partycji, **BitLocker**, LUKS. Wynik trafia do `<obraz>.inspect.txt` i manifestu.
- `bin/udi-vm-def` (wołany automatycznie przy zrzucie) — `<obraz>.vm.md` (instrukcja klik-po-kliku dla VS z angielskimi nazwami) i `<obraz>.libvirt.xml` (referencyjny XML dla zwykłego KVM).
- Jedyna Twoja decyzja: **na którym NAS** ma działać VM (`--vm-nas NAS2` albo `NAS3`) — plik qcow2 kopiujesz tam jak zwykły plik, kompresja zostaje.

**Stary adres IP i nazwa hosta (P2V)?** Pierwszy start zawsze **bez sieci** albo na **izolowanym Virtual Switch** (switch bez portu Ethernet). ✅ [tryby sieci VS][qnap-net] Dopiero po zmianie IP/nazwy hosta w gościu przełączasz na **Bridged**.

## 3. Jak działa tryb qcow2 w `usb-disk-imager` (i dlaczego 2 odczyty USB)

`qemu-img` **nie czyta z potoku** (stdin) — wymaga pliku/urządzenia z dostępem swobodnym. ✅ (test: `'file' driver requires '/dev/stdin' to be a regular file`). Na QTS brakuje `mkfifo` i zwykle `nbd`. Wybrane podejście (najprostsze i odporne):

| Etap | Co | Czyta USB? |
|---|---|---|
| 1 `qcow2-convert` | `qemu-img convert -p -f raw -O qcow2 -c -o compression_type=zlib /dev/sdX <obraz>.qcow2.img` (urządzenie otwarte tylko do odczytu — to *źródło* konwersji) | tak |
| 2 `sha256` | `dd if=/dev/sdX | sha256sum` → `<obraz>.sha256` (ta sama semantyka co dotąd: hash **surowego dysku**) | tak |
| 3 `qcow2-verify` | SHA-256 zawartości qcow2 widzianej przez gościa (porcje `qemu-img dd` po 256 MiB w katalogu obrazu) == etap 2 → `<obraz>.content-sha256.txt` | nie |

Koszt: ~2× czas czytania USB. Alternatywy odrzucone: `tee` do qemu-img (niemożliwe), fifo (brak na QTS), nbd (brak modułu ⚠️), surowy plik tymczasowy (potrzeba 100% rozmiaru dysku). Po sukcesie master dostaje `chmod a-w`. Brak `qemu-img` na hoście → automatyczny powrót do `.img.zst/.img.gz` (tryb `auto`).

Uwaga techniczna: `qemu-img dd` w QEMU 10 traktuje `count` jako **koniec** (bloki od początku), a nie długość — kod sprawdza rozmiar każdej porcji i obsługuje obie semantyki. ✅ test na QEMU 10.0.13.

## 4. Konwersja istniejących obrazów (`bin/udi-to-qcow2`)

- Wejście: `.img.gz`, `.img.zst` albo surowy `.img`. Wyjście: `<stem>.qcow2.img` obok (nie nadpisuje; zapis do `.part`, potem `mv`).
- Plik tymczasowy raw (sparse przez `dd conv=sparse`) — **potrzeba do 100% rozmiaru dysku** wolnego miejsca (`--tmp-dir` na innym wolumenie). Nigdy `/tmp` na QNAP (RAM-dysk).
- Weryfikacja: SHA-256 rozpakowanego raw == `<wejście>.sha256` z czasu zrzutu, potem SHA-256 zawartości qcow2 == to samo. Niezgodność = stop, brak wyniku.
- Bez miejsca na plik tymczasowy: zrób konwersję na innym Linuksie z dużym dyskiem (ten sam skrypt).

## 5. `qemu-img` na QNAP

```bash
# SSH na NAS (admin). Sprawdzenie (tylko odczyt):
LD_LIBRARY_PATH=/QVS/usr/lib:/QVS/usr/lib64 /QVS/usr/bin/qemu-img --version
d=$(mktemp -d /share/Public/udi-probe.XXXX) && LD_LIBRARY_PATH=/QVS/usr/lib:/QVS/usr/lib64 /QVS/usr/bin/qemu-img create -q -f qcow2 -o compression_type=zstd "$d/p.qcow2" 1M && echo "zstd OK"; rm -rf "$d"
```

- `/QVS` to dowiązanie do `.qpkg/QKVM` (pakiet Virtualization Station). ✅ [qnap.net.pl][qnappl]
- Narzędzie szuka sam: `qemu-img` w PATH → `/QVS/usr/bin/qemu-img` → `/share/*/.qpkg/QKVM/usr/bin/qemu-img`; `LD_LIBRARY_PATH` ustawia tylko dla wywołań qemu-img.
- Domyślnie **zlib** (działa wszędzie). `--qcow2-compression zstd` tylko gdy test „zstd OK” przejdzie (QEMU ≥ 5.1 + zstd w buildzie ✅ [QEMU 5.1][qemu51]); inaczej narzędzie samo spada do zlib.
- Bez Virtualization Station: **Container Station** z obrazem Ubuntu i `qemu-utils`, urządzenie tylko do odczytu (`--device /dev/sdX:/dev/sdX:r`) ✅ [docker --device][docker-dev]:

```bash
docker run --rm -it --device /dev/sdX:/dev/sdX:r -v /share/<folder>/images_vmware:/out ubuntu:24.04 \
  bash -c 'apt-get update && apt-get install -y qemu-utils && qemu-img convert -p -f raw -O qcow2 -c /dev/sdX /out/<nazwa>.qcow2.img'
```
(W kontenerze nie ma etapów 2–3 — policz `sha256sum /dev/sdX` osobno.)

## 6. Uruchomienie w Virtualization Station

Pełna instrukcja generuje się w `<obraz>.vm.md`. Skrót (nazwy z UI, angielskie):

1. SSH na wybrany NAS: nakładka `qemu-img create -f qcow2 -F qcow2 -b <master>.qcow2.img <vm>-overlay.img` (master bez zmian). ✅ test. Czy VS przyjmuje dysk z plikiem bazowym (`backing file`): ⚠️ — VS sama używa łańcuchów backing przy migawkach [qnapclub][qnapclub]; jeśli nie przyjmie, użyj **kopii** mastera (`cp`, kompresja zostaje).
2. **Virtualization Station → Create Virtual Machine** → **Hard disk: Use existing image** → `<vm>-overlay.img`.
3. **Device controller: SATA** (Windows z fizycznej maszyny nie ma VirtIO; VirtIO dopiero po **Insert Guest Tools CD**). ✅ [VS4 tutorial][vs4]
4. **BIOS:** UEFI dla GPT+ESP, Legacy BIOS dla MBR z partycją aktywną — wartość podaje `udi-inspect` (`recommend_firmware`). Dokładne etykiety opcji w polu BIOS: ⚠️.
5. **Network adapter:** izolowany Virtual Switch albo brak; odznacz **Automatically start the VM after creation**. ✅ [VS4 tutorial][vs4]
6. BitLocker: VM ma inny TPM → wymagany **klucz odzyskiwania** (trzymaj w Vault, nie w czacie). Windows 11: opcja **TPM 2.0** w ustawieniach VM. ✅ [VS4 tutorial][vs4]
7. `.libvirt.xml` to wzorzec dla zwykłego KVM — na QNAP **nie** rób `virsh define` (VS trzyma własne metadane). ⚠️

## 7. Montowanie tylko do odczytu i dane WSL/Docker z obrazu Windows

Na QTS prawdopodobnie brak `nbd.ko` i `qemu-nbd`. ⚠️ Sprawdź: `ls /lib/modules/$(uname -r)/kernel/drivers/block/nbd.ko; command -v qemu-nbd`. Najprostsze drogi:

**A. Pomocnicza VM Linux w VS (bez instalowania niczego na QTS).** Utwórz małą VM Ubuntu, **Edit → Storage → Add → Add Existing Hard Disk** → nakładka obrazu Windows (nie master). ✅ [FAQ QNAP IMG][qnap-img] W VM:

```bash
sudo mount -t ntfs3 -o ro /dev/sdb3 /mnt/win          # partycja z udi-inspect: Microsoft-Basic-Data, fs=ntfs
sudo find /mnt/win/Users -iname '*.vhdx' -printf '%s %p\n'   # tylko nazwy i rozmiary
sudo modprobe nbd max_part=8
sudo qemu-nbd --read-only -f vhdx -c /dev/nbd0 '/mnt/win/Users/<user>/AppData/Local/Packages/<dystrybucja>/LocalState/ext4.vhdx'
sudo mount -o ro,noload /dev/nbd0 /mnt/wsl             # ext4 bez tablicy partycji; noload = bez odtwarzania dziennika
sudo qemu-nbd --read-only -f vhdx -c /dev/nbd1 '/mnt/win/Users/<user>/AppData/Local/Docker/wsl/disk/docker_data.vhdx'
sudo mount -o ro,noload /dev/nbd1 /mnt/docker
```

**B. Zwykły Linux z root (Ubuntu live / VM):** `qemu-nbd --read-only -c /dev/nbd0 <obraz>.qcow2.img` → `partprobe /dev/nbd0` → dalej jak w A. ✅ `--read-only` [qemu-nbd][qemu-nbd]

**C. libguestfs:** `guestmount --ro -a <obraz>.qcow2.img -i /mnt/win`, potem `guestmount --ro -a <ext4.vhdx> -m /dev/sda /mnt/wsl`. ✅ [guestmount][guestmount]

- Ścieżki WSL/Docker: `…\LocalState\ext4.vhdx` (dystrybucje ze Sklepu), `…\Docker\wsl\disk\docker_data.vhdx` (nowszy Docker Desktop) albo `…\Docker\wsl\data\ext4.vhdx` (starszy) — ⚠️ zależne od wersji; dystrybucje z `wsl --import` leżą tam, gdzie je zaimportowano. Zawsze szukaj `find -iname '*.vhdx'`.
- Wolumeny Dockera w `docker_data.vhdx`: katalog `…/docker/volumes/<nazwa>/_data` — ⚠️ dokładny prefiks sprawdź `find -maxdepth 4 -name volumes`.
- BitLocker na partycji Windows: `cryptsetup bitlkOpen --readonly` (cryptsetup ≥ 2.3) z kluczem odzyskiwania z Vault. ✅ [cryptsetup][cryptsetup]
- Zasada danych: do czasu wdrożenia Presidio — tylko **nazwy i rozmiary** plików, bez czytania treści.

## 8. Co jest niezweryfikowane (do sprawdzenia na pierwszym NAS)

1. Wersja QEMU w Virtualization Station i obsługa `compression_type=zstd` (komenda w sekcji 5).
2. Czy **Use existing image** przyjmuje qcow2 `.qcow2.img` zrobiony poza VS (spodziewane: tak — VS sama używa qcow2 w `.img`).
3. Czy VS przyjmuje nakładkę z `backing file` (jeśli nie: kopia mastera).
4. Dokładne etykiety opcji w polu **BIOS** i przełączania sieci w Twojej wersji VS.
5. Formaty obsługiwane przez **Instant Import** (VS 4.2).
6. Obecność `nbd`/`qemu-nbd` na QTS.

## Źródła

[vs4]: https://www.qnap.com/en-us/how-to/tutorial/article/how-to-use-virtualization-station-4
[qnap-img]: https://www.qnap.com/en/how-to/faq/article/how-to-import-img-files-in-virtualization-station
[qcomm-img]: https://community.qnap.com/t/problems-importing-converted-qcow2-to-img-disk-image-into-vm/6484
[vs420]: https://community.qnap.com/t/virtualization-station-4-2-0-281-released/6790
[vs41130]: https://www.nasclub.de/thread/66374-virtualization-station-4-1-1-130-released/
[xeve]: https://www.xeve.de/wp/2022/12/shrinking-a-qnap-virtualization-station-disk-image/
[qnapclub]: https://forum.qnapclub.de/thread/61522-linux-vm-startet-nicht-automatisch/
[cbtc]: https://blog.cbtc.tech/xpuJvlXULpOg
[qnappl]: https://forum.qnap.net.pl/llms/app-virtualization-station.md
[qnap-net]: https://www.qnap.com/en/how-to/tutorial/article/networking-modes-of-virtualization-station
[qemu-img]: https://www.qemu.org/docs/master/tools/qemu-img.html
[qemu-blk]: https://www.qemu.org/docs/master/system/qemu-block-drivers.html
[qemu-nbd]: https://www.qemu.org/docs/master/tools/qemu-nbd.html
[qemu51]: https://www.qemu.org/2020/08/11/qemu-5-1-0/
[docker-dev]: https://docs.docker.com/reference/cli/docker/container/run/#device
[guestmount]: https://libguestfs.org/guestmount.1.html
[cryptsetup]: https://man7.org/linux/man-pages/man8/cryptsetup.8.html

- QNAP — How to use Virtualization Station 4: <https://www.qnap.com/en-us/how-to/tutorial/article/how-to-use-virtualization-station-4>
- QNAP FAQ — How to import IMG files: <https://www.qnap.com/en/how-to/faq/article/how-to-import-img-files-in-virtualization-station>
- QNAP Community — „Existing Hard Disk” pokazuje tylko `*.img` (VS 4.1.1.130): <https://community.qnap.com/t/problems-importing-converted-qcow2-to-img-disk-image-into-vm/6484>
- Release notes VS 4.2.0.281 (Instant Import): <https://community.qnap.com/t/virtualization-station-4-2-0-281-released/6790>
- Release notes VS 4.1.1.130 (raw import fix): <https://www.nasclub.de/thread/66374-virtualization-station-4-1-1-130-released/>
- Xeve — qemu-img na QNAP, dysk VS = qcow2 w `.img`: <https://www.xeve.de/wp/2022/12/shrinking-a-qnap-virtualization-station-disk-image/>
- qnapclub.de — `LD_LIBRARY_PATH=/QVS/usr/lib…`: <https://forum.qnapclub.de/thread/61522-linux-vm-startet-nicht-automatisch/>
- cbtc.tech — `/QVS/usr/bin/qemu-img`, support QNAP o qcow2 w `.img`: <https://blog.cbtc.tech/xpuJvlXULpOg>
- qnap.net.pl — QKVM, `/QVS`, libvirt: <https://forum.qnap.net.pl/llms/app-virtualization-station.md>
- QNAP — tryby sieci VS (Isolated/Bridged): <https://www.qnap.com/en/how-to/tutorial/article/networking-modes-of-virtualization-station>
- QEMU — qemu-img (`-c`, „compression is read-only”, `compression_type`): <https://www.qemu.org/docs/master/tools/qemu-img.html>
- QEMU — block drivers (vmdk streamOptimized, vhdx): <https://www.qemu.org/docs/master/system/qemu-block-drivers.html>
- QEMU — qemu-nbd `--read-only`: <https://www.qemu.org/docs/master/tools/qemu-nbd.html>
- QEMU 5.1 (zstd dla qcow2): <https://www.qemu.org/2020/08/11/qemu-5-1-0/>
- Docker `--device …:r`: <https://docs.docker.com/reference/cli/docker/container/run/#device>
- guestmount `--ro`: <https://libguestfs.org/guestmount.1.html>
- cryptsetup BITLK: <https://man7.org/linux/man-pages/man8/cryptsetup.8.html>
