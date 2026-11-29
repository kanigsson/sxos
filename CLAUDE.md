# Working in this repo

Bare-metal Ada e-reader for the Xteink X4 Pro (ESP32-S3, UC8279 800×480 1 bpp
SPI panel, SDMMC card, GT911 touch). No ESP-IDF, no FreeRTOS, no Wi-Fi. How it
works is in `docs/design.md`, candidates for what comes next in
`docs/ROADMAP.md`; hardware findings in `docs/`; the test card in
`docs/test-card.md`.

Only what is not guessable from the tree is recorded here.

## Conventions

- **Git identity:** commits are authored as `Johannes Kanig <kanig@adacore.com>`
  (set in the repo-local config). Keep it that way.
- **No machine-specific paths** in tracked files (home directories, `/tmp`,
  backup locations, device serials). Referring to sibling checkouts such as
  `../ada_esp32s3` is fine.
- **SPARK silver.** Prove data-transforming units (parsers, layout, UI state,
  framebuffer maths) free of run-time errors at `--level=2`. Never
  make a run green by suppressing a check; the only suppressions are
  flow warnings about deliberately ignored `out` values, each with a
  `Reason`. Portable processing units, including `Application`, are SPARK.
  Hardware adapter bodies and the thin entry point remain Ada.
- The preview build has `-gnata`, so contracts and loop invariants run
  there: keep them cheap (no whole-buffer quantifiers in per-byte loops).
- Contracts assume untrusted input: fonts, EPUBs and the FAT volume come
  from the card, so malformed data must be rejected, not asserted away.
- The text engine (`Truetype`, `Truetype.Raster`, `Glyphs`, `Text_Raster`) is
  a **copy** from `../epd_common`, owned by sxos. Diverge freely; do not
  sync it back.
- Inflate is the user's own library, `apps/inflate` (with `libs/ore`) in the
  `vendor/spark-world` submodule (github.com/kanigsson/spark-world), built
  through `vendor/inflate.gpr`. Use it as is: only `Inflate.Raw` (through
  `Deflate`, the one unit that withs it) and `Inflate.CRC32`. Where its
  design does not fit sxos, add to `docs/inflate-notes.md` instead of
  patching it here.
- Avoid functions returning unconstrained `String`s (`Text`, slices through
  expression functions) in per-byte or per-tag loops: each call copies to
  the secondary stack. That made `Xhtml_Text` 3x slower.

## Build and flash

Needs `alr` (Alire 2.x) on `PATH`, the sibling `../ada_esp32s3` checkout
(runtime, HAL, and the shared bare build/flash scripts), and the
`vendor/spark-world` submodule (`git submodule update --init`). Needs GNAT
16 (`gnat_xtensa_esp32_elf` and `gnat_native` 16.1.0): Ore's contracts use
assertion levels, which GNAT 15 rejects. `ada_esp32s3` pins that version.

```sh
./build.sh                                              # -> app.bin
ESP_FLASH_MONITOR=1 timeout -s INT 60 ./flash.sh /dev/ttyACM0
```

- The port is positional, not `-p`.
- The target builds **without `-gnata`**; the host preview keeps it, so
  contracts are checked there. On the target, the proved units (fully
  SPARK, listed in `sxos.gpr`) also build with `-gnatp`; the rest keep
  run-time checks. Add a unit to that list once it passes silver. After a
  switch change, verify the target build in a fresh GPR object subdirectory.
- Flashing uses the Ada `esp_flash` host tool (no esptool). Use
  `ESP_FLASH_MONITOR=1`: the console is the native USB Serial/JTAG and a
  monitor attached after the reset misses the boot log. The monitor never
  exits by itself, so always bound it with `timeout`.
- `board.ads` sizes are baked into the generated bootloader; changing
  `PSRAM_Size` rebuilds it. All 8 MB of PSRAM is mapped at `0x3D000000`.
- The flash writes bootloader + partition table + app, replacing whatever was
  on the device. Recovery notes: `docs/x4-pro-hardware-bringup.md`.

