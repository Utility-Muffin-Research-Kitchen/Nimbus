SHELL := /bin/bash

# Nimbus — weather app for Leaf (Miniloong Pocket 1), Catastrophe UI.
# Port of the NextUI Nimbus: Apostrophe+PakKit -> Catastrophe, WeatherAPI -> Open-Meteo.
# See PLAN.md.

APP_NAME  := nimbus
PAK_NAME  := Nimbus
BUILD_DIR := build

# Desktop dev build resolves the toolkit from the workspace sibling; cJSON is
# vendored here and #included directly by main.c (single translation unit).
CATASTROPHE_DIR ?= ../Catastrophe
CJSON_DIR       ?= third_party/cjson

# Xylem lanes fetch the pinned Catastrophe commit into build/deps/Catastrophe
# unless overridden via CATASTROPHE_DIR (CLI/env) or XYLEM_CATASTROPHE_DIR.
XYLEM_CATASTROPHE_REF := ecc90d27c0e1552dbb08b477fbbb658441b4e21f
XYLEM_CAT_FETCHED := $(CURDIR)/$(BUILD_DIR)/deps/Catastrophe
ifeq ($(filter command line environment,$(origin CATASTROPHE_DIR)),)
XYLEM_CATASTROPHE_DIR ?= $(XYLEM_CAT_FETCHED)
else
XYLEM_CATASTROPHE_DIR ?= $(CATASTROPHE_DIR)
endif
XYLEM_CATASTROPHE_DIR := $(abspath $(XYLEM_CATASTROPHE_DIR))
ifeq ($(XYLEM_CATASTROPHE_DIR),$(XYLEM_CAT_FETCHED))
XYLEM_CAT_READY := $(XYLEM_CAT_FETCHED)/.leaf-ref-$(XYLEM_CATASTROPHE_REF)
else
XYLEM_CAT_READY := $(XYLEM_CATASTROPHE_DIR)/include/catastrophe.h
endif

XYLEM_IMAGE ?= ghcr.io/utility-muffin-research-kitchen/xylem-toolchain@sha256:060271ce8aa5d90043ed1b753da5c76e459d2fbd28628a4bfa96e0ae7eff40e7
XYLEM_DEPS := sdl2 SDL2_ttf SDL2_image libcurl
XYLEM_CFLAGS := -std=gnu11 -O2 -Wall -Wextra -Wno-unused-parameter -Wno-format-truncation
BOARD_mlp1-xylem := MLP1
BOARD_rgdsplus-xylem := RGDSPLUS

NATIVE_BIN := $(BUILD_DIR)/native/$(APP_NAME)
MLP1_BIN   := ports/mlp1/pak/bin/$(APP_NAME)
MLP1_PACKAGE := $(BUILD_DIR)/mlp1/package/$(PAK_NAME).pak

CFLAGS_COMMON := -std=gnu11 -Wall -Wextra -Wno-unused-parameter -Isrc -I$(CJSON_DIR) -I$(CATASTROPHE_DIR)/include

.PHONY: all native run-native mlp1 package-platform package-mlp1 package-mlp1-xylem package-rgdsplus-xylem dist-pakrat check clean help

all: native

# Desktop dev build against the sibling Catastrophe + brew SDL2 (gets a window up).
native:
	@mkdir -p $(BUILD_DIR)/native
	cc $(CFLAGS_COMMON) -O0 -g -DPLATFORM_MAC \
		$(shell pkg-config --cflags sdl2 SDL2_ttf SDL2_image) \
		-o $(NATIVE_BIN) src/main.c \
		$(shell pkg-config --libs sdl2 SDL2_ttf SDL2_image) -lcurl -lm -lpthread \
		-framework Cocoa

run-native: native
	./$(NATIVE_BIN)

# Cross-compile the aarch64 binary (Docker mlp1-toolchain). [Phase 4]
mlp1:
	@./scripts/build-mlp1.sh

ifeq ($(XYLEM_CATASTROPHE_DIR),$(XYLEM_CAT_FETCHED))
$(XYLEM_CAT_READY):
	rm -rf "$(XYLEM_CAT_FETCHED)"
	@mkdir -p "$(XYLEM_CAT_FETCHED)"
	git -C "$(XYLEM_CAT_FETCHED)" init --quiet
	git -C "$(XYLEM_CAT_FETCHED)" fetch --quiet --depth=1 https://github.com/Utility-Muffin-Research-Kitchen/Catastrophe.git $(XYLEM_CATASTROPHE_REF)
	git -C "$(XYLEM_CAT_FETCHED)" checkout --quiet --detach FETCH_HEAD
	@touch "$@"
