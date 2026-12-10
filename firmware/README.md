# Ink Frame firmware

For the Seeed reTerminal E1002 (ESP32-S3, 7.3" Spectra 6 e-paper, 800×480) and E1003
(10.3" e-paper, 1872×1404, 16 greys, through an IT8951 controller); both with microSD.
One firmware per board (`pio run -e reterminal_e1002` / `-e reterminal_e1003`), each
with its own model (`reterminal-e1002`, `reterminal-e1003`). Plan: PLAN.md §9; the
server side: `shared/api/openapi.yaml` (`device-api`); pairing:
`docs/pairing.md`.

The frame shows photos, checks for new ones and follows its settings (4a), and is set up
from the app over Bluetooth (4b; docs/pairing.md), and updates itself from a signed
feed (4c; docs/ota.md).

## Build, flash, test

From `firmware/`, with the frame on USB-C and its power switch on:

```sh
pio run                      # build (E1002)
pio run -t upload            # build and flash the E1002 (about 40 s)
pio run -e reterminal_e1003 -t upload   # the E1003 (at 460800 baud: its CH340K drops data faster)
pio device monitor           # logs (115200)
pio test -e native           # unit tests on the computer (schedule, photo list, updates)
INKFRAME_FW_VERSION=0.2.0 pio run -e release   # a release build (docs/ota.md; release_e1003)
```

On macOS the E1003's USB chip (WCH CH340K, 1a86:7522) needs WCH's driver
([WCHSoftGroup/ch34xser_macos](https://github.com/WCHSoftGroup/ch34xser_macos): open
CH34xVCPDriver, Install, then allow it in System Settings → General → Login Items &
Extensions); its port is `/dev/cu.wchusbserial*`. The E1002's CH340 works without it.

Two builds: the **developer build** (`pio run`; version `0.1.0-dev`, or
`INKFRAME_FW_VERSION`) has the serial console and never updates itself; the **release
build** (`pio run -e release`, what the Firmware workflow publishes for a `fw-v*` tag) has
no console and installs new releases from the feed after its checks for photos.

## Set it up

From the app: **Connect the frame**. A new frame (or one whose green button was held for
3 s) shows its name, its 4 characters and a 6-digit code, and advertises over Bluetooth
for 10 minutes; the phone asks for the code. A frame still linked to another album is
refused until a factory reset (green button 10 s).

### Over USB (developer builds)

The serial console is compiled in while `INKFRAME_CONSOLE` is 1 (developer builds; release
builds set it to 0). In setup it runs alongside Bluetooth. Opening the serial
port resets the frame, which then listens for a command for 1.5 s.
`tools/console.py` does that. Run it with PlatformIO's Python, which has pyserial:

```sh
PY=$(pio system info --json-output | python3 -c 'import json,sys; print(json.load(sys.stdin)["python_exe"]["value"])')
$PY tools/console.py info          # the frame and its memory card
$PY tools/console.py wifi_scan     # networks it can see (2.4 GHz)
$PY tools/console.py provision --ssid Home --api-base-url https://<ref>.supabase.co/functions/v1 --pairing-token <token> [--erase-sd]
$PY tools/console.py sync [--full] | erase_sd | reset
$PY tools/console.py log 30        # just the logs, for 30 s after a reset
$PY tools/console.py show picture.png [--minutes 30]   # draw a panel-sized PNG as it is, then sleep (tools/calibration)
$PY tools/console.py ota [--feed http://<mac>:8765]   # a firmware update now (docs/ota.md)
```

`provision` asks for the Wi-Fi password (or reads `WIFI_PASSWORD`). For a pairing token:
the app's **Connect the frame → Connect with a code (developer)** in developer mode, or,
for a test album on a throwaway project, from the repo root:

```sh
SUPABASE_PROJECT_REF=<ref> deno run --allow-all tools/dev/usb-connect.ts setup --ssid <wifi> [--photos 3] [--erase-sd]
SUPABASE_PROJECT_REF=<ref> deno run --allow-all tools/dev/usb-connect.ts photos --add 5   # or --clear
SUPABASE_PROJECT_REF=<ref> deno run --allow-all tools/dev/usb-connect.ts photos --file a.png   # PNGs at the panel's size, as they are
SUPABASE_PROJECT_REF=<ref> deno run --allow-all tools/dev/usb-connect.ts remove
```

## On the frame

- **Green button:** press to check for new photos now; hold 3 s to set it up again;
  hold 10 s for a factory reset (Wi-Fi, link and photo cache cleared).
- **White buttons:** the next photo (left: the previous one, when in order).
- **Battery** (the album's setting, `battery_display`): a thin line along the bottom (1
  pixel on the E1002, 2 on the E1003), black for the charge left and white for the rest,
  or a small "73%" in the bottom-left corner, white over a dark part of the photo and
  black over a light one. After a failed check, a small mark: on the E1002 a red one at
  the bar's left end or a red dot after the number; on the E1003 a short thicker black
  piece at the bar's left end, or a dot after the number in its colour.
- **Screens:** set up (the frame's name, its 4 characters and the Bluetooth code, large;
  without the code once setup times out), Ready (no photos
  yet), not connected to an album (its album was deleted, or the frame was disconnected), no memory card, can't read the memory card.

## Layout (`src/`)

| | |
|---|---|
| `main.cpp` | the boot state machine (PLAN.md §9.4): every wake ends in deep sleep |
| `core/` | pure logic with unit tests: `schedule` (quiet hours, next wake, backoff), `manifest` (photo list, where photos live on the card, what fits, which photo next), `firmware_update` (versions, rollout, the signed text, whether to install), `overlay` (the battery over a photo: bar or number, black or white digits), `battery` (percent from the cell's voltage, along a Li-Po curve) |
| `board/` | each board's pins (`board.h` picks `e1002.h` or `e1003.h`), what's held through deep sleep; the SPI bus the display and card share |
| `display/` | the frame's own screens (`screens.cpp`, laid out on the E1002's 800×480 and scaled ×2 on the E1003), PNG decoding into a PSRAM frame buffer (`png_frame.cpp`); each board's panel: `e1002/` (GxEPD2), `e1003/` (`it8951.cpp`, 16 greys; fonts for its bigger screens) |
| `storage/` | `sd_card` (mount, card states, format), `cache` (photos under `/cache`) |
| `net/` | Wi-Fi and NTP, HTTPS with the built-in CA bundle, the sync and mirror, firmware updates (`ota`, the release keys in `ota_keys.h`) |
| `config/` | what's kept in flash (NVS) |
| `power/` | battery, wake reason, deep sleep |
| `ble/` | Bluetooth for Connect the frame (NimBLE: advertising, LE Secure Connections with the code on screen, the four characteristics) |
| `provision/` | provisioning steps (shared by Bluetooth and the console), the setup loop (`pairing_mode`), the serial console |

## The memory card

- **File systems:** FAT16 and FAT32, any size up to 2 TB. exFAT (how cards over 32 GB
  come) and NTFS aren't readable: the frame says "Can't read the memory card", reports it,
  and the app offers to erase it.
- **Erasing** formats the whole card as FAT32 (FAT16 if it's tiny), from the app at setup
  (`provision.erase_sd`) or the console (`erase_sd`). It takes up to about a minute on big
  cards.
- **No card:** "No memory card" on the frame and in the app; it still checks in.
- **Space:** the frame keeps 8 MB free, deletes photos that are no longer listed first,
  then downloads in list order while they fit; the rest wait for the next check, and the
  app says the photos don't all fit.
- **Other files** on the card are never touched; only erasing removes them.
- **A swapped card** (no `/cache/manifest.txt`): the frame asks for the whole list again.
- **A card that won't mount** after a reset: powered off and on, and retried more slowly.