## Source layout and the host preview

- `src/core/` must compile natively (no HAL, no `ESP32S3.*`); `src/device/`
  is target-only. `preview/preview.gpr` compiles `src/core` on the host.
  `X4_Display` is the portable SPARK controller protocol; `Display_IO` has
  separate device and host bodies. The host body records command/data traces.
- The firmware only compiles units in `main`'s closure, so a core unit that
  `main` does not use yet is only checked by the preview build.
- Render a screen from a directory standing in for the SD card
  (`CARD/Books/*.epub|*.txt`, `CARD/Fonts/*.ttf`):

  ```sh
  preview/preview.sh CARD library out.pgm [SELECTED [BATTERY%]]
  ```

  The PGM is portrait, as the device is held. Check layout and font changes
  there before flashing. The Reader and Settings need a card image:
  `preview.sh CARD.img reader out.pgm BOOK [CHAPTER [PAGE [SIZE [menu]]]]`,
  `preview.sh CARD.img contents out.pgm BOOK [CHAPTER [PAGE [SIZE [SELECTED]]]]`,
  `preview.sh CARD.img settings out.pgm [SIZE]`; `PREVIEW_FACE=<file in
  /Fonts>` sets the reading face for both (default: the interface face),
  `PREVIEW_GREY=1` the grey text setting (the reader's PGM then has four
  grey levels).
  `preview.sh CARD sleep|off out.pgm [TITLE]` renders the sleep or off
  screen.
- Proof of the core uses GNATprove FSF 16.2.0 from the GNAT FSF builds
  release with native GNAT 16 on `PATH`. Confirm with `gnatprove --version`.

  ```sh
  python3 preview/prove_core.py --subdirs=spark-core-16.2 -j8
  ```

  It must end in "all checks proved" with no warnings; the script enforces
  both. It selects sxos units explicitly and leaves vendor bodies out of
  the proof targets, while retaining dependency analysis metadata. Use
  `--list-units` to inspect the exact selection. `--no-subprojects` is not
  sufficient here: it omits Inflate termination metadata and creates an
  external-call assumption warning. Generics are proved through the SPARK
  instances in `preview/` (`Image_FS`,
  `Image_Scan`, `Image_Fonts`, `Image_Hyphens`, `Image_Inflate`, `Image_Archives`, `Image_Books`, `Image_Reader`,
  `Sim_Store`). Avoid `-j0`: on a 32-core host it once left
  gprbuild spinning in phase 2.
- Never compile with `-gnatW8`: text is raw UTF-8 in `String`.

`preview/obj/reader_features_check` checks exact-fit XHTML image descriptors,
code and heading pagination, oversized images, malformed PGM headers and
clipped dithering in both mono and grey. It needs no fixtures.

## Display proof and native test

`gprbuild -P preview/preview.gpr display_check.adb` followed by
`preview/obj/display_check` checks UC8279 padding, every plane byte, grey
encoding, refresh promotion, sleep/reset, invalid transport calls and the
SSD1677 fallback. It needs
no card image or device. `Display_Model` records the command/data stream and
continuous chip-select groups; it does not simulate electrical timing.

`gnatprove -P preview/preview.gpr --no-subprojects -u x4_display.adb
--level=2 -j8 --checks-as-errors=on` proves bounds and transport sequencing.
For a fresh proof after switching GNATprove versions, add
`--subdirs=spark-migration` to avoid reusing incompatible vendor ALI files.

The DMA contract is synchronous: a typed read-only array argument is
borrowed until `Send_Selected` returns. Unlike an asynchronous transfer,
no owner needs to outlive that call. The hardware body copies into aligned,
whole-cache-line SRAM buffers before invoking SPI/GDMA. The source may be
in flash, on the stack, or in PSRAM; no source address escapes. The body
and HAL remain trusted to stop all DMA accesses before returning on both
completion and timeout. The HAL currently returns no transfer status, and
panel BUSY timeouts also return without reporting failure; the proof does
not establish that a refresh succeeded or that software state matches the
glass after a hardware failure. There is no hardware validation here.

