# Akai S1000 Effect Delay

Turn an Akai S1000 into a **mono-in, stereo-out tape-style delay**. Play through up to four taps, darken the repeats with a feedback filter, add pitch warble, or chop a sustained sound with a MIDI-clocked gate.

**0.21 alpha · Tested on a real S1000 with PiSCSI.** This is an unofficial modification of Akai OS 4.40. It takes over the sampler for the session. The original sampler menus are unavailable until you boot the stock OS again.

[Download the offline patcher](https://github.com/HardwareSecurityModule/akai-s1000-effect-delay/releases/download/v0.21-alpha/patcher.html) · [Controls and MIDI CCs](docs/CONTROLS.md) · [Build and test](BUILDING.md)

<img src="assets/panel.png" alt="Delay 0.21 screen with the input meter, three columns of controls and four enabled taps" width="600">

*The delay screen captured in MAME.*

## Make a boot disk

You need an Akai S1000 with at least 2 MB of sample RAM, a way to boot a hard disk image such as PiSCSI, and your own **stock S1000 OS 4.40** on a raw Akai `.hds` image. Use the first volume in the first partition. It must contain exactly one OS file. A ROM dump, floppy image, previous Delay build or Enhanced OS will fail verification.

1. **Back up your disk and save your samples and programs.** Booting Delay clears RAM. Keep your original disk available for recovery.
2. Download `patcher.html` from the [alpha release](https://github.com/HardwareSecurityModule/akai-s1000-effect-delay/releases/tag/v0.21-alpha). Open the downloaded file in a modern browser. It works offline without installing any tools.
3. Choose your backup `.hds` file. The patcher checks the disk structure and the original OS checksum, applies the modifications in memory and verifies the result.
4. Select **Save patched copy**. Use the new filename `s1000-delay-0.21.hds`. Never overwrite your original. The copy includes all other files on that disk, including personal samples.
5. With the sampler off, mount the new image as a SCSI hard disk. We used PiSCSI **ID 5**, LUN 0. Use a free ID on your bus. For the first test, make this the only bootable disk and remove any floppy.
6. Mute the mixer return, connect the source to the **left analogue input** and connect **both main outputs** to the mixer. Avoid feeding the return back into its own send.
7. Power on. Look for **DLY 0.21** on the LCD. The disk reports 4.99 for boot selection. The delay screen identifies the actual release.

## Hear your first echo

Send a short sound. The defaults are **100% wet**, Quad, 250 ms and 30% feedback. Bring up the return slowly. Expect taps at about 250, 500, 750 and 1,000 ms, with more repeats from feedback.

- **Mixer send** — keep MIX at 100%. The mixer already carries the dry sound.
- **Direct connection** — try MIX 40% so you hear the input alongside the repeats.
- **Verify input** — set GATE to OFF and MIX to 0%. The upper meter shows input. The lower strip follows the gate.

Turn **CURSOR** to move the arrow and **DATA** to change the value. S1–S4 toggle taps. S5/S6 move between controls. S7/S8 decrease or increase the value.

Read the [full control guide](docs/CONTROLS.md) for the signal path, every parameter, MIDI value ranges, note divisions, example sounds and troubleshooting.

## Reload or return to sampling

**You can switch operating systems without power cycling the S1000.** Reload runs the normal ROM boot sequence and loads the OS on the selected boot disk.

1. Mute the mixer return and wait until the disk is idle.
2. On PiSCSI, replace the mounted image at the same SCSI ID with another bootable S1000 disk. To return to sampling, mount your original Akai OS disk.
3. Hold **DISK** for three seconds and release it as the S1000 restarts. The new disk’s OS will load. If you leave the Delay disk mounted, it reloads Delay.

Reload clears delay settings and audio. If several bootable disks are connected, normal boot priority applies.

## Alpha limitations

- Settings and delay memory reset at boot. There is no patch storage yet.
- Audio runs at 22.05 kHz. The dry path is digital with about 17.4 ms of buffering plus converter latency. Use a mixer send for a direct dry signal.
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
| [assets](assets) | Front panel screenshot |

## Licence

The original code and documentation in this project are licensed under [Apache License 2.0](LICENSE). Akai firmware, ROMs and disk images are excluded from the licence and from this repository. Supply your own original OS. Share the patcher and source, and keep the resulting disk private.

This independent project is unaffiliated with Akai.
