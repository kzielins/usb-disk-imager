# Shortcuts. Instead of a long command you type e.g. `make mac-boot`.
# Always start from the repo on the Mac:
#   cd ~/src/usb-disk-imager && git fetch origin main && git switch main && git pull --ff-only

HOST ?=
USER ?= admin
DIR ?=
LANG ?= pl
EXECUTE ?= 0
IMAGE ?=

.PHONY: help pull status diag mac-boot mac-convert wizard

help:
	@echo "make pull                         — update this repo to origin/main"
	@echo "make wizard HOST=nas              — interactive USB dump (dry-run then TAK)"
	@echo "make status HOST=nas DIR=/share/… — live dump progress"
	@echo "make diag HOST=nas DIR=/share/…   — one NAS diagnostic dump"
	@echo "make mac-boot HOST=nas DIR=/share/…           — dry-run: boot plan on this Mac"
	@echo "make mac-boot HOST=nas DIR=/share/… EXECUTE=1 — start QEMU (overlay on Mac)"
	@echo "make mac-convert HOST=nas DIR=/share/…        — dry-run convert .img.gz → qcow2 on NAS"
	@echo "make mac-convert HOST=nas DIR=/share/… EXECUTE=1 — start NAS convert in screen"

pull:
	git fetch origin main && git switch main && git pull --ff-only

wizard:
	@test -n "$(HOST)" || { echo "HOST= required"; exit 1; }
	./bin/usb-disk-imager --host "$(HOST)" --user "$(USER)" --lang "$(LANG)" --image-format qcow2

status:
	@test -n "$(HOST)" && test -n "$(DIR)" || { echo "HOST= and DIR= required"; exit 1; }
	./bin/udi-status --host "$(HOST)" --user "$(USER)" --dir "$(DIR)" --watch

diag:
	@test -n "$(HOST)" && test -n "$(DIR)" || { echo "HOST= and DIR= required"; exit 1; }
	./bin/udi-diag --host "$(HOST)" --user "$(USER)" --dir "$(DIR)"

mac-boot:
	@test -n "$(HOST)" && test -n "$(DIR)" || { echo "HOST= and DIR= required"; exit 1; }
	./bin/udi-mac-boot --host "$(HOST)" --user "$(USER)" --dir "$(DIR)" \
	  $(if $(IMAGE),--image "$(IMAGE)",) \
	  $(if $(filter 1,$(EXECUTE)),--execute --yes,)

mac-convert:
	@test -n "$(HOST)" && test -n "$(DIR)" || { echo "HOST= and DIR= required"; exit 1; }
	./bin/udi-mac-boot --host "$(HOST)" --user "$(USER)" --dir "$(DIR)" --convert \
	  $(if $(IMAGE),--image "$(IMAGE)",) \
	  $(if $(filter 1,$(EXECUTE)),--execute --yes,)
