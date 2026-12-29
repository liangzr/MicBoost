<div align="center">
<img src="docs/icon.png" width="144" alt="MicBoost icon">

# MicBoost

**Sit back from your microphone. Callers still hear you loud and clear.**

[![CI](https://github.com/liangzr/MicBoost/actions/workflows/ci.yml/badge.svg)](https://github.com/liangzr/MicBoost/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/liangzr/MicBoost?color=0a7a6d)](https://github.com/liangzr/MicBoost/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-ffbe1a)](LICENSE)
![macOS 14.2+](https://img.shields.io/badge/macOS-14.2%2B-062f2b)

**[Website, with a microphone you can walk away from](https://liangzr.github.io/MicBoost/)**

<img src="docs/demo.svg" width="840" alt="Loudness of the same voice at 10 cm, 1.2 m and 60 cm. The microphone signal nearly disappears at 1.2 m; with MicBoost it recovers within a few seconds">
</div>

MicBoost is a menu bar app for people whose microphone stands on the desk instead of in front of their mouth. It turns your voice up by up to 40 dB, removes background noise, and stops callers from hearing themselves through your speakers. Everything runs on your Mac: no account, no network connection, no recording.

## Install

Requires macOS 14.2 or later on Apple silicon.

1. Install [VB-CABLE](https://vb-audio.com/Cable/), a free virtual audio device. It carries the sound from MicBoost to your meeting app.
2. Download `MicBoost.zip` from the [latest release](https://github.com/liangzr/MicBoost/releases/latest), unzip it and move `MicBoost.app` to your Applications folder.
3. Open it. The app is not notarized by Apple, so macOS blocks the first launch. Go to **System Settings → Privacy & Security** and click **Open Anyway**. If you would rather not, [build it yourself](#build-from-source).
4. Allow the two permissions it asks for:

| Permission | Used for |
| --- | --- |
| Microphone | Hearing you |
| System Audio Recording | Knowing what your speakers play, so it can be removed from the microphone |

Sound is processed in memory and never written to disk.

## Use

Click the microphone in the menu bar and choose yours under **Microphone**. Then select **VB-Cable** as the microphone in Zoom, Meet, Teams or any other app.

| Setting | What it does |
| --- | --- |
| Boost slider | A fixed boost from 0 to 40 dB. Available when Automatic Volume is off; 18 dB is a good start |
| Automatic Volume | Keeps you equally loud near and far |
| Echo Cancellation | Removes what your speakers play. Turn it off when you wear headphones |
| Noise Reduction | Removes fans, traffic and room noise |

The menu shows the level going in and coming out. Loud sounds are limited to -3 dB, so moving close does not distort.

**Too quiet or no change at all?** The app you are recording with is probably using another microphone. Voice Memos and others follow **System Settings → Sound → Input**, and macOS likes to switch that to a Bluetooth speaker when one connects. Set it to VB-Cable.

## How it works

```
microphone ─┐
            ├─ echo cancellation ─ noise reduction ─ volume ─ limiter ─ VB-Cable ─ meeting app
playback ───┘
```

- **Echo.** WebRTC's AEC3, as used in Chrome, compares the microphone with what your Mac plays. After a pause it starts afresh, because Bluetooth speakers often resume with a different delay.
- **Noise.** [DeepFilterNet 3](https://github.com/Rikorose/DeepFilterNet), a small neural network made for speech. It lowers noise by up to 30 dB instead of cutting to silence, which avoids the effect of a door opening and closing around every sentence.
- **Volume.** The automatic mode only learns from speech. Typing does not turn it up, and neither does echo.
- **Delay.** 40 ms. On the Apple silicon Mac it was developed on, it uses about 12% of one core.

The chart above is a synthetic voice in a simulated room, run through the app with Automatic Volume and Noise Reduction on. The microphone signal differs by 18 dB between positions, the result by 7 dB, including the seconds it takes to adapt.

## Limits

- When you and a caller speak at the same moment through a speaker, your voice gets quieter, more so from further away. Headphones avoid this.
- Short bursts of echo can remain, mostly just after a speaker starts playing.
- Boosting cannot undo room reverb. Beyond a metre or so you will be loud, but sound like you are in a room.
- The microphone has to run at 48 kHz. Bluetooth headsets usually cannot.
- It was developed with one USB microphone and one Bluetooth speaker on macOS 26. Other devices and older versions are untested; [reports are welcome](https://github.com/liangzr/MicBoost/issues).

## Build from source

You need Xcode or its command line tools.

```sh
git clone https://github.com/liangzr/MicBoost.git
cd MicBoost
scripts/build.sh          # builds and signs ~/Applications/MicBoost.app
open ~/Applications/MicBoost.app
```

The first build downloads two prebuilt libraries (43 MB); [build them yourself](Libraries/README.md) if you prefer. Without a certificate the build is signed ad hoc, and macOS asks for the permissions again after every rebuild. Set `CODESIGN_IDENTITY` to the name of a code signing certificate to avoid that. See [CONTRIBUTING.md](CONTRIBUTING.md) for the rest.

## License

[MIT](LICENSE). The libraries keep their own licenses, listed in [THIRD-PARTY-NOTICES.txt](THIRD-PARTY-NOTICES.txt). MicBoost is not affiliated with VB-Audio, nor with other projects of the same name.