## Glyph cache proof and native test

`gprbuild -P preview/preview.gpr glyph_cache_check.adb` followed by
`preview/obj/glyph_cache_check` uses tiny in-memory sfnt fonts to compare
cached mono/grey output against raster coverage. It exercises threshold
changes, packed-row pool exhaustion, table and face eviction, grey overlap,
clipping, empty fonts and extreme coordinates; no font package is needed.
The `threshold`, `padding`, `render` and `coordinates` arguments run individual
cases. Threshold, padding and coordinate cases reproduce failures in the
former Ada cache.

`Glyph_Cache` owns its heap table and pixel pool in SPARK. Its entry predicate
bounds each packed bitmap in the pool, and `Truetype.Raster.Render` supplies
proved dimension, bearing and coverage bounds. `Truetype.Identity` compares
font metadata and generation-checked handles entirely in SPARK. `Drop`
clears the cached font values as well as the table.

## Font storage and loader tests

`gprbuild -P preview/preview.gpr font_loader_check.adb` followed by
`preview/obj/font_loader_check` exercises registry growth, arbitrary buffer
bounds, release/reuse, stale handles, FAT loading, cmap probing, fallback
replacement, truncated/corrupt fonts, oversized files and read failures.
It builds a tiny in-memory FAT fixture, so no disk-image tools are required.

`Font_Buffers` exclusively owns font byte arrays; `Truetype.Font` contains
only scalar metadata and a copyable handle. Releasing a handle invalidates
all its copies. Reusing a slot changes its generation, and an exhausted
generation retires that slot instead of wrapping. The slot table grows on
the heap; font bytes are moved by ownership, not copied during growth.
Released fonts may retain metrics or cached glyphs, but cannot read freed
storage. Callers still drop the glyph cache when changing reading faces.

`Font_Loader` is checked through the SPARK `Image_Fonts` instance. It keeps
partial reads private and only adopts a completely read buffer. Allocation
failure retains ownership at the caller; cleanup after a failed read clears
the buffer in place before freeing it to complete the initialization model.
The handle-free overload intentionally retains a font for the program's
lifetime. Allocation success and device reads are not guaranteed by proof.

## Hyphenation storage and loader tests

`gprbuild -P preview/preview.gpr hyphen_loader_check.adb` followed by
`preview/obj/hyphen_loader_check` checks long FAT filenames, language
normalization and fallback, per-language break minima, cached missing files,
UTF-8 across a 512-byte read boundary, failed/short reads, oversized and
empty files, and independent loader instances. It also exercises trie table
growth, slot reuse, and retained handles after release, including greedy
and paragraph layout with stale geometry. No external pattern files or
disk-image tools are needed.

`Hyphenation.Storage` owns immutable tries and exposes generation-checked
handles to `Page_Layout`. Releasing patterns makes old geometry harmless:
its handle produces no optional hyphenation points. Exhausted generations
are retired. `Hyphen_Loader` reads into a heap String through a small byte
buffer, without address overlays or a second file-sized allocation. Tries
have initialized components and are built directly on the heap. Allocation
failures return no patterns; no test forces heap exhaustion.

## Archive boundary tests

Generate fixtures with `python3 preview/make_book_fixture.py FIXTURES`,
then build `archive_check.adb` and `archive_edges_check.adb` through
`preview/preview.gpr` and run both executables with `FIXTURES` as their
argument. The generator uses only Python's
standard library. Checks cover stored/fixed/dynamic raw DEFLATE against
Python zlib output, shifted bounds and slice guards, exact output length,
truncation, empty/invalid streams, sector read failures, stored/deflated EPUB
chapters, CRC rejection, anchors, TOC loading and plain text. The edge cases
also check empty-member CRC/stream rejection, inconsistent stored sizes,
member/directory limits (including exact-limit success), failed reads,
shared views, repeated release/reuse, and moved text surviving archive close.

