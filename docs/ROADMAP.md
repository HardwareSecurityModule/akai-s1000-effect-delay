# Delay roadmap

[Current release and installation](../README.md) · [Controls](CONTROLS.md)

These ideas are for later releases. The alpha starts with fixed defaults and keeps edits in RAM.

## A standalone delay disk

- Offer a bank of factory sounds at boot.
- Let players name, save and recall patches on the same disk as the delay OS.
- Load the user bank automatically at startup. Decide how to handle restoring the last patch and saving edits automatically.
- Preserve user patches across upgrades. Test missing banks and interrupted saves on disposable copies.

## Sound and performance

- Try a grime control that progressively changes the character of each repeat. Compare softer bandwidth, saturation and reduced effective bit depth.
- Smooth tap changes and measure timing, gain and latency on physical hardware.
- Keep audio processing ahead of LCD refresh. Test capture, buffer wrap, panel response and recovery in MAME before rack trials.
