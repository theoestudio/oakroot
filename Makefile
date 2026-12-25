# Oakroot: Godot 4.7 (GDScript), web export first.
# `make help` lists targets. GODOT must be the standard (non-.NET) build.

GODOT ?= godot
XVFB  := __GLX_VENDOR_LIBRARY_NAME=mesa xvfb-run -a -s "-screen 0 1920x1080x24"
PORT  ?= 8062
MUSIC_SRC ?= $(HOME)/Rime/games/oakroot/music

.PHONY: help import test test-run music selfplay selfplay-run economy economy-run shots shots-levels shots-phone shots-portrait review-crops audit-rooms levels cut-parts rigs rigs-shot cast cast-shot play export serve dev deploy

help: ## Show this help
	@grep -E '^[a-z-]+:.*##' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  %-14s %s\n", $$1, $$2}'

# On a Switchyard place (YARD_PLACE set) docker/yard-entry.sh has already
# imported under a lock on the shared cache, so this skips it there.
import: ## Import assets and build the class cache (needed once after a fresh clone)
	@if [ -z "$$YARD_PLACE" ]; then $(GODOT) --headless --import >/dev/null 2>&1 || true; fi

# Heavy headless jobs go to a Switchyard place through lowprio (.yard.toml). On a
# place lowprio is a no-op, so the inner make does the work there.
test: ## Levels in step with tools/levels.py, then headless unit, static drawing and packed audio guards
	python3 tools/levels.py --check
	LOWPRIO_MEM=2G lowprio $(MAKE) --no-print-directory test-run

test-run: import
	$(GODOT) --headless --script tests/run_tests.gd

music: ## Re-encode web/music and data/music.json from the Suno WAVs in MUSIC_SRC
	lowprio python3 tools/encode-music.py $(MUSIC_SRC)

levels: ## Rewrite data/levels/*.json and data/endless.json from tools/levels.py
	python3 tools/levels.py

selfplay: ## Bot pass rates across levels (ARGS="12 [level ...]")
	LOWPRIO_MEM=2G lowprio $(MAKE) --no-print-directory selfplay-run ARGS="$(ARGS)"

selfplay-run: import
	$(GODOT) --headless --script tests/selfplay.gd -- $(ARGS)

economy: ## Burrow star/coin economy checks
	LOWPRIO_MEM=2G lowprio $(MAKE) --no-print-directory economy-run ARGS="$(ARGS)"

economy-run: import
	$(GODOT) --headless --script tests/economy.gd -- $(ARGS)

shots: import ## Screenshots of Burrow and Match-3 at desktop size into /tmp/oakroot/shots
	$(XVFB) $(GODOT) --rendering-driver opengl3 --resolution 1280x720 res://tests/shot.tscn -- /tmp/oakroot/shots

shots-levels: import ## Boards from across the 30-level ramp and one endless board into /tmp/oakroot/shots-levels
	$(XVFB) $(GODOT) --rendering-driver opengl3 --resolution 1280x720 res://tests/shot.tscn -- /tmp/oakroot/shots-levels levels

shots-phone: import ## Same at phone landscape size into /tmp/oakroot/shots-phone
	$(XVFB) $(GODOT) --rendering-driver opengl3 --resolution 844x390 res://tests/shot.tscn -- /tmp/oakroot/shots-phone

shots-portrait: import ## Same in portrait phone size into /tmp/oakroot/shots-portrait
	$(XVFB) $(GODOT) --rendering-driver opengl3 --resolution 390x844 res://tests/shot.tscn -- /tmp/oakroot/shots-portrait