`python3 preview/check_archive_ownership.py` runs GNATprove on small clients.
It accepts scoped shared observations and rejects writing through a view or
extracting, releasing, closing or moving archive text while a view remains
live. Book clients likewise cannot close/reload a book or load its contents
while a corresponding view remains live.

`Deflate` passes the caller's native Inflate arrays directly to the vendor
library. `Inflate_Files` reads into that type through a 512-byte buffer;
there are no archive-sized conversion temporaries. `Zip_Archives` owns the
directory and extracted text in SPARK. It checks CRC directly on decoded
bytes, frees compressed storage before making a heap String, and frees
decoded bytes before returning. Text is exposed through read-only observations
or moved to a longer-lived owner. `Book_Source` moves the OPF into its metadata
storage and releases chapter/nav source text after conversion. All its former
text overlays are gone. Directory and member sizes are each capped at 2 MiB before
converting to native indices or allocating. Working extraction buffers need
at most twice the member limit, in addition to the directory, OPF and any
previously loaded normalized chapter. Target disassembly shows direct heap
initialization and no secondary-stack allocation in the archive component.
The proof uses the vendor's contracts; this run does not re-prove Inflate.
The adapter explicitly makes no termination promise, because the vendor
interface has no `Always_Terminates` contract. Run-time safety checks remain
enabled for proof. Read chunks end at sector boundaries so unaligned ZIP
members do not cause repeated sector reads.

## Book ownership and navigation tests

The same fixture generator also writes `book-states.img`. Build
`book_source_check.adb` and run `preview/obj/book_source_check FIXTURES`.
It checks a 40-section text file (including heap-index growth and out-of-order
reloads), empty and failed opens, Windows-1252 conversion, oversized/shifted
names, partial read failures and recovery, spine/NCX TOC fallbacks, nested
levels, skipped targets, long hrefs and 1,234 generated chapter labels.

`Book_Source` owns all its heap buffers in SPARK. Its invariant relates
chapter/text/contents counts to the corresponding allocated storage; the
public text and TOC arrays are read-only observations. Plain-text section
starts are recorded in one pass, growing a small heap index while retaining
a final sentinel slot. Parser contracts bound item counts, normalized text
size and resolved paths. Filesystem and archive paths have a 1,024-byte
limit, checked before copying user names. Chapter/TOC source slices are
passed directly, and fallback labels use a fixed-size decimal formatter.
Allocations are initialized directly on the heap; allocation success is
not guaranteed by proof.

## Power protocol tests

`preview/obj/power_check` exercises the resume marker, off/wake long-press
policy, bounced releases, the five-sample release wait before sleeping, and
modular millisecond wrap. `Power_IO` owns the RTC words, pads, clock and reset
operations. Native sleep raises a test-only event after recording the request.
Waiting for hardware time/button changes is explicitly not claimed to
terminate; physical wake/reset behavior remains a hardware obligation.

## Storage boundary tests

`preview/obj/flash_check` exercises the proved `Int_Flash` wrapper: alignment,
application/upper bounds, zero-length requests, 1,024-byte chunk boundaries,
high-index slices, initialized failed reads and partial programming failures.
`Flash_IO` owns the aligned internal-RAM bounce buffer. Only its cache-off
IRAM/ROM routine suppresses checks; the outer copying code retains them.
Inspect its generated section and literal relocations after changes.

`preview/obj/card_check FIXTURES/books.img` checks all four SD startup attempts,
read alignment/capacity bounds (including the last 32-bit LBA), high-index
buffers and failures, then mounts the FAT fixture through the firmware's
actual `Card.FS` and `Card_Books` instances. `Card_IO` retains only power,
SDMMC calls and the synchronous borrowed byte-buffer view.

