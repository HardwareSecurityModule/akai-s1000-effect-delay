# Delay 0.21 burn-in and code review

The release engine, disk and rack configuration are unchanged. These measurements use MAME 0.289, S1000 BIOS v440, 2 MB and the 0.21 engine at revision c231666. The source disk SHA-256 was `97f0244c4115e013e5f0a39f41d2bc96d213c0841afbf7bfefce9cd2c8a81f45`.

## Reproduce

Use the [local prerequisites](../BUILDING.md) and your own patched 0.21 disk. From the repo root run the following commands. Durations are emulated seconds after a 12-second boot and setup period.

```powershell
$disk = '.\s1000-delay-0.21.hds'
node tests/burn-in.cjs $disk 600 load
node tests/burn-in.cjs $disk 60 rollover
node tests/burn-in.cjs $disk 60 zero
node tests/burn-in.cjs $disk 60 recover
```

The runner checks the engine signature before using version-specific addresses. It uses a private copy under `build/run-burn-*`, removes that copy on exit and keeps the configuration, MIDI fixture and trace. No WAV is needed. Require exit code zero and a final RESULT PASS. Missing completion, a Lua error or any failed check fails the run. For a longer soak, use 3600 instead of 600.

## Measurements

- **Load, 600 s.** Exactly 13,230,000 frames and 25 wet ring wraps. All 59,503 CC events arrived. The cursor moved 300 times and MIX changed 300 times. No automatic rescues. Maximum sampled timing deviation was 22.3 frames (about 1 ms). The dry guard ranged from 360 to 391 frames and the wet guards from 362 to 401. Peak DMA backlog was 186 bytes. Maximum sampled FIFO occupancy was three bytes and the longest observed LCD write pause was 88 ms.

- **Rollover, 60 s.** Advanced only the upper frame-counter bits by an integral number of wet rings in emulator RAM. The counter crossed zero while the wheels and MIDI were active. All 5,503 CCs arrived, 30 cursor and 30 MIX changes registered and no rescue occurred. This exercises the transition that occurs after about 54 hours of operation. It does not simulate 54 hours of wear or load.
- **Zero feedback, 60 s.** Counted 1,323,008 sample RAM return reads for 1,323,008 processed frames with applied gain zero. That is about 22,050 avoidable word reads per second at this long delay.
- **Forced stall, 60 s.** A one-shot busy loop at the capture poll in volatile emulator memory left ADC and playback clocks running. One rescue restored the dry head to the guard band by 137.5 ms from injection. Capture finished 2,056 frames short of the ideal 1,323,000, consistent with losing two 1,024-frame DMA laps plus block alignment. Expect an audible interruption under this fault. The historical queue peak reached only 1,258 bytes, demonstrating why the modulo queue alone cannot detect a lap.

The existing `tests/pressure.cjs` suite supplied independent checks. Run each scenario as `node tests/pressure.cjs <scenario> <seconds> 200 $disk`. This older runner leaves disk copies and some WAVs in ignored build folders.

| Scenario | Seconds | Observed |
| --- | ---: | --- |
| busy | 610 | 117,804 CC events after unwrapping the 16-bit counter, 600 button events, 13,230,000 frames from t=10 to 610, peak 208 bytes. Wheels stressed during t=15 to 36 only. |
| whole-panel | 40 | 150 steps, maximum observed arrow latency 38 ms under synthetic extra CPU work |
| uart | 30 | 768 MIDI clocks, gate indicator and audio assertions passed |
| whole60 | 46 | Whole-note feedback survived ring wrap |
| unity | 38 | Input at 100% feedback, second input, wrap and release passed |
| gate | 33 | Threshold, routing, tail, modulation and bypass passed |

## What the probes establish

The load case changes the simulated left ADC signal every 250 ms, including silence and both polarities. It drives a Quad whole-note delay at the internal tempo, with 44,096 frames between taps. A MIDI file through the emulated UART changes filter and feedback at 100 messages/s, alternating approximately 79% and 100% feedback each second. Cursor and data dials alternate throughout. The last few seconds let MIDI drain. The event count includes setup messages. Firmware coalesces parameter updates, so a counted CC does not guarantee a distinct audible transition.

At 80 observations/s the Lua test checks dry and eight wet voice positions relative to the writer, allowing 128 to 768 frames after subtracting each tap offset. It tracks the maximum deviation from elapsed time at 22,050 Hz, LCD port activity, and MIDI FIFO occupancy. Wet PCM writes must track completed frames within two blocks and include nonzero data. The firmware's own peak queue and rescue counter cover events between observations. The recover case allows one second for realignment and requires exactly one rescue.

The 8086 updates the 32-bit frame count in two instructions at `src/engine.asm` lines 377-378. Reading the middle of a carry gave a spurious 65,536-frame jump in an early probe. The final test samples completed increments on the high-word write. Lua tap handles must also stay live throughout the run.

MAME reports that its HD61830 ROM needs redumping. LCD transfers establish activity only. The separate panel test checks arrow output. The audio probes cannot rule out isolated clicks, analogue noise, display corruption on a physical LCD or different bus timing on the rack. No physical sampler test was performed.

## Optimization priorities

1. **Skip long feedback reads at zero gain.** In [capture](../src/engine.asm#L309), test the applied gain before calling [long_read](../src/engine.asm#L2344) for delays of at least 32,768 frames. [block](../src/engine.asm#L382) already takes the clean path when gain is zero. Keep writing both histories so turning feedback back on works immediately. Check the zero-to-unity transition across a bank boundary and compare output samples before accepting a change. Update the zero profile's baseline read-count assertion for the optimized engine.
2. **Skip identical meter rows.** [meter](../src/engine.asm#L2082) schedules six 18-byte rows about every 80 ms, roughly 1,350 data bytes/s plus commands and positioning, even for a steady signal. The lower strip reuses the left level and gate state. The right-level scan is redundant in mono. Cache only fully transmitted rows, include the overload marker and gate state, invalidate on repaint and preserve LCD pacing. Avoid increasing burst sizes.
3. **Bypass inactive warble arithmetic.** [warp](../src/engine.asm#L626) multiplies and divides roughly 172 times/s even at zero depth. Restore speed 2048 on exit from modulation, then skip the calculation while inactive. This is a smaller opportunity.
4. **Reduce boot clearing only after checking the bank map.** [init](../src/engine.asm#L69) clears two CPU histories and sample banks 1 through 15. Mono uses one CPU history, bank 1 and banks 8 through 15. Confirm startup, reload, silent boot and absence of old audio before reducing this work. Keep both ADC DMA channels clocked.

The [foreground service](../src/engine.asm#L1583) batches pending edits for about 100 ms and redraws on a separate schedule. This can explain some perceived latency despite healthy capture timing. Keep capture, playback and feedback ahead of LCD work. The counts measure work. CPU speedups still need an A/B test. No optimization has been applied.
