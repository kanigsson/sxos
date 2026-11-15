# sxos — a bare-metal Ada e-reader for the Xteink X4 Pro

A minimal e-reader firmware for the Xteink X4 Pro (ESP32-S3R8, 800×480 1 bpp
UC8279 panel, microSD, GT911 touch), written in Ada on a bare-metal runtime:
no ESP-IDF, no FreeRTOS, no Wi-Fi. The portable core targets SPARK silver
(absence of run-time errors). GNATprove checks the application, device
protocols, storage, parsing and rendering. The reader additions still have
open checks, including folder scanning and picture rendering. Small Ada
adapters handle hardware access. Native tests exercise the same application
and core against models of the hardware.

## Features

- **Library** of the `.epub` and `.txt` files in `/Books` on the SD card:
  sorted, paged, long UTF-8 names.
- **Reader** for EPUB and plain text, both decoded on the device (ZIP,
  Inflate, OPF spine, XHTML to text), laid out chapter by chapter with
  TrueType fonts rasterised on the device. Fast partial refresh for page
  turns, with a clean refresh every few turns.
- **Pictures** in EPUBs prepared for the device: an `<img>` of a binary
  greyscale PGM with its `width` and `height` (at most 428 × 640, the
  column and the page) is drawn in place, dithered to four greys with grey
  text on, else to black and white. Other images are skipped.
- **Hyphenation** with Liang's algorithm and hyph-utf8 patterns from the
  card. The language is guessed per chapter, falling back to the EPUB's
  `<dc:language>`.
- **Settings** for the reading face and size, reachable from both screens.
- **Persistence:** the reading position of each book and the settings are
  kept in a log-structured store in internal flash. The SD card is never
  written.
- **Battery indicator** from the CW2017 fuel gauge on every screen.
- **Splash:** a built-in lockup (title, optional logo, tagline;
  `tools/gen_lockup.py`) while the reader turns on, and on the sleep and
  off screens.
- **Sleep:** the power button, or 10 minutes without input, puts the device
  into deep sleep; the power button wakes it back into the open book.
- **Off:** holding the power button for 1.5 s turns the device off; holding
  it for 1 s turns it on again, into the Library.

The reader supports Latin, Greek, Cyrillic and Hangul with a suitable font.
See [`docs/design.md`](docs/design.md) for the design
and [`docs/ROADMAP.md`](docs/ROADMAP.md) for what could come next.

## The SD card

A FAT32 card with:

- `/Books` — `*.epub` and `*.txt` files, directly or in folders one level
  down (`/Books/Papers/x.epub`). The Library lists the folders first; a
  folder opens on tap, and its first row or the Home key goes back.
  Encrypted (DRM) and ZIP64 EPUBs are not supported.
- `/Fonts` — TrueType (`glyf`) fonts, e.g. DejaVu Serif, Noto Serif,
  Literata or Charis SIL. Only regular faces are offered; `DejaVuSerif.ttf`
  is the default when present. CFF-flavoured `.otf` files are not read.
  Without a usable font, the device shows an error in a built-in 5×7 font.
- `/Fonts/Code` (optional) — a monospaced TrueType face for code blocks
  (`<pre>`), e.g. DM Mono; without one, code is set in the reading face.
- `/Hyphenation` (optional) — hyph-utf8 pattern files under their usual
  names (`hyph-en-us.pat.txt`, `hyph-de-1996.pat.txt`, ...).

## Controls

| Where | Input | Action |
|---|---|---|
| Library | Left / Right | move the selection |
| Library | tap a row | open the book, or the folder |
| Library, in a folder | Home, or tap ◀ Library | back to the top of the Library |
| Library | tap ◀ / ▶ or Settings in the footer | page the list / open Settings |
| Reader | Right, or tap the right two thirds | next page |
| Reader | Left, or tap the left third | previous page |
| any | tap the top band | menu: Library · Settings · battery / progress |
| any | Power | sleep; Power again wakes |
| any | hold Power (1.5 s) | off; hold Power (1 s) to turn on |

## Building and flashing

You need:

- [Alire](https://alire.ada.dev) 2.x (`alr`) on `PATH`.
- A checkout of [ada_esp32s3](https://github.com/kanigsson/ada_esp32s3) next
  to this one (`../ada_esp32s3`). It provides the runtime, the HAL, the
  build and flash scripts, and pins the GNAT 16.1.0 toolchain, which is
  required.
- The `vendor/spark-world` submodule, which provides Inflate:
  `git submodule update --init`.

```sh
./build.sh                                                  # -> app.bin
ESP_FLASH_MONITOR=1 timeout -s INT 60 ./flash.sh /dev/ttyACM0   # port is positional
```

Flashing uses the Ada `esp_flash` host tool from `ada_esp32s3`; esptool is
not needed. **Flashing replaces the stock bootloader, partition table and
firmware.** Back up the whole flash first. See
[`docs/x4-pro-hardware-bringup.md`](docs/x4-pro-hardware-bringup.md) for
the backup and recovery steps.

## Host preview

`src/core/` also compiles natively. `preview/` renders any screen to a PGM
image from a directory or a FAT32 image standing in for the SD card, and
has host checks for FAT32, the book decoders, the Reader's navigation, the
store and display command/plane encoding:

```sh
preview/preview.sh CARD library out.pgm
preview/preview.sh CARD.img reader out.pgm BOOK
```

See [`CLAUDE.md`](CLAUDE.md) for the details.

## Layout

- `src/core/` — portable code: FAT32, ZIP/OPF/XHTML/TXT book sources, the
  TrueType engine, page layout, hyphenation, the Library, Reader, Settings
  and sleep screens, the 1 bpp frame, display/touch/gauge protocols, storage
  validation, power policy, the firmware's filesystem/reader/store instances,
  and the application initialization/polling logic.
- `src/device/` — hardware: `display_io` (GPIO, SPI/DMA, timing),
  `touch_io` (GT911), `card_io` (SDMMC), `gauge_io` (CW2017),
  `flash_io` (internal flash), `power_io` (RTC, buttons, deep sleep),
  `application_io` (navigation GPIO and logging), and the thin `main`.
- `preview/` — host build and checks.
- `tools/` — `gen_lockup.py`, which renders the lockup bitmap, and its
  DM Sans face (SIL Open Font License).
- `vendor/` — the Inflate build from `spark-world`.
- `docs/` — the plan and the hardware findings (display, storage, USB and
  flash recovery).

## Acknowledgements

The display, touch and gauge settings for the X4 Pro follow the
hardware-confirmed profile in the [FreeInk SDK](https://github.com/Free-Ink/freeink-sdk)
(MIT). The CW2017 battery profile in `src/device/gauge.adb` is taken from
it. The deep-sleep sequence follows the stock firmware and
[CrossPoint Reader](https://github.com/crosspoint-reader/crosspoint-reader)
(MIT).

## License

MIT, see [`LICENSE`](LICENSE).