`preview/obj/device_store_check` runs the actual `Device_Store` and `Int_Flash`
composition against a NOR model, checking remounts and partial append failures.
The firmware's filesystem, library, book, reader, hyphenation and store
instances are portable SPARK units too. These proofs establish their SPARK
checks under the transport contracts; tests do not establish a general
crash-consistency theorem or hardware completion guarantee.

## Gauge protocol tests

`preview/obj/gauge_check` runs the CW2017 initialization and recovery protocol
against an in-memory register model. It checks matching and damaged profiles,
each profile-read/upload-write failure, all percent/version bytes, bounded
startup/SoC polling, charging state during read errors, and recovery on the
next read. `Gauge` is SPARK; its synchronous `Gauge_IO` boundary contains
register transfers, charging GPIO, delays and logging. These tests retain the
existing battery profile; they do not validate its physical calibration.

## Touch protocol tests

`preview/obj/touch_check` uses a native I2C model. It covers every status
byte, all reset/address probe outcomes, held contacts and Home presses,
stale/failed reports, failed point reads, and portrait-coordinate clamping.
`X4_Touch` is portable SPARK; `Touch_IO` owns the synchronous bus session
between `Begin_Report` and `End_Report`. GPIO configuration, reset timing,
I2C calls and logging stay in its device body. Failed reads initialize their
outputs. The model verifies protocol behavior; it does not validate wiring,
electrical timing or hardware I2C completion.

## Application fixtures

The generator writes `application.img` with three books and two tiny synthetic
TrueType faces, plus `application-empty.img` with fonts and an empty library.
The faces map printable ASCII to a rectangle; they test the font-loading and
layout paths rather than typography. Existing fixture layouts are unchanged.
`preview/obj/reader_check FIXTURES/application.img` walks and reopens every book
through the filesystem/font-loader path; set
`PREVIEW_FACE=FixtureWide-Regular.ttf` to exercise the second face.

`preview/obj/application_check FIXTURES/application.img` exercises the actual
application's startup, debounced navigation, book opening, contents, font/size
settings, Home and power-off through native transport models. Run it with
`FIXTURES/application-empty.img` for empty-library navigation, or with
`FIXTURES/books.img failed` for the missing-font startup path. With
`FIXTURES/application.img`, `card-failed` and `mount-failed` exercise card
startup exhaustion and an unreadable volume. `Main` now only
calls initialization and polling. `Application` now owns its private large
state directly and is proved in SPARK. Its invariant relates book/font indices,
reader availability, screen transitions and touch/display session state.
`Initialize` reports whether polling is ready; `Poll` requires and preserves
that ready, consistent state. Hardware waits and deep sleep do not claim
termination. The entry point remains a small Ada wrapper.

Add `reload-failed` after `FIXTURES/application.img` to test a size change whose
reopen fails to read the card. The application returns to the library, clears
its stale unsaved-position flag, and can reopen after the card recovers.
With `FIXTURES/application-folders.img`, the `folders` and `resume-folder`
scenarios check subfolder navigation and boot restoration of a nested book
whose basename and size match a root book.
Run `preview/obj/application_check FIXTURES/application-tall-rows.img tall-rows`
to exercise both folder arrows with a font that puts their centres below the screen.
Application checks run with contracts enabled, including font/book index bounds,
reader availability, touch/display session state and screen transitions.

## Reader session tests

The generated `book-states.img` also runs without installed fonts:
`preview/obj/reader_states_check FIXTURES/book-states.img` uses a small
in-memory sfnt. It walks a 115-page chapter forwards and backwards, reopens
saved offsets, skips empty chapters, handles an entirely empty book, follows
TOC targets, renders normal/grey/menu/contents/error screens, bounds long
language metadata and oversized font sizes, and recovers after failed opens.
Injected block failures exercise reloading the previous chapter after reaching
an empty one: a failed reload selects page 1 of its error screen rather than
retaining an out-of-range page number.

