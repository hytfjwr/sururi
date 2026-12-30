# Commands to build Sururi, to try it out, and to install it on this Mac. `make` lists them.
#
# Only Xcode is needed. The Blood compiler and the data of the dictionary are fetched into
# ~/.cache/sururi when they are first used.

.DEFAULT_GOAL := help
# The recipes share build/, so they run one at a time.
.NOTPARALLEL:
.DELETE_ON_ERROR:
.PHONY: help build install uninstall try status restart log test test-engine test-app lint quality \
	check-privacy test-check-privacy check-repository check measure compare pictures demo numbers \
	site site-serve test-site dictionary mark social-preview clean

# release or debug. With debug, a debugger can attach to the running input method.
CONFIG ?= release
# VERSION is only for a release that is being made; otherwise the app gets the version of the last one.
# Where to install, and the certificate to sign with. Without one, the first certificate for
# development is taken, and if there is none the signature is ad hoc.
INSTALL_DIR ?= $(HOME)/Library/Input Methods
SIGN_IDENTITY ?=
export CONFIG INSTALL_DIR SIGN_IDENTITY

# The Blood compiler, for commands that run in engine/. It is assigned on its own, so that a failed
# download stops the recipe there.
BLOOD = blood=$$(../tools/fetch-blood.sh) && "$$blood/blood"

# The sources of some packages of the engine: $(call sources,api base ...)
sources = $(foreach p,$(1),engine/$(p)/package.blood $(wildcard engine/$(p)/src/*.blood))

help:
	@awk '/^##@ / { printf "\n%s\n", substr($$0, 5) } \
		/^[a-z-]+:.*## / { split($$0, a, ":.*## "); printf "  make %-19s %s\n", a[1], a[2] }' $(MAKEFILE_LIST)
	@printf '\nExamples: make install CONFIG=debug, make measure RECORDS=100000\n\n'

##@ Build and install

build: build/engine/libsururi.a build/sururi.dic build/icons/AppIcon.icns ## Build build/Sururi.app
	@tools/build-app.sh

install: build ## Build, then install or replace it on this Mac
	@tools/input-method.sh install

uninstall: ## Remove it from this Mac; the history and the settings stay
	@tools/input-method.sh uninstall

##@ Run

try: build/engine/libsururi.a build/sururi.dic ## Try typing in the terminal, without installing
	@swift build --package-path app -c release --product Meter > build/meter.log 2>&1 || { cat build/meter.log; exit 1; }
	@app/.build/release/Meter try

status: ## Show the installed version, and whether it is running
	@tools/input-method.sh status

restart: ## End the running process; the next key starts it again
	@tools/input-method.sh restart

log: ## Follow the log of the running process, which never has typed text in it
	@log stream --style compact --predicate 'process == "Sururi"'

##@ Check

test: test-engine test-app ## Run all tests

test-engine: build/sururi.dic ## Run the tests of the engine, also with random input
	@cd engine && $(BLOOD) test && $(BLOOD) build bench.fuzz.main -o ../build/fuzz
	@printf '%s\n' 1 2 3 4 | xargs -P 4 -I SEED build/fuzz build/sururi.dic SEED 15000

test-app: build/engine/libsururi.a build/sururi.dic ## Run the tests of the app (SEEDS=50: random typing for longer)
	@$(if $(SEEDS),SURURI_SEEDS=$(SEEDS)) swift test --package-path app

lint: ## Check the types and the style of the engine
	@cd engine && $(BLOOD) check && $(BLOOD) lint

quality: build/sururi.dic ## Score conversion, corrections and English words; fails below the goals
	@tools/check-quality.sh

check-privacy: ## Check that the built app cannot use the network, and that typed text is in no log
	@tools/check-privacy.sh

test-check-privacy: ## Check that check-privacy finds what it is there for
	@tools/test-check-privacy.sh

check-repository: ## Check the workflows of GitHub, and look for keys and passwords in the history
	@tools/check-repository.sh

check: lint test quality build ## Run all of these
	@tools/check-privacy.sh
	@tools/test-check-privacy.sh
	@tools/check-repository.sh

RECORDS ?= 0
measure: build/engine/libsururi.a build/sururi.dic ## Measure speed and memory, with a history of RECORDS
	@tools/measure.sh $(RECORDS)

compare: build/sururi.dic ## Compare what the engine needs with another commit (BASE=origin/main)
	@tools/compare-speed.sh $(BASE)

pictures: build/engine/libsururi.a build/sururi.dic ## Draw the windows into build/ui and open it
	@SURURI_PICTURES=1 swift test --package-path app --filter SururiUITests
	@open build/ui

##@ README

demo: build/engine/libsururi.a build/sururi.dic ## Play the demo through the real parts and draw it into docs/images
	@swift build --package-path app --product Demo > build/demo.log 2>&1 || { cat build/demo.log; exit 1; }
	@app/.build/debug/Demo docs/images

numbers: ## Draw docs/numbers.json, and write it into the README
	@swift tools/draw-numbers.swift

##@ Site

site: build/sururi.dic ## Build the site into build/site; needs node, and wasm-ld of Rust or LLVM
	@tools/build-site.sh

site-serve: ## Show build/site to this Mac only, at http://127.0.0.1:4179/sururi/
	@node tools/site/serve.mjs

test-site: site build/engine/libsururi.a ## Check that the engine of the site answers as the app, that the pages are whole, and that they stand still
	@swift build --package-path app -c release --product Meter > build/meter.log 2>&1 || { cat build/meter.log; exit 1; }
	@node tools/site/test.mjs
	@node tools/site/still.mjs

##@ Other

dictionary: build/sururi.dic ## Build the dictionary, if what it is made from has changed

mark: ## Draw the mark and the wordmark in art/mark again from strokes.svg
	@swift tools/make-icons.swift web art/mark

social-preview: ## Draw docs/images/social-preview.png from art/social-preview.svg
	@mkdir -p docs/images
	@swift tools/draw-svg.swift art/social-preview.svg docs/images/social-preview.png

clean: ## Remove what was built; the fetched data and the installed app stay
	rm -rf ./build ./app/.build

build/engine/libsururi.a: $(call sources,api base conv hist pred) tools/build-engine.sh tools/fetch-blood.sh
	@tools/build-engine.sh
	@touch $@

build/sururi.dic: $(call sources,base tools) $(wildcard engine/tools/*.tsv) tools/build-dictionary.sh tools/download.sh $(wildcard tools/fetch-*.sh) tools/mozc-data.sha256
	@tools/build-dictionary.sh
	@touch $@

build/icons/AppIcon.icns: tools/make-icons.swift art/mark/strokes.svg
	@swift tools/make-icons.swift app build/icons
