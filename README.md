# Akai S1000 Effect Delay
I had a mad thought that I could repurpose the S1000 as a digital delay unit, so here it is! It isn't perfect yet, but it sounds decent (sound demo from my SH-101 below) - completely replaces the sampler OS with the delay. Try it, have fun, give feedback. I'll keep developing it in the meantime to try and make it solidly reliable and with more features as you'd expect from a digital delay - at the moment it has up to four taps, modulation for that space echo warble, plus you can adjust the quality level down from 16 bit to 8 - it just lops off the appropriate bits of the incoming sample.

Made by machine, directed by human.

## Controls reference

[▶ Listen to the SH-101 demo](https://raw.githubusercontent.com/HardwareSecurityModule/akai-s1000-effect-delay/main/assets/sh101-s1000-delay.wav) · [Full control guide](docs/CONTROLS.md) · [MIDI value chart](docs/CONTROLS.md#midi-chart) · [Installation](#make-a-boot-disk) · [Download SCSI disk · 136 KiB](https://github.com/HardwareSecurityModule/akai-s1000-effect-delay/releases/download/v0.23-scsi/s1000-delay-0.23-136KiB.hds)

Turn **CURSOR** to select a field and **DATA** to change it. The table follows the screen from left to right, one row at a time.

| Field | Default | MIDI CC | Function |
| --- | --- | --- | --- |
| **MIX** | 100% | 91 | Balance gated dry input (0%) and wet echoes (100%). |
| **TYPE** | QUAD | 13 | Choose SING (one tap), DUAL (1× and 2×), RAT (adjustable second tap) or QUAD (1× through 4×). |
| **GATE** | −80 dBFS | 20 | Set the input threshold from −80 to 0 dBFS or turn it OFF. Existing echoes ring out when the gate closes. |
| **TIM** | 250 ms / 1/8 | 12 / 19 | Set the base delay and feedback period. Use CC12 for 25–1,400 ms or CC19 for a clock division. |
| **SYNC** | FREE | 14 | Switch TIM and RATE between free timing and MIDI Clock (CLK). Each has its own [note division](docs/CONTROLS.md#midi-clock-and-note-divisions). |
| **DEP** | 0 dB | 21 | Move the gate threshold by up to 80 dB either side of GATE. Zero stops modulation. |
| **FDBK** | 30% | 15 | Feed 0–100% of the delay back into itself. At 100%, new input can build up quickly. |
| **RATI** | 150% | 16 | In RAT mode, set tap 2 to 25–200% of TIM. |
| **RATE** | 2.0 Hz / 1/4 | 22 | Set the gate LFO speed to 0.1–9.9 Hz or one cycle per selected note, from 1/32 to 1/1. |
| **WDTH** | 80% | 17 | Spread alternating taps from centred (0%) to hard left and right (100%). |
| **FILT** | 25% | 74 | Darken each trip through the feedback loop. Zero bypasses the filter. |
| **SHP** | SINE | 23 | Select a smooth sweep (SINE), alternating thresholds (SQR) or a random threshold per cycle (RAND). |
| **WARB** | 0% | 1 | Add pitch movement to the echoes with a separate 1.35 Hz triangle LFO. |
| **QUAL** | CLEAN | 24 | Choose the [wet input rate](docs/QUALITY.md) with CLEAN, TAPE, VINT or GRIME. The dry signal and existing echoes keep their timing. |

**S1–S4** toggle taps. **S5/S6** select the previous or next field. **S7/S8** decrease or increase the value. Hold **DISK** for three seconds to [reload the selected boot disk](#reload-or-return-to-sampling).

## SH-101 demo

[**▶ Listen to the Roland SH-101 through Akai S1000 Delay 0.23**](https://raw.githubusercontent.com/HardwareSecurityModule/akai-s1000-effect-delay/main/assets/sh101-s1000-delay.wav) · 19 seconds · stereo WAV

Recorded on a real S1000. Listen for the filter sweep around 14 seconds. I’m adjusting the SH-101 live while the earlier notes echo underneath.

## About the alpha

Turn an Akai S1000 into a **mono-in, stereo-out tape-style delay**. Play through up to four taps, darken the repeats with a feedback filter, add pitch warble, or chop a sustained sound with a MIDI-clocked gate.

**0.23 alpha · Tested on a real S1000 with PiSCSI.** This is an unofficial modification of Akai OS 4.40. It takes over the sampler for the session. The original sampler menus are unavailable until you boot the stock OS again.

[Starting sounds](docs/CONTROLS.md#starting-sounds) · [Troubleshooting](docs/CONTROLS.md#troubleshooting) · [Build and test](BUILDING.md)

<img src="assets/panel.png" alt="Delay 0.23 screen with the input meter, three columns of controls and four enabled taps" width="600">

*The delay screen captured in MAME.*

## Make a boot disk

[**Download the bootable SCSI disk (136 KiB)**](https://github.com/HardwareSecurityModule/akai-s1000-effect-delay/releases/download/v0.23-scsi/s1000-delay-0.23-136KiB.hds) for the Akai S1000 with at least 2 MB of sample RAM. Mount the raw `.hds` file directly. No patching or extraction is needed.

This disk contains only Delay 0.23. All 17 blocks are allocated. Keep your samples and programs on another disk. The delay engine was tested on a real S1000. The compact layout passed cold boot and DISK reload in MAME and awaits a physical rack test.

1. **Save your samples and programs.** Booting Delay clears RAM. Keep your original disk available for recovery.
2. With the sampler off, mount the new image as a SCSI hard disk. We used PiSCSI **ID 5**, LUN 0. Use a free ID on your bus. For the first test, make this the only bootable disk and remove any floppy.
3. Mute the mixer return, connect the source to the **left analogue input** and connect **both main outputs** to the mixer. Avoid feeding the return back into its own send.
4. Power on. Look for **DLY 0.23** on the LCD. The disk uses revision `0x0465` for boot selection. The delay screen identifies the actual release.

### Optional offline patcher

To build a copy on your own disk, start with **stock S1000 OS 4.40** on a raw Akai `.hds` image. Use the first volume in the first partition. It must contain exactly one OS file. A ROM dump, floppy image, previous Delay build or Enhanced OS will fail verification.

1. Download `patcher.html` from the [alpha release](https://github.com/HardwareSecurityModule/akai-s1000-effect-delay/releases/tag/v0.23-alpha). Open the downloaded file in a modern browser. It works offline without installing any tools.
2. Choose your backup `.hds` file. The patcher checks the disk structure and the original OS checksum, applies the modifications in memory and verifies the result.
3. Select **Save patched copy**. Use the new filename `s1000-delay-0.23.hds`. Never overwrite your original. The copy includes all other files on that disk, including personal samples.

## Hear your first echo

Send a short sound. The defaults are **100% wet**, Quad, 250 ms and 30% feedback. Bring up the return slowly. Expect taps at about 250, 500, 750 and 1,000 ms, with more repeats from feedback.

- **Mixer send** — keep MIX at 100%. The mixer already carries the dry sound.
- **Direct connection** — try MIX 40% so you hear the input alongside the repeats.
- **Verify input** — set GATE to OFF and MIX to 0%. The upper meter shows input. The lower strip follows the gate.

## Reload or return to sampling

**You can switch operating systems without power cycling the S1000.** Reload runs the normal ROM boot sequence and loads the OS on the selected boot disk.

1. Mute the mixer return and wait until the disk is idle.
2. On PiSCSI, replace the mounted image at the same SCSI ID with another bootable S1000 disk. To return to sampling, mount your original Akai OS disk.
3. Hold **DISK** for three seconds and release it as the S1000 restarts. The new disk’s OS will load. If you leave the Delay disk mounted, it reloads Delay.

Reload clears delay settings and audio. If several bootable disks are connected, normal boot priority applies.

## Alpha limitations

- Settings and delay memory reset at boot. There is no patch storage yet.
- The dry path and delay buffer run at 22.05 kHz. QUAL changes how often new audio enters the delay. The dry path is digital with about 17.4 ms of buffering plus converter latency. Use a mixer send for a direct dry signal.
- Abrupt time, tap or gate changes can click. High feedback can build up quickly. Start at low return volume.
- Audio takes priority over the screen. Very fast edits can briefly lag. Short transients can escape the gate detector.
- Hardware testing covers the S1000. Other Akai models and disk formats are unverified.

## Project layout

| Folder | Contents |
| --- | --- |
| [src](src) | Delay engine, front panel, gate and LFO assembly |
| [scripts](scripts) | Build, LCD asset generation and patcher packaging |
| [tools](tools) | [Self-contained offline patcher](tools/patcher.html) |
| [tests](tests) | MAME simulations and patcher verification |
| [docs](docs) | [Control reference](docs/CONTROLS.md) and [roadmap](docs/ROADMAP.md) |
| [assets](assets) | Front panel screenshot and SH-101 demo recording |

## Licence

The original code and documentation in this project are licensed under [Apache License 2.0](LICENSE). The SCSI release image contains modified Akai OS 4.40 firmware. The Apache licence does not cover Akai firmware or ROMs.

This independent project is unaffiliated with Akai.
