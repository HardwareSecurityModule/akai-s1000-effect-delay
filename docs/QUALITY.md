# Delay 0.23 quality control

Turn CURSOR one step back from MIX to reach QUAL in the former IN cell. Input stays mono left. Turn DATA or send CC24 on any channel. Start with MIX 100, TYPE Single, FDBK 0, FILT 0 and WARB 0. Play bright hats or a drum break and switch between the four positions. Then raise FDBK and try the filter.

| QUAL | CC24 | Wet input capture | Sound |
| --- | --- | ---: | --- |
| CLEAN | 0-21 | 22,050 Hz | 0.21 input path, default |
| TAPE | 22-63 | 14,700 Hz | Mild reduction |
| VINT | 64-105 | 11,025 Hz | Half rate |
| GRIME | 106-127 | 7,350 Hz | Strongest reduction |

Only new input entering the delay changes quality. Stored echoes keep circulating. FILT still darkens the feedback path. The two-sample averaging filter is deliberately simple and allows aliasing. These are creative settings, not models of particular tape machines.

The 0.22 experiment used separate playback increments for the dry and wet voices. The selectable 0.23 build keeps the dry path, wet history and voice speeds on the original 22,050 Hz grid. It captures a fresh wet value every 3, 4 or 6 ADC words and holds it until the next value. This lets you switch live without retiming the existing echoes. It does not increase delay capacity or reduce the feedback workload.

## Local builds

Follow [BUILDING.md](../BUILDING.md) with your private stock disk. The default build is 0.23. Use the path printed by the quality build for the tests.

~~~powershell
node scripts/build.cjs $stock --quality
node tests/burn-in.cjs $disk 60 zero
node tests/burn-in.cjs $disk 60 recover
node tests/burn-in.cjs $disk 60 rollover
node tests/burn-in.cjs $disk 300 load
~~~

The zero-feedback test turns both wheels, checks dry ramp continuity and counts wet value changes in all four settings. The load test switches quality by MIDI while editing filter, feedback and panel controls. In MAME the 300-second run processed 6,615,008 dry frames with 29,503 CCs, 150 cursor changes, 150 MIX edits, peak backlog 226 bytes and no rescues. The separate forced stall recovered in 175 ms with an interruption. Counter rollover passed. The release was also tested on a physical S1000. [Listen to the SH-101 demo](../README.md#sh-101-demo).
