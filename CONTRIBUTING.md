# Contributing

Bug reports and small, focused pull requests are welcome. MicBoost deliberately does one thing, so please open an issue before working on a new feature.

## Scripts

| Command | What it does |
| --- | --- |
| `scripts/build.sh` | Builds and signs `~/Applications/MicBoost.app`. Set `DEST` for another folder |
| `scripts/test.sh` | Builds into `build/` and runs the audio checks. Needs no microphone |
| `scripts/libraries.sh` | Downloads the two static libraries. The build runs it for you |
| `swift scripts/icon.swift` | Redraws the icon and the social preview |

## Where things are

| File | Responsibility |
| --- | --- |
| `Booster.swift` | The sound: echo cancellation, noise reduction, volume, limiter |
| `Engine.swift` | Connecting the microphone, playback and VB-Cable through Core Audio |
| `App.swift` | The menu |
| `main.swift` | The checks, and two command line modes |
| `Libraries/` | DeepFilterNet and WebRTC, and how to rebuild them |

## Trying a change on a file

```sh
build/MicBoost.app/Contents/MacOS/MicBoost --process in.f32 out.f32 auto 1 playback.f32
```

Files are raw mono 48 kHz 32-bit floats. The arguments after the files are the boost in dB or `auto`, noise reduction on or off, and optionally what the computer was playing.

## Pull requests

- Run `scripts/test.sh`. Changes to `Booster.swift` need a check that fails without them.
- Simulated echo is much easier than a real room. Try echo changes with a real speaker, and say which one.