review-crops: import ## Capture 4 furnished rooms + rigs and build 3x review crops into /tmp/oakroot/review
	mkdir -p /tmp/oakroot/review/rooms /tmp/oakroot/review/rigs
	rm -rf /tmp/oakroot/review/rooms/*.png /tmp/oakroot/review/rigs/frame-*.png /tmp/oakroot/review/rigs/rig-key-*.png /tmp/oakroot/review/crops_*.png
	timeout 90 env $(XVFB) $(GODOT) --rendering-driver opengl3 --resolution 1280x720 res://tests/shot.tscn -- /tmp/oakroot/review/rooms rooms
	timeout 90 env $(XVFB) $(GODOT) --rendering-driver opengl3 --resolution 1280x720 res://tests/rig_test.tscn -- /tmp/oakroot/review/rigs
	uv run --with pillow --with numpy python3 tools/review-crops.py --rooms-dir /tmp/oakroot/review/rooms --rigs-dir /tmp/oakroot/review/rigs --out-dir /tmp/oakroot/review

audit-rooms: import ## Run room geometry and prop grounding audit into /scratch/oakroot/room-audit
	mkdir -p /tmp/oakroot/audit/rooms
	rm -rf /tmp/oakroot/audit/rooms/*.png
	timeout 90 env $(XVFB) $(GODOT) --rendering-driver opengl3 --resolution 1280x720 res://tests/shot.tscn -- /tmp/oakroot/audit/rooms rooms
	uv run --with pillow --with numpy python3 tools/room-geometry-audit.py --rooms-dir /tmp/oakroot/audit/rooms --out-dir /scratch/oakroot/room-audit

cut-parts: ## Cut character parts from art/source/*/cuts.json into 2x game sprites
	@for f in art/source/*/cuts.json; do \
		[ -e "$$f" ] || continue; \
		id=$$(basename "$$(dirname "$$f")"); \
		uv run --with pillow --with numpy python3 tools/cut-parts.py "$$f" --contact "/tmp/oakroot/rigs/parts_$$id.png"; \
	done
	uv run --with pillow --with numpy python3 tools/make-ui-chrome.py

rigs: import ## Open the cutout animation test scene in a desktop window
	$(GODOT) --path . res://tests/rig_test.tscn

rigs-shot: import ## Capture rig keyframes and animated MP4/GIF into /tmp/oakroot/rigs
	mkdir -p /tmp/oakroot/rigs
	rm -rf /tmp/oakroot/rigs/frame-*.png /tmp/oakroot/rigs/rig-key-*.png
	timeout 90 env $(XVFB) $(GODOT) --rendering-driver opengl3 --resolution 1280x720 res://tests/rig_test.tscn -- /tmp/oakroot/rigs
	ffmpeg -y -framerate 24 -i /tmp/oakroot/rigs/frame-%03d.png -pix_fmt yuv420p -movflags +faststart /tmp/oakroot/rigs/rig_demo.mp4
	ffmpeg -y -framerate 24 -i /tmp/oakroot/rigs/frame-%03d.png -vf "fps=16,scale=720:-1:flags=lanczos,split[s0][s1];[s0]palettegen=max_colors=128[p];[s1][p]paletteuse" /tmp/oakroot/rigs/rig_demo.gif

cast: import ## Open the cast gallery (6 critters x 6 states) in a desktop window
	$(GODOT) --path . res://tests/cast_test.tscn

cast-shot: import ## Capture cast gallery sheets (3 times + flipped) and an animated GIF into /tmp/oakroot/cast
	mkdir -p /tmp/oakroot/cast
	rm -f /tmp/oakroot/cast/frame-*.png /tmp/oakroot/cast/cast-sheet-*.png
	timeout 120 env $(XVFB) $(GODOT) --rendering-driver opengl3 --resolution 1600x1000 res://tests/cast_test.tscn -- /tmp/oakroot/cast
	ffmpeg -y -loglevel error -framerate 24 -i /tmp/oakroot/cast/frame-%03d.png -vf "fps=12,scale=960:-1:flags=lanczos,split[s0][s1];[s0]palettegen=max_colors=128[p];[s1][p]paletteuse" /tmp/oakroot/cast/cast.gif

play: import ## Play in a desktop window
	$(GODOT) --path . res://scenes/main.tscn

export: import ## Web export into build/web
	mkdir -p build/web
	find build/web -mindepth 1 -delete
	-$(GODOT) --headless --export-release "Web" build/web/index.html >/dev/null 2>&1
	@test -s build/web/index.wasm && test -s build/web/index.pck && echo "exported build/web"

serve: export ## Serve the web build on http://localhost:$(PORT)
	python3 -m http.server $(PORT) --directory build/web

dev: export ## Serve the web build through the Cloudflare Worker locally
	cd web && npm run dev

deploy: test export ## Ship to oakroot.twinspear.com after tests and web export pass
	cd web && npm test && npm run typecheck
	cd web && broker exec --request --reason "deploy oakroot.twinspear.com" CLOUDFLARE_API_TOKEN CLOUDFLARE_ACCOUNT_ID -- npm run deploy
	@[ -n "$$YARD_TASK" ] || ! command -v yard >/dev/null 2>&1 || yard mark oakroot-web >/dev/null 2>&1 || true