else
$(XYLEM_CAT_READY):
	@echo "Catastrophe was not found at $(XYLEM_CATASTROPHE_DIR)" >&2; exit 1
endif

$(BUILD_DIR)/mlp1-xylem/bin/$(APP_NAME) $(BUILD_DIR)/rgdsplus-xylem/bin/$(APP_NAME): $(BUILD_DIR)/%/bin/$(APP_NAME): src/main.c $(wildcard $(CJSON_DIR)/*) $(XYLEM_CAT_READY) Makefile
	@mkdir -p "$(@D)"
	docker run --rm -v "$(CURDIR):/src" \
		-v "$(XYLEM_CATASTROPHE_DIR):/catastrophe:ro" -w /src "$(XYLEM_IMAGE)" \
		bash -ec '"$$CC" $(XYLEM_CFLAGS) -DPLATFORM_$(BOARD_$*) \
		-I/src/src -I/catastrophe/include -I/src/$(CJSON_DIR) \
		$$(pkg-config --cflags $(XYLEM_DEPS)) -o "$@" "$<" \
		$$(pkg-config --libs $(XYLEM_DEPS)) -lm -lpthread; "$$STRIP" "$@"'

package-platform:
	@test -n "$(PLATFORM)" || { echo "usage: make package-platform PLATFORM=mlp1|mlp1-xylem|rgdsplus-xylem" >&2; exit 1; }
	@case "$(PLATFORM)" in \
		mlp1) $(MAKE) package-mlp1 ;; \
		mlp1-xylem|rgdsplus-xylem) $(MAKE) package-$(PLATFORM) ;; \
		*) echo "unsupported package platform: $(PLATFORM)" >&2; exit 1 ;; \
	esac

# Assemble the staged pak: launch.sh + pak.json + res + the built binary. [Phase 4]
package-mlp1: mlp1
	@rm -rf "$(MLP1_PACKAGE)"
	@mkdir -p "$(MLP1_PACKAGE)/bin"
	@cp launch.sh pak.json "$(MLP1_PACKAGE)/"
	@if [ -f LICENSE ]; then cp LICENSE "$(MLP1_PACKAGE)/"; fi
	@if [ -d res ]; then cp -R res "$(MLP1_PACKAGE)/"; fi
	@cp "$(MLP1_BIN)" "$(MLP1_PACKAGE)/bin/$(APP_NAME)"
	@echo "=== Packaged: $(MLP1_PACKAGE) ==="

package-mlp1-xylem package-rgdsplus-xylem: package-%: $(BUILD_DIR)/%/bin/$(APP_NAME) scripts/launch-xylem.sh scripts/stage-xylem.py pak.json
	@python3 scripts/stage-xylem.py "$*" "$<" "$(BUILD_DIR)/$*/package/$(PAK_NAME).pak"
	@python3 scripts/check-package.py "$(BUILD_DIR)/$*/package/$(PAK_NAME).pak"
	@echo "=== Packaged: $(BUILD_DIR)/$*/package/$(PAK_NAME).pak ==="

dist/$(PAK_NAME).mlp1.pak.zip: package-mlp1
	@mkdir -p dist
	@rm -f "$@"
	cd "$(BUILD_DIR)/mlp1/package" && zip -Xqr "../../../$@" "$(PAK_NAME).pak"

dist/$(PAK_NAME).mlp1-xylem.pak.zip: package-mlp1-xylem
	@mkdir -p dist
	@rm -f "$@"
	cd "$(BUILD_DIR)/mlp1-xylem/package" && zip -Xqr "../../../$@" "$(PAK_NAME).pak"

dist/$(PAK_NAME).rgdsplus-xylem.pak.zip: package-rgdsplus-xylem
	@mkdir -p dist
	@rm -f "$@"
	cd "$(BUILD_DIR)/rgdsplus-xylem/package" && zip -Xqr "../../../$@" "$(PAK_NAME).pak"

dist-pakrat: dist/$(PAK_NAME).mlp1.pak.zip dist/$(PAK_NAME).mlp1-xylem.pak.zip dist/$(PAK_NAME).rgdsplus-xylem.pak.zip
	@shasum -a 256 $^

check:
	@python3 scripts/check.py

clean:
	rm -rf $(BUILD_DIR) dist ports/*/pak/bin

help:
	@echo "make native       desktop dev build (sibling Catastrophe + brew SDL2)"
	@echo "make run-native   build + run the desktop dev build"
	@echo "make package-platform PLATFORM=mlp1|mlp1-xylem|rgdsplus-xylem"
	@echo "make dist-pakrat  build and zip all three platform packages"
	@echo "make check        validate scripts, metadata parity, and xylem staging"
