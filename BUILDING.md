# Building and testing Delay 0.23

For normal use, download [the bootable SCSI image](https://github.com/HardwareSecurityModule/akai-s1000-effect-delay/releases/download/v0.23-scsi/s1000-delay-0.23-136KiB.hds) and follow the [installation guide](README.md). These steps are for contributors rebuilding the patch from source.

## Local prerequisites

- Windows with Node.js 24 and NASM 2.16.03, the versions used for this build. Use NASM 2.16.03 for byte-identical output. NASM 2.15.05 changes two bytes and fails the release hash check. The scripts use Node built-ins. Put NASM on PATH or set the NASM environment variable to the executable path.
- MAME 0.289 at `mame/mame.exe`, with your own working S1000 ROM set under `mame/roms`. The harness uses the `s1000` driver, `v440` BIOS, 2 MB and a scratch SCSI disk at ID 5.
- A backup of a stock S1000 OS 4.40 hard disk image. The first volume of the first partition must have one OS entry. Its 102,208-byte OS file must have SHA-256 `b4bb4cb71066764a4d658c9ee87b54257d672ca74b00653ef01578b88faaafbc`. This is the hash of the OS file inside the disk.
- Space for a copy of the disk, an emulator copy and WAV recordings. Every run creates a separate ignored directory under `build/`.

No Akai files or third-party executables are supplied.

## Build

From the repository root in PowerShell, set the input path to your own disk.

```powershell
$stock = 'D:\Akai\HD5_S1000_OS.hds'
node scripts/build.cjs $stock
```

The first line gives the output directory. Wait for **PASS** before using the result. Copy that path into the next commands.

```powershell
$run = 'build/run-XXXXXX'
$disk = Join-Path $run 's1000-delay-0.23.hds'
node tests/test-patcher.cjs $stock $disk
```

The build generates LCD glyphs and numeric tables, assembles `src/engine.asm` with `src/gate.asm`, verifies the stock OS, installs the delay code and writes a new disk. The emulator runs against a second copy. The startup check compares all 1,920 LCD bytes and verifies capture, control input, MIDI changes, output and disk integrity.

The disk and OS headers use revision `0x0465` for boot selection. Use the on-screen DLY number to identify the release. Use `--legacy-021` to build the previous release. See the [quality tests](docs/QUALITY.md#local-builds) for the current build. The historical option `--legacy-020` after the input filename selects the previous oscillator for comparison.

## Focused checks

The pressure harness takes a scenario, duration in seconds, MIDI load rate for scenarios that generate a sweep, and a disk path. These commands operate on disposable copies.

```powershell
node tests/pressure.cjs boot-load 40 200 $disk
node tests/pressure.cjs whole-panel 40 200 $disk
node tests/pressure.cjs gate 33 200 $disk
node tests/pressure.cjs lfo-clock 43 200 $disk
node tests/pressure.cjs uart 30 200 $disk
node tests/pressure.cjs switch-clock 32 200 $disk
node tests/pressure.cjs whole 46 200 $disk
node tests/pressure.cjs whole60 46 200 $disk
node tests/pressure.cjs unity 38 200 $disk
node tests/pressure.cjs stall 33 200 $disk
node tests/reload.cjs $disk
```

- **boot-load** and **whole-panel** add work in emulated RAM and check meter activity and audio timing. The panel test exercises 150 cursor positions with repeated gate edits.
- **gate** checks the default threshold, negative input, mono isolation, feedback tails and three modulation shapes. **lfo-clock** injects clock bytes at the MIDI queue and checks all nine rates.
- **uart** sends 768 clock pulses through emulated MIDI IN. It compares captured dry audio with overlapping taps and matched timing. **switch-clock** uses the wheel to alternate FREE and CLK, then tests clock loss.
- **whole** and **whole60** verify whole-note feedback through ring wrap at 120 and 60 BPM. **unity** checks new hits and release at 100% feedback.
- **stall** deliberately pauses the emulated CPU. Inspect the printed hit times and trace for recovery and old audio. **reload** checks the three-second DISK hold. A second disk argument tests switching versions.

To exercise a heavier MIDI stream, run the builder again.

```powershell
$env:STRESS = 'yes'
node scripts/build.cjs $stock
Remove-Item Env:STRESS
```

The stress pass checks 800 CCs. Run the normal build as well for the listening fixtures. MAME is a useful regression test. Confirm physical controls, input gain, clock reception and timing separately on the rack.

## Offline patcher

```powershell
node scripts/package.cjs $run
node tests/test-patcher.cjs $stock $disk
```

The packager checks the assembled engine against the approved release hash before embedding it in `tools/patcher.html`. It never embeds the original disk or OS. The browser verifies the source and resulting OS hashes. The Node test runs the page logic against a simulated file selection, checks byte identity and tests rejection of malformed and previously modified images.

When preparing a new version, review the assembled payload, test it and update the approved engine hash, patched OS hash, version strings and release links together. Keep donor disks and full patched copies private. Archive anything you need outside `build/` before cleaning test outputs.

## Compact SCSI release

The 0.23 image uses three 8 KiB metadata blocks, one directory block and 13 blocks for the 102,208-byte OS. The final block has 4,288 bytes of zero padding. The builder checks the OS hash and creates a fresh filesystem without copying unused space or other files.

~~~powershell
$compact = Join-Path $run "s1000-delay-0.23-136KiB.hds"
node scripts/compact.cjs $disk $compact
Get-FileHash $compact
node tests/reload.cjs $compact
node tests/burn-in.cjs $compact 90 load
node tests/burn-in.cjs $compact 90 recover
node tests/pressure.cjs unity 38 200 $compact
~~~

Expected SHA-256 is `ef3c5c09b1e87d650b05fa4fa151d5c2225eae6a4520fbbd84cab0d142875302`.