`Reader` owns the session's book, page table, metrics and layout workspace.
Its ghost `Consistent` predicate relates chapter/page counts, selected page,
text bounds and heap storage; public mutations preserve it. Pagination exports
a proved bound on every populated page offset. Contents drawing borrows the
book's arrays internally, so the global session does not export pointers that
could survive a close or reload. Language metadata is copied directly into a
35-byte buffer. Large tables remain on the heap.

## Memory

- **The environment stack is 64 KB and an overflow is silent** (the program
  just hangs). Keep large objects off it: the frame, volume and font catalogue
  are library-level in `Application`; bigger tables go on the heap.
- **The Ada heap is in PSRAM** (`HEAP_PSRAM=1` in `build.sh`, all 8 MiB):
  `new Bytes.Byte_Array (...)` is how font files and book text get loaded.
  The SD driver reads through the FIFO (no DMA), so reading straight into
  PSRAM buffers is fine.
- **Never assign an aggregate to a large object** (`X.all := (others =>
  ...)`): GNAT may build it as a temporary on the stack first. Clearing the
  glyph cache's ~80 KB table that way hung the first M5 build. Use a loop.
- Ada is case-insensitive: a local `Ok : Boolean` hides an enumeration
  literal `OK` in the same scope. Name such locals `Read_Ok`, `Walk_Ok`, ...

## Testing against a card image

`preview/obj/fat_check` runs `Fat32` over a FAT32 disk image (list
directories, or read a file back whole and in odd-sized chunks),
`preview/obj/book_check IMAGE [BOOK OUT.txt]` opens every book and loads
every chapter (or dumps one book's text; `--layout [SIZE]` also times
pagination; `--toc [BOOK]` prints the resolved tables of contents),
`preview/obj/reader_check IMAGE [SIZE]` turns through every book to the end
and back, goes to every contents entry, and checks the Reader's navigation,
`preview/obj/store_check` runs `Store_Log` through simulated power cuts, and
`preview/preview.sh CARD.img library out.pgm` renders through the same
`Fat32`/`Card_Scan`/`Font_Loader` chain the firmware uses. Make an image with
`mkfs.fat -C -F 32 -S 512 -s 8 card.img 65536` and fill it with any FAT tool
(e.g. the `pyfatfs` Python package); create/delete files first to get a
fragmented chain.

## Hardware gotchas

- GPIO1 is the master peripheral rail — raise it before panel, SD or touch.
- `X4_Display.Show` defaults to a fast (DU, ~0.6 s) update and upgrades it
  itself: to `Full` when nothing is known to be on the glass, to `Clean`
  after `Fast_Updates_Per_Clean` fast updates in a row. Ask for `Full` or
  `Clean` only for a deliberate clean screen (e.g. opening a book).
- The SD card is **read-only** by design; persistent state goes to internal
  flash (see `docs/design.md`, "Store").
- **Internal flash writes** (`Int_Flash`): anything that runs while the
  caches are suspended must be in IRAM/DRAM/ROM — no `case` (jump tables
  go to flash `.rodata`), no run-time checks, no PSRAM buffers. Check the
  disassembly of `flash_io__guarded` after touching it. The ROM driver
  thinks the chip is 2 MB; the store is at `0x110000`, and re-flashing does
  not erase it (the flash only covers bootloader, table and app).
- **Deep sleep** holds pads 1, 2, 5, 8, 9 and 14 (RTC hold) and routes
  GPIO3 to the RTC mux; the holds survive the wake reset, so anything that
  drives those pins must come after `Power.Initialize`. Test sleep by
  pressing Power; a monitor misses the wake's boot log.
- **Off** is the same deep sleep plus a mark in RTC slow memory (word 3):
  the board has no power latch (CrossPoint configures none for the X4
  Pro). `Power.Initialize` checks the mark with the pads still held and
  goes back to sleep unless the button stays down for `Power_On_Hold`.
- The CW2017 gauge reads 0 % until the X4 Pro battery profile is loaded;
  `Gauge.Initialize` checks and uploads it. It shares I2C0 with the GT911,
  so `X4_Touch.Initialize` (which sets the bus up) must run first.
