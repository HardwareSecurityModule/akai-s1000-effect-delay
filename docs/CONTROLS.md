# S1000 Delay 0.23 · Control guide

[Installation and recovery](../README.md) · [MIDI chart](#midi-chart) · [Starting sounds](#starting-sounds) · [Troubleshooting](#troubleshooting)

## Signal path

The left input feeds a gate. The signal that gets through splits into a dry path and a delay buffer. The taps read the buffer at different times and pan across the stereo outputs. A separate feedback path takes audio one base delay old, filters it, scales it by FDBK and adds it back into the buffer.

Three things follow from this design.

- Closing the gate cuts the dry sound and stops new sound entering the delay. Echoes already in the buffer keep playing.
- Muting a tap silences that playback head. It leaves the feedback loop running.
- The filter acts on recirculating audio. With FDBK at zero, FILT has no effect, even in Quad.

## Reading the screen

```text
MIX    TYPE    GATE
TIM    SYNC    DEP
FDBK   RATI    RATE
WDTH   FILT    SHP
WARB   QUAL
```

The arrow marks the selected field. CURSOR moves across each row and wraps at either end. From MIX, two forward steps reach GATE. One backward step reaches QUAL.

**Upper meter** shows the raw left input, roughly −48 to −1 dBFS, with a brief peak hold near full scale. **Lower strip** mirrors the bar length while the gate is open and goes blank when it closes. It indicates gate state rather than output loudness. The display can miss very fast chops. The detector checks three frames per 16-frame block, so a short hit may slip past it.

| Control | Action |
| --- | --- |
| CURSOR | Select the previous or next editable field. |
| DATA | Change the selected value. For TIM in FREE, FILT, GATE, DEP and RATE in FREE, slow turns give one step, faster turns give five or 25. The first step and a reversal are fine adjustments. |
| S1–S4 | Toggle taps 1–4. `+` means active, `−` means muted, blank means unavailable in this type. A tap keeps its mute setting when you change type. |
| S5 / S6 | Previous / next field. |
| S7 / S8 | Decrease / increase. Hold for repeat. Free TIM changes by 25 ms on these keys. Use a slow DATA turn for 1 ms. |
| DISK | Hold for three seconds, then release on restart. [Mount another boot disk first](../README.md#reload-or-return-to-sampling) to load its OS without power cycling. Reload clears delay settings and audio. |

## Delay controls

| Field | Default | What it does |
| --- | --- | --- |
| **MIX** | 100% | Balances dry and wet in 5-point wheel steps. 0% gives gated dry audio, 100% gives echoes alone. A 50% setting need not sound equally loud on both paths. |
| **TYPE** | QUAD | Chooses the tap pattern below. Turn DATA one step per type. |
| **TIM** | 250 ms / 1/8 | Sets the base delay and feedback period. FREE spans 25–1,400 ms. CLK uses a note division. Changing time moves the read heads and can click. |
| **SYNC** | FREE | FREE gives TIM in milliseconds and RATE in Hz. CLK makes both follow MIDI Clock with independent note divisions. The two modes remember their own values until restart. |
| **FDBK** | 30% | Amount returned to the delay, 0–100% in 5-point wheel steps. Zero leaves the selected taps but stops recirculation. Higher values lengthen the tail. |
| **RATI** | 150% | In RAT mode only, positions tap 2 at 25–200% of TIM in 5-point steps. Below 100% tap 2 arrives first. At 100% the two taps coincide. |
| **WDTH** | 80% | Stereo spread, 0–100% in 5-point steps. Zero sends each tap equally to both outputs. At 100%, odd and even taps sit on opposite sides. A single tap can therefore disappear from one output. |
| **FILT** | 25% | Feedback low-pass amount, 0–100%. Zero bypasses filtering. Larger settings progressively darken the repeats. The scale describes an amount, not a cutoff frequency. Even 1% engages the paired-sample filter. |
| **WARB** | 0% | Pitch movement on the wet taps, 0–100% in 5-point steps. A separate triangle LFO runs at about 1.35 Hz. Try 5–15% for gentle tape movement. RATE and SHP do not change this oscillator. |
| **QUAL** | CLEAN | Set the wet input rate to 22.05, 14.7, 11.025 or 7.35 kHz. [Compare the four settings](QUALITY.md). |

### Tap patterns

| Display | Heads | With TIM at 400 ms |
| --- | --- | --- |
| SING | 1 | 400 ms |
| DUAL | 1 and 2 | 400 and 800 ms |
| RAT | 1 and 2, second scaled by RATI | 400 and 600 ms at 150% |
| QUAD | 1 through 4 | 400, 800, 1,200 and 1,600 ms |

Each successive tap has half the nominal gain of the previous one. The table gives offsets before feedback. For example, in Dual the second tap can coincide with the first feedback repeat.

**At 100% feedback**, turn FILT to 0%, leave TIM fixed and stop feeding the loop for the longest hold. Fresh audio still enters, and sustained input can saturate the loop. Close the gate or mute the source to stop adding sound. Use FILT to darken a held loop. Reduce FDBK to let the tail decay. For immediate silence mute the mixer return.

## Gate and chopping

| Field | Default | What it does |
| --- | --- | --- |
| **GATE** | −80 dBFS | OFF bypasses the gate. Otherwise the base threshold runs from −80 to 0 dBFS. Turning up towards zero admits louder signals only. Turn one detent down from −80 for OFF. |
| **DEP** | 0 dB | LFO depth from 0 to 80 dB either side of GATE. Zero gives a fixed threshold. GATE OFF disables chopping even with DEP turned up. |
| **RATE** | 2.0 Hz / 1/4 | One gate modulation cycle every selected interval. FREE spans 0.1–9.9 Hz in tenths. CLK uses the note table below. |
| **SHP** | SINE | SINE sweeps the threshold smoothly. SQR switches between its high and low values. RAND picks a new pseudorandom value once per cycle. |

With GATE at −30 dBFS and DEP at 20 dB, the threshold ranges from −50 to −10 dBFS. A steady sound at −20 dBFS crosses that range. A much louder sound may pass continuously and a much quieter one may never pass. Thresholds are limited to −80 through 0 dBFS.

The gate stays open for about 12 ms after a trigger to reduce chatter. Its edges are abrupt, even when a sine wave moves the threshold.

## MIDI chart

Connect sequencer MIDI OUT to S1000 MIDI IN. Reception is omni, so CCs on any MIDI channel can change settings. Use a dedicated port or filter unrelated controllers if needed. All values are 0–127. Continuous ranges scale linearly and round to the nearest available value. The wheel step size does not limit CC resolution.

| CC | Field | Values |
| ---: | --- | --- |
| 1 | WARB | 0–100%. A modulation wheel can control warble. |
| 12 | TIM in FREE | 25–1,400 ms. Updates the stored free time even while synced. |
| 13 | TYPE | 0–21 SING, 22–63 DUAL, 64–105 RAT, 106–127 QUAD |
| 14 | SYNC | 0–63 FREE, 64–127 CLK |
| 15 | FDBK | 0–100% |
| 16 | RATI | 25–200% |
| 17 | WDTH | 0–100% |
| 18 | IN | No effect in this mono-input release. |
| 19 | TIM in CLK | Division table below. Updates the stored division even in FREE. |
| 20 | GATE | 0 OFF, 1–127 from −80 to 0 dBFS. Value 80 gives −30 dBFS. |
| 21 | DEP | 0–80 dB. Value 64 gives 40 dB. |
| 22 | RATE | 0.1–9.9 Hz in FREE, note division in CLK. Send CC14 first. |
| 23 | SHP | 0–31 SINE, 32–95 SQR, 96–127 RAND |
| 24 | QUAL | 0–21 CLEAN, 22–63 TAPE, 64–105 VINT, 106–127 GRIME |
| 91 | MIX | 0 dry through 127 wet |

Tap toggles are front-panel controls. There are no MIDI CC assignments for S1–S4 in this release.

### MIDI Clock and note divisions

Enable MIDI Clock output at **24 pulses per quarter note**. MIDI Time Code does not supply this tempo signal. The delay uses 120 BPM until a complete quarter note has been measured. It accepts approximately 43–300 BPM. Before the first pulse and after clock loss, the LFO runs at the current tempo. MIDI Start aligns the LFO to the next clock pulse. Song position is not tracked.

TIM and RATE share the clock. TIM determines echo spacing, RATE determines one complete modulation cycle. For example, set TIM to 1/4 and RATE to 1/8 for two gate cycles per echo.

| CC19 or synced CC22 | Display | Length | Clock pulses | At 120 BPM |
| --- | --- | --- | ---: | ---: |
| 0–7 | 1/32 | Thirty-second | 3 | 62.5 ms |
| 8–23 | 1/16T | Sixteenth triplet | 4 | 83.3 ms |
| 24–39 | 1/16 | Sixteenth | 6 | 125 ms |
| 40–55 | 1/8T | Eighth triplet | 8 | 166.7 ms |
| 56–71 | 1/8 | Eighth | 12 | 250 ms |
| 72–87 | 1/8. | Dotted eighth | 18 | 375 ms |
| 88–103 | 1/4 | Quarter | 24 | 500 ms |
| 104–119 | 1/2 | Half | 48 | 1,000 ms |
| 120–127 | 1/1 | Whole | 96 | 2,000 ms |

For a whole note, divide 240 by BPM to get seconds. At 60 BPM the first tap is 4 seconds and Quad's fourth tap is 16 seconds. Near the slowest supported tempo the maximum is about 5.6 seconds for the base delay and 22.4 seconds for tap four. Long returns are rounded to 16-frame blocks, about 0.73 ms each.

## Starting sounds

These are manual starting points. Boot defaults apply to fields left out.

**Tape slap.** Try SING, TIM 110 ms, MIX 30%, FDBK 10%, FILT 40%, WDTH 0% and WARB 10%. The first echo stays clear and the short tail darkens.

**Dotted stereo pair.** Try RAT, CLK, TIM 1/8, RATI 150%, WDTH 100%, FDBK 35% and FILT 35%. At 120 BPM the first two taps arrive on opposite sides at 250 and 375 ms.

**Clocked chops.** Play a steady pad peaking around −18 dBFS. Start with MIX 0%, GATE −30 dBFS, DEP 40 dB, SHP SQR, SYNC CLK and RATE 1/4. Listen for two cycles per second at 120 BPM. Set TIM to 1/4, then bring MIX up. Change TIM to 1/8 for a denser pattern as alternating taps fill the spaces.

**Random fragments.** Try FREE, SING, TIM 450 ms, GATE −25 dBFS, DEP 30 dB, RATE 6.0 Hz, SHP RAND, FDBK 55% and MIX 50%. Adjust GATE until only fragments enter the delay.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| Nothing on either meter | Use the left input, check the source and input gain, and confirm the header says DLY 0.23. |
| Upper meter active, lower strip blank | Set GATE to OFF or lower the threshold. Set DEP to zero to remove modulation. |
| Both strips active, silence at the outputs | Try MIX 0%, check both main outputs and turn WDTH down. At 100% wet, enable at least one available tap and wait for its delay. |
| CLK sounds steady | Check the gate at MIX 0% first. Check sequencer clock transmission, DEP, and source level. With Quad, a tap arriving halfway through a gate cycle can fill the gaps. Match TIM and RATE to hear more distinct chops. |
| A loop keeps playing | Lower FDBK. Changing MIX or muting taps does not erase the buffer. |
| Unexpected pitch movement | Set WARB to zero and check for CC1 messages. |
| Controls lag or the panel stops responding | Mute the return. Stop heavy CC traffic. Reload via DISK or power down and restore your original boot disk. Report the screen version, settings, MIDI traffic and whether fresh echoes still pass. |
| Patcher rejects the disk | Start with a clean backup of the supported 4.40 hard disk. Check first volume placement. Never force a patch onto an unverified OS. |
