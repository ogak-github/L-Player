# L-Player

Video/audio player built with Flutter. Playback runs on libmpv, driven from Rust
through flutter_rust_bridge. See `CoreConcept.md` for the feature list.

# Progress
- CPU Rendering (In Progress)  
- GPU Rendering (In Progress, Linux)
Linux (InProgress)
MacOS (Not Yet)
Windows (Not Yet)
iOS (Not Yet)
Android (Not Yet)

## How it fits together

```
Flutter UI (lib/ui)  ──>  PlayerController + PlaylistController (lib/player)
        │                              │ flutter_rust_bridge
        │ Texture(textureId)           ▼
        └──────────────  LPlayer (rust/src/api/player.rs)
                           ├─ event thread: mpv events -> PlayerEvent stream
                           └─ render thread (rust/src/video): mpv GPU or SW render -> irondash_texture
```

- The playlist (order, shuffle, subtitles per item) lives in Dart. Rust plays a
  single file at a time and reports `endOfFile` so Dart can move to the next item.
- Durations and tags in the playlist are read in the background by a second mpv
  that only opens the files (`rust/src/probe.rs`). Streams are not opened before
  they are played.
- The playlist is saved in `playlist.json` next to the settings and comes back on
  the next start, without playing by itself.
- On Linux, mpv renders with OpenGL ES in its own EGL context on the render
  thread. Each frame texture is shared with Flutter as an EGLImage and shown
  through a Flutter GL texture (irondash_texture), so frames never touch the
  CPU and hardware decoding can stay zero-copy (VA-API). EGL is loaded at
  runtime, no extra packages needed.
- When the GPU path can't start (or Software is picked in the settings, or with
  `LPLAYER_RENDERER=sw`, which wins over the settings), mpv's software
  render API draws into RGBA buffers shown through a pixel buffer texture. Big
  videos are downscaled to 1080p there to keep the copy cheap.

- Audio files get a music view instead of the video: cover art (embedded, or
  `cover.jpg` and friends next to the file), tags, a visualizer with several
  styles, each with its own motion, and palettes (`lib/ui/wave_painter.dart`)
  and a 10 band equalizer with
  presets. mpv treats covers as video, so they use the same texture.
- Equalizer and bars are one ffmpeg filter graph inside mpv
  (`rust/src/music.rs`), only active for music. The bars show the real audio:
  a side branch measures 24 frequency bands and prints them with timestamps into
  a pipe, and the UI shows them when that moment is audible.
- Equalizer gains and the look of the visualizer are saved in `~/.config/lplayer/settings.json`
  (`~/Library/Application Support` on macOS, `%APPDATA%` on Windows).
- Lyrics below the cover come from the first place that has them: a `.lrc` file
  with the same name next to the song, earlier downloads in
  `~/.config/lplayer/lyrics`, then [LRCLIB](https://lrclib.net). Searching sends
  the title, artist and duration there, it can be turned off in the lyrics menu.
  Lines with times follow the music and seek when clicked.

- The mini player (button in the title bar) is the same window made small and
  borderless by `linux/runner/mini_window.cc`. Its bars move with the music and
  are the seek bar at the same time.
  Wayland doesn't let apps keep themselves on top: right click the mini player
  and pick "Always on Top".

## Setup (Linux)

```sh
sudo apt install libmpv-dev
flutter pub get
flutter run -d linux
```

To make a `.deb` (ends up in `build/deb`):

```sh
flutter build linux --release
linux/packaging/build_deb.sh
```

After changing the public API in `rust/src/api/`, regenerate the bindings:

```sh
flutter_rust_bridge_codegen generate
```

## Shortcuts

| Key | Action |
| --- | --- |
| Space | Play / pause |
| ← / → | Seek back / forward by the selected step |
| ↑ / ↓ | Volume ±5 |
| `[` / `]` | Slower / faster |
| N / P | Next / previous |
| S | Subtitles on / off |
| F | Fullscreen on / off |
| Esc | Exit fullscreen |
| L | Show / hide playlist |
| M | Mini player on / off |
| Ctrl+, or `?` | Settings, which also list these shortcuts |
