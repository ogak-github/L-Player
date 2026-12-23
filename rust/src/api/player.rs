//! L-Player core: owns a libmpv instance, shows its video frames in a Flutter
//! texture and streams the playback state back to Dart.
//!
//! Threads:
//! - event thread: blocks on `mpv_wait_event`, keeps [`PlayerState`] up to date
//!   and pushes [`PlayerEvent`]s to Dart.
//! - render thread: see [`crate::video`], renders frames on the GPU (Linux) or
//!   CPU and tells Flutter a new frame is available.
//! - levels thread: reads the loudness of the music from the audio filters
//!   (see [`crate::music`]) and streams it to the visualizer.

use std::ffi::{c_char, c_int, c_void, CStr, CString};
use std::ptr;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::thread::JoinHandle;

use anyhow::{anyhow, bail, Result};
use flutter_rust_bridge::frb;
use irondash_run_loop::RunLoop;

use crate::frb_generated::StreamSink;
use crate::mpv::*;
use crate::music::{self, EqGains, Equalizer};
use crate::video::{MpvHandle, VideoOutput, VideoShared};

#[frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

/// Snapshot of everything the UI needs to draw the player.
#[derive(Debug, Clone)]
pub struct PlayerState {
    /// Current position in seconds.
    pub position: f64,
    /// Duration in seconds, 0 when unknown (e.g. live streams).
    pub duration: f64,
    pub paused: bool,
    /// True when nothing is loaded (initial state, after stop or end of file).
    pub idle: bool,
    /// True while a network stream is waiting for data.
    pub buffering: bool,
    /// 0..=100, kept while muted so unmuting restores it.
    pub volume: f64,
    pub muted: bool,
    pub speed: f64,
    pub subtitles_visible: bool,
    /// Display size of the video, 0 for audio only files.
    pub video_width: i32,
    pub video_height: i32,
    pub title: String,
    /// Audio, video and subtitle tracks of the current file.
    pub tracks: Vec<MediaTrack>,
    /// True when the file only has audio, a cover image doesn't count as video.
    /// Like `music` it keeps its value until the next file is loaded.
    pub is_music: bool,
    pub music: MusicInfo,
}

/// Tags of an audio file, None when the file doesn't have them.
#[derive(Debug, Clone, Default)]
pub struct MusicInfo {
    pub title: Option<String>,
    pub artist: Option<String>,
    pub album: Option<String>,
    pub date: Option<String>,
    pub genre: Option<String>,
}

/// What the playlist shows about a file.
#[derive(Debug, Clone)]
pub struct MediaDetails {
    pub path: String,
    /// In seconds, 0 when unknown.
    pub duration: f64,
    pub music: MusicInfo,
}

/// Loudness of the music at one moment, for the visualizer.
#[derive(Debug, Clone)]
pub struct AudioLevels {
    /// Playback position the levels belong to, in seconds. Slightly ahead of
    /// what is audible right now.
    pub position: f64,
    /// Bands from low to high frequency, 0..=1.
    pub bands: Vec<f32>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TrackKind {
    Video,
    Audio,
    Subtitle,
}

#[derive(Debug, Clone)]
pub struct MediaTrack {
    /// mpv track id, unique per kind. Pass it to `select_audio_track` or
    /// `select_subtitle_track`.
    pub id: i32,
    pub kind: TrackKind,
    pub title: Option<String>,
    /// Language code, e.g. "eng" or "jpn".
    pub language: Option<String>,
    pub codec: Option<String>,
    pub selected: bool,
    /// Path of an external subtitle/audio file, None for embedded tracks.
    pub external_filename: Option<String>,
}

impl Default for PlayerState {
    fn default() -> Self {
        Self {
            position: 0.0,
            duration: 0.0,
            paused: false,
            idle: true,
            buffering: false,
            volume: 100.0,
            muted: false,
            speed: 1.0,
            subtitles_visible: true,
            video_width: 0,
            video_height: 0,
            title: String::new(),
            tracks: Vec::new(),
            is_music: false,
            music: MusicInfo::default(),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PlayerEventKind {
    StateChanged,
    FileLoaded,
    /// The current file played until the end, the UI should advance the playlist.
    EndOfFile,
    /// The current file failed to load or play, `message` has the reason.
    Error,
}

#[derive(Debug, Clone)]
pub struct PlayerEvent {
    pub kind: PlayerEventKind,
    pub state: PlayerState,
    pub message: Option<String>,
}

#[frb(opaque)]
pub struct LPlayer {
    inner: Arc<Inner>,
    video: VideoOutput,
    event_thread: Option<JoinHandle<()>>,
}

/// Center frequencies of the equalizer bands in Hz.
#[frb(sync)]
pub fn equalizer_frequencies() -> Vec<f64> {
    music::EQ_FREQUENCIES.to_vec()
}

/// Largest boost or cut of an equalizer band in dB.
#[frb(sync)]
pub fn equalizer_max_gain() -> f64 {
    music::EQ_MAX_GAIN
}

/// Reads the tags of the file `mpv` has open.
pub(crate) fn read_music_info(mpv: *mut mpv_handle) -> MusicInfo {
    let tag = |name: &str| {
        read_string(mpv, &format!("metadata/by-key/{name}"))
            .map(|value| value.trim().to_string())
            .filter(|value| !value.is_empty())
    };
    MusicInfo {
        // Web radio sends the current song as an ICY title.
        title: tag("title").or_else(|| tag("icy-title")),
        artist: tag("artist").or_else(|| tag("album_artist")),
        album: tag("album").or_else(|| tag("icy-name")),
        date: tag("date"),
        genre: tag("genre").or_else(|| tag("icy-genre")),
    }
}

/// Reads duration and tags of local files without playing them. Files that
/// can't be opened are left out.
pub fn probe_media(paths: Vec<String>, sink: StreamSink<MediaDetails>) -> Result<()> {
    // Fails once Dart stopped listening.
    crate::probe::probe(&paths, |details| sink.add(details).is_ok())
}

/// Creates the player and its video texture. `engine_handle` comes from
/// `EngineContext.instance.getEngineHandle()` on the Dart side.
/// `software_rendering` skips the GPU, which is otherwise used when it works.
pub fn create_player(engine_handle: i64, software_rendering: bool) -> Result<LPlayer> {
    let main_thread = RunLoop::sender_for_main_thread()
        .map_err(|e| anyhow!("main thread is not available: {e:?}"))?;

    // libmpv refuses to start unless numbers use the C locale.
    main_thread.send_and_wait(|| unsafe {
        libc::setlocale(libc::LC_NUMERIC, c"C".as_ptr());
    });
    let mpv = Mpv::new()?;
    // `video` is stopped before `mpv` is destroyed, see `LPlayer::drop`.
    let (mut video, hwdec) =
        VideoOutput::start(MpvHandle(mpv.0), engine_handle, software_rendering)?;
    if let Err(e) = mpv.set_option("hwdec", hwdec) {
        video.stop();
        return Err(e);
    }

    let inner = Arc::new(Inner {
        mpv,
        shutdown: AtomicBool::new(false),
        state: Mutex::new(PlayerState::default()),
        sink: Mutex::new(None),
        pending_subtitles: Mutex::new(Vec::new()),
        file_loaded: AtomicBool::new(false),
        video: video.shared(),
        levels_sink: Arc::new(Mutex::new(None)),
        equalizer: Mutex::new(Equalizer::default()),
        levels_pipe: OnceLock::new(),
    });
    inner.start_levels_thread();

    let event_thread = {
        let inner = inner.clone();
        std::thread::Builder::new()
            .name("lplayer-events".into())
            .spawn(move || event_loop(inner))
    };
    let event_thread = match event_thread {
        Ok(thread) => thread,
        Err(e) => {
            video.stop();
            return Err(e.into());
        }
    };

    Ok(LPlayer {
        inner,
        video,
        event_thread: Some(event_thread),
    })
}

impl LPlayer {
    /// Id for Flutter's `Texture(textureId: ...)` widget.
    #[frb(sync, getter)]
    pub fn texture_id(&self) -> i64 {
        self.video.texture_id()
    }

    /// Whether video is rendered on the GPU, false for software rendering.
    #[frb(sync, getter)]
    pub fn gpu_rendering(&self) -> bool {
        self.video.is_gpu()
    }

    /// Version of the loaded libmpv, e.g. "mpv 0.40.0".
    #[frb(sync, getter)]
    pub fn mpv_version(&self) -> String {
        read_string(self.inner.mpv.0, "mpv-version").unwrap_or_else(|| "mpv (unknown)".into())
    }

    /// Stream of playback events. Emits the current state right away.
    pub fn events(&self, sink: StreamSink<PlayerEvent>) -> Result<()> {
        *self.inner.sink.lock().unwrap() = Some(sink);
        self.inner.emit(PlayerEventKind::StateChanged, None);
        Ok(())
    }

    /// Loudness of the music while it plays. Never emits for videos, or when
    /// the platform can't measure it.
    pub fn audio_levels(&self, sink: StreamSink<AudioLevels>) -> Result<()> {
        *self.inner.levels_sink.lock().unwrap() = Some(sink);
        Ok(())
    }

    /// Sets the gain of every equalizer band in dB, see
    /// `equalizer_frequencies`. Only affects music, videos play unchanged.
    pub fn set_equalizer(&self, gains: Vec<f64>) -> Result<()> {
        self.inner.set_equalizer(music::sanitize_gains(&gains));
        Ok(())
    }

    /// Plays a local file or URL, replacing whatever is playing now.
    /// `subtitles` are external subtitle files added once the file is loaded.
    pub fn open(&self, uri: String, subtitles: Vec<String>) -> Result<()> {
        *self.inner.pending_subtitles.lock().unwrap() = subtitles;
        self.inner.command(&["loadfile", &uri, "replace"])?;
        self.inner.set_flag("pause", false)
    }

    pub fn play(&self) -> Result<()> {
        self.inner.set_flag("pause", false)
    }

    pub fn pause(&self) -> Result<()> {
        self.inner.set_flag("pause", true)
    }

    pub fn toggle_pause(&self) -> Result<()> {
        self.inner.command(&["cycle", "pause"])
    }

    pub fn stop(&self) -> Result<()> {
        self.inner.pending_subtitles.lock().unwrap().clear();
        self.inner.command(&["stop"])
    }

    /// Seeks to an absolute position in seconds.
    pub fn seek_to(&self, seconds: f64) -> Result<()> {
        if !self.inner.file_loaded.load(Ordering::Acquire) {
            return Ok(());
        }
        self.inner.sync_equalizer();
        self.inner
            .command(&["seek", &seconds.to_string(), "absolute"])
    }

    /// Seeks relative to the current position, negative goes backward.
    /// Uses exact seeking so small steps like 0.5s are honored.
    pub fn seek_by(&self, seconds: f64) -> Result<()> {
        if !self.inner.file_loaded.load(Ordering::Acquire) {
            return Ok(());
        }
        self.inner.sync_equalizer();
        self.inner
            .command(&["seek", &seconds.to_string(), "relative+exact"])
    }

    /// Volume in 0..=100.
    pub fn set_volume(&self, volume: f64) -> Result<()> {
        self.inner.set_double("volume", volume.clamp(0.0, 100.0))
    }

    /// Mutes audio without touching the volume.
    pub fn set_muted(&self, muted: bool) -> Result<()> {
        self.inner.set_flag("mute", muted)
    }

    /// Playback speed, 1.0 is normal.
    pub fn set_speed(&self, speed: f64) -> Result<()> {
        self.inner.set_double("speed", speed.clamp(0.1, 8.0))
    }

    pub fn set_subtitles_visible(&self, visible: bool) -> Result<()> {
        self.inner.set_flag("sub-visibility", visible)
    }

    /// Selects an audio track by id, None turns audio off.
    pub fn select_audio_track(&self, id: Option<i32>) -> Result<()> {
        self.inner.sync_equalizer();
        self.inner.set_string("aid", &track_value(id))
    }

    /// Selects a subtitle track by id, None turns subtitles off.
    pub fn select_subtitle_track(&self, id: Option<i32>) -> Result<()> {
        self.inner.set_string("sid", &track_value(id))
    }

    /// Adds an external subtitle to the current file (or to the file that is
    /// being loaded right now) and selects it.
    pub fn add_subtitle(&self, path: String) -> Result<()> {
        let mut pending = self.inner.pending_subtitles.lock().unwrap();
        if self.inner.file_loaded.load(Ordering::Acquire) {
            drop(pending);
            self.inner.command(&["sub-add", &path, "select"])
        } else {
            pending.push(path);
            Ok(())
        }
    }
}

fn track_value(id: Option<i32>) -> String {
    id.map_or_else(|| "no".to_string(), |id| id.to_string())
}

impl Drop for LPlayer {
    fn drop(&mut self) {
        // Frees mpv's render context, which has to happen while mpv is alive.
        self.video.stop();
        self.inner.shutdown.store(true, Ordering::Release);
        unsafe { mpv_wakeup(self.inner.mpv.0) };
        if let Some(thread) = self.event_thread.take() {
            let _ = thread.join();
        }
        // mpv itself is destroyed when the last `Arc<Inner>` goes away.
    }
}

// ---------------------------------------------------------------------------
// mpv handle
// ---------------------------------------------------------------------------

/// Owned mpv handle. The client API is thread safe, so sharing is fine.
struct Mpv(*mut mpv_handle);

unsafe impl Send for Mpv {}
unsafe impl Sync for Mpv {}

impl Mpv {
    fn new() -> Result<Self> {
        let handle = unsafe { mpv_create() };
        if handle.is_null() {
            bail!("mpv_create failed");
        }
        let mpv = Mpv(handle);

        // `hwdec` is set once the renderer is known, see `create_player`.
        for (name, value) in [
            // Render through the render API instead of opening a window.
            ("vo", "libmpv"),
            ("idle", "yes"),
            ("keep-open", "no"),
            ("osc", "no"),
            ("terminal", "no"),
            ("input-default-bindings", "no"),
            ("input-vo-keyboard", "no"),
            // Pick up subtitles next to the video with a similar name.
            ("sub-auto", "fuzzy"),
            // Read-ahead and rewind buffer of streams, 150 + 50 MiB by default.
            ("demuxer-max-bytes", "48MiB"),
            ("demuxer-max-back-bytes", "16MiB"),
        ] {
            mpv.set_option(name, value)?;
        }
        // mpv's own UI scripts, each one is a thread with a Lua state. Which
        // ones exist depends on the mpv version, so errors don't matter.
        // `ytdl` stays on, it opens links to video sites.
        for name in [
            "load-stats-overlay",
            "load-console",
            "load-osd-console",
            "load-select",
            "load-positioning",
            "load-commands",
            "load-context-menu",
            "load-auto-profiles",
        ] {
            let _ = mpv.set_option(name, "no");
        }
        check(unsafe { mpv_initialize(mpv.0) }, "mpv_initialize")?;

        for (id, name, format) in OBSERVED_PROPERTIES {
            check(
                unsafe { mpv_observe_property(mpv.0, *id, name.as_ptr(), *format) },
                "mpv_observe_property",
            )?;
        }
        // Runs before the audio output is set up, see `Inner::prepare_filters`.
        check(
            unsafe { mpv_hook_add(mpv.0, 0, c"on_preloaded".as_ptr(), 0) },
            "mpv_hook_add",
        )?;
        Ok(mpv)
    }

    fn set_option(&self, name: &str, value: &str) -> Result<()> {
        let c_name = CString::new(name)?;
        let c_value = CString::new(value)?;
        check(
            unsafe { mpv_set_option_string(self.0, c_name.as_ptr(), c_value.as_ptr()) },
            name,
        )
    }
}

impl Drop for Mpv {
    fn drop(&mut self) {
        unsafe { mpv_terminate_destroy(self.0) };
    }
}

const PROP_TIME_POS: u64 = 1;
const PROP_DURATION: u64 = 2;
const PROP_PAUSE: u64 = 3;
const PROP_IDLE: u64 = 4;
const PROP_BUFFERING: u64 = 5;
const PROP_VOLUME: u64 = 6;
const PROP_SPEED: u64 = 7;
const PROP_SUB_VISIBILITY: u64 = 8;
const PROP_DWIDTH: u64 = 9;
const PROP_DHEIGHT: u64 = 10;
const PROP_MEDIA_TITLE: u64 = 11;
// Observed without a value, any change refreshes `PlayerState::tracks`.
const PROP_TRACK_LIST: u64 = 12;
const PROP_AID: u64 = 13;
const PROP_SID: u64 = 14;
const PROP_MUTE: u64 = 15;
// Observed without a value, any change refreshes `PlayerState::music`.
const PROP_METADATA: u64 = 16;

const OBSERVED_PROPERTIES: &[(u64, &CStr, c_int)] = &[
    (PROP_TIME_POS, c"time-pos", MPV_FORMAT_DOUBLE),
    (PROP_DURATION, c"duration", MPV_FORMAT_DOUBLE),
    (PROP_PAUSE, c"pause", MPV_FORMAT_FLAG),
    (PROP_IDLE, c"idle-active", MPV_FORMAT_FLAG),
    (PROP_BUFFERING, c"paused-for-cache", MPV_FORMAT_FLAG),
    (PROP_VOLUME, c"volume", MPV_FORMAT_DOUBLE),
    (PROP_SPEED, c"speed", MPV_FORMAT_DOUBLE),
    (PROP_SUB_VISIBILITY, c"sub-visibility", MPV_FORMAT_FLAG),
    (PROP_DWIDTH, c"dwidth", MPV_FORMAT_INT64),
    (PROP_DHEIGHT, c"dheight", MPV_FORMAT_INT64),
    (PROP_MEDIA_TITLE, c"media-title", MPV_FORMAT_STRING),
    (PROP_TRACK_LIST, c"track-list", MPV_FORMAT_NONE),
    (PROP_AID, c"aid", MPV_FORMAT_NONE),
    (PROP_SID, c"sid", MPV_FORMAT_NONE),
    (PROP_MUTE, c"mute", MPV_FORMAT_FLAG),
    (PROP_METADATA, c"metadata", MPV_FORMAT_NONE),
];

// ---------------------------------------------------------------------------
// Shared player state
// ---------------------------------------------------------------------------

struct Inner {
    mpv: Mpv,
    shutdown: AtomicBool,
    state: Mutex<PlayerState>,
    sink: Mutex<Option<StreamSink<PlayerEvent>>>,
    /// External subtitles to add once the file being loaded is ready.
    pending_subtitles: Mutex<Vec<String>>,
    file_loaded: AtomicBool,
    video: Arc<VideoShared>,
    levels_sink: Arc<Mutex<Option<StreamSink<AudioLevels>>>>,
    equalizer: Mutex<Equalizer>,
    /// Write end of the pipe the audio filters print their measurements to.
    /// Has to stay below `mpv`: fields drop in order, and mpv must be gone
    /// before the pipe closes.
    levels_pipe: OnceLock<std::io::PipeWriter>,
}

impl Inner {
    /// Without this thread everything but the visualizer still works, so
    /// failures are only logged.
    fn start_levels_thread(&self) {
        // ffmpeg can only write to a file descriptor we give it on Unix.
        if !cfg!(unix) {
            return;
        }
        let sink = self.levels_sink.clone();
        let result = std::io::pipe().and_then(|(reader, writer)| {
            // Ends by itself once mpv and `levels_pipe` are gone.
            std::thread::Builder::new()
                .name("lplayer-levels".into())
                .spawn(move || {
                    music::read_tap(std::io::BufReader::new(reader), |frame| {
                        if let Some(sink) = sink.lock().unwrap().as_ref() {
                            let _ = sink.add(AudioLevels {
                                position: frame.position,
                                bands: frame.bands,
                            });
                        }
                    })
                })?;
            Ok(writer)
        });
        match result {
            Ok(writer) => {
                let _ = self.levels_pipe.set(writer);
            }
            Err(e) => eprintln!("lplayer: visualizer unavailable: {e}"),
        }
    }

    fn levels_fd(&self) -> Option<i32> {
        #[cfg(unix)]
        {
            use std::os::fd::AsRawFd;
            self.levels_pipe.get().map(|pipe| pipe.as_raw_fd())
        }
        #[cfg(not(unix))]
        None
    }

    /// Puts the filters in place for music and removes them for videos. Runs
    /// while mpv waits in the `on_preloaded` hook, so the file starts with the
    /// right filters instead of switching audibly.
    fn prepare_filters(&self) {
        let is_music = self.detect_music();
        let mut equalizer = self.equalizer.lock().unwrap();
        equalizer.active = is_music;
        self.write_filters(&mut equalizer);
    }

    fn write_filters(&self, equalizer: &mut Equalizer) {
        let filters = if equalizer.active {
            music::filter_graph(&equalizer.gains, self.levels_fd())
        } else {
            String::new()
        };
        equalizer.out_of_sync = false;
        if let Err(e) = self.set_string("af", &filters) {
            eprintln!("lplayer: audio filters unavailable: {e:#}");
        }
    }

    /// Changes the running filters in place, rebuilding them for every step of
    /// a slider would make the sound stutter.
    fn set_equalizer(&self, gains: EqGains) {
        let mut equalizer = self.equalizer.lock().unwrap();
        let old = std::mem::replace(&mut equalizer.gains, gains);
        if !equalizer.active || old == gains {
            return;
        }
        equalizer.out_of_sync = true;
        for (band, gain) in gains.iter().enumerate() {
            if *gain == old[band] {
                continue;
            }
            // Fails when no audio is playing, `sync_equalizer` covers that.
            let _ = self.command(&[
                "af-command",
                music::FILTER_LABEL,
                "g",
                &gain.to_string(),
                &music::eq_filter_name(band),
            ]);
        }
    }

    /// mpv rebuilds the filters from the `af` property when seeking or
    /// switching tracks, which would bring back gains from before
    /// [`Inner::set_equalizer`]. Call this right before doing either.
    fn sync_equalizer(&self) {
        let mut equalizer = self.equalizer.lock().unwrap();
        if equalizer.out_of_sync {
            self.write_filters(&mut equalizer);
        }
    }

    /// True when the current file has audio and no video besides cover art.
    fn detect_music(&self) -> bool {
        let count: i32 = self
            .get_string("track-list/count")
            .and_then(|count| count.parse().ok())
            .unwrap_or(0);
        let mut has_audio = false;
        for index in 0..count {
            let field = |name: &str| self.get_string(&format!("track-list/{index}/{name}"));
            match field("type").as_deref() {
                Some("audio") => has_audio = true,
                Some("video") if field("albumart").as_deref() != Some("yes") => return false,
                _ => {}
            }
        }
        has_audio
    }

    /// Re-reads the tags. Only call from the event thread, never while holding
    /// the state lock.
    fn refresh_music(&self) {
        let music = read_music_info(self.mpv.0);
        self.state.lock().unwrap().music = music;
    }

    fn command(&self, args: &[&str]) -> Result<()> {
        let c_args = args
            .iter()
            .map(|arg| CString::new(*arg))
            .collect::<Result<Vec<_>, _>>()?;
        let mut ptrs: Vec<*const c_char> = c_args.iter().map(|arg| arg.as_ptr()).collect();
        ptrs.push(ptr::null());
        check(
            unsafe { mpv_command(self.mpv.0, ptrs.as_mut_ptr()) },
            args[0],
        )
    }

    fn set_double(&self, name: &str, mut value: f64) -> Result<()> {
        let c_name = CString::new(name)?;
        check(
            unsafe {
                mpv_set_property(
                    self.mpv.0,
                    c_name.as_ptr(),
                    MPV_FORMAT_DOUBLE,
                    &mut value as *mut f64 as *mut c_void,
                )
            },
            name,
        )
    }

    fn set_flag(&self, name: &str, value: bool) -> Result<()> {
        let c_name = CString::new(name)?;
        let mut flag: c_int = value.into();
        check(
            unsafe {
                mpv_set_property(
                    self.mpv.0,
                    c_name.as_ptr(),
                    MPV_FORMAT_FLAG,
                    &mut flag as *mut c_int as *mut c_void,
                )
            },
            name,
        )
    }

    fn set_string(&self, name: &str, value: &str) -> Result<()> {
        let c_name = CString::new(name)?;
        let c_value = CString::new(value)?;
        check(
            unsafe { mpv_set_property_string(self.mpv.0, c_name.as_ptr(), c_value.as_ptr()) },
            name,
        )
    }

    fn get_string(&self, name: &str) -> Option<String> {
        read_string(self.mpv.0, name)
    }

    /// Re-reads `track-list`. Only call from the event thread, never while
    /// holding the state lock.
    fn refresh_tracks(&self) {
        let count: i32 = self
            .get_string("track-list/count")
            .and_then(|count| count.parse().ok())
            .unwrap_or(0);
        let tracks = (0..count)
            .filter_map(|index| {
                let field = |name: &str| self.get_string(&format!("track-list/{index}/{name}"));
                let kind = match field("type")?.as_str() {
                    "video" => TrackKind::Video,
                    "audio" => TrackKind::Audio,
                    "sub" => TrackKind::Subtitle,
                    _ => return None,
                };
                Some(MediaTrack {
                    id: field("id")?.parse().ok()?,
                    kind,
                    title: field("title"),
                    language: field("lang"),
                    codec: field("codec"),
                    selected: field("selected").as_deref() == Some("yes"),
                    external_filename: field("external-filename"),
                })
            })
            .collect();
        self.state.lock().unwrap().tracks = tracks;
    }

    fn emit(&self, kind: PlayerEventKind, message: Option<String>) {
        let state = self.state.lock().unwrap().clone();
        if let Some(sink) = self.sink.lock().unwrap().as_ref() {
            let _ = sink.add(PlayerEvent {
                kind,
                state,
                message,
            });
        }
    }

    /// Applies an observed property change, returns false for unknown ids.
    fn apply_property(&self, id: u64, prop: &mpv_event_property) -> bool {
        let mut state = self.state.lock().unwrap();
        match id {
            PROP_TIME_POS => state.position = prop_double(prop).unwrap_or(0.0),
            PROP_DURATION => state.duration = prop_double(prop).unwrap_or(0.0),
            PROP_PAUSE => state.paused = prop_flag(prop).unwrap_or(false),
            PROP_IDLE => state.idle = prop_flag(prop).unwrap_or(true),
            PROP_BUFFERING => state.buffering = prop_flag(prop).unwrap_or(false),
            PROP_VOLUME => state.volume = prop_double(prop).unwrap_or(state.volume),
            PROP_MUTE => state.muted = prop_flag(prop).unwrap_or(state.muted),
            PROP_SPEED => state.speed = prop_double(prop).unwrap_or(state.speed),
            PROP_SUB_VISIBILITY => {
                state.subtitles_visible = prop_flag(prop).unwrap_or(state.subtitles_visible)
            }
            PROP_DWIDTH | PROP_DHEIGHT => {
                let value = prop_int64(prop).unwrap_or(0) as i32;
                if id == PROP_DWIDTH {
                    state.video_width = value;
                } else {
                    state.video_height = value;
                }
                self.video
                    .set_video_size(state.video_width, state.video_height);
            }
            PROP_MEDIA_TITLE => state.title = prop_string(prop).unwrap_or_default(),
            _ => return false,
        }
        true
    }
}

fn prop_double(prop: &mpv_event_property) -> Option<f64> {
    (prop.format == MPV_FORMAT_DOUBLE && !prop.data.is_null())
        .then(|| unsafe { *(prop.data as *const f64) })
}

fn prop_flag(prop: &mpv_event_property) -> Option<bool> {
    (prop.format == MPV_FORMAT_FLAG && !prop.data.is_null())
        .then(|| unsafe { *(prop.data as *const c_int) } != 0)
}

fn prop_int64(prop: &mpv_event_property) -> Option<i64> {
    (prop.format == MPV_FORMAT_INT64 && !prop.data.is_null())
        .then(|| unsafe { *(prop.data as *const i64) })
}

fn prop_string(prop: &mpv_event_property) -> Option<String> {
    if prop.format != MPV_FORMAT_STRING || prop.data.is_null() {
        return None;
    }
    let value = unsafe { *(prop.data as *const *const c_char) };
    (!value.is_null()).then(|| {
        unsafe { CStr::from_ptr(value) }
            .to_string_lossy()
            .into_owned()
    })
}

// ---------------------------------------------------------------------------
// Event thread
// ---------------------------------------------------------------------------

fn event_loop(inner: Arc<Inner>) {
    loop {
        let event = unsafe { &*mpv_wait_event(inner.mpv.0, -1.0) };
        if inner.shutdown.load(Ordering::Acquire) {
            break;
        }
        match event.event_id {
            MPV_EVENT_SHUTDOWN => break,
            MPV_EVENT_PROPERTY_CHANGE => {
                let prop = unsafe { &*(event.data as *const mpv_event_property) };
                let changed = match event.reply_userdata {
                    PROP_TRACK_LIST | PROP_AID | PROP_SID => {
                        inner.refresh_tracks();
                        true
                    }
                    PROP_METADATA => {
                        // Keep the old tags on screen between two songs.
                        let loaded = inner.file_loaded.load(Ordering::Acquire);
                        if loaded {
                            inner.refresh_music();
                        }
                        loaded
                    }
                    id => inner.apply_property(id, prop),
                };
                if changed {
                    inner.emit(PlayerEventKind::StateChanged, None);
                }
            }
            MPV_EVENT_HOOK => {
                let hook = unsafe { &*(event.data as *const mpv_event_hook) };
                inner.prepare_filters();
                // mpv doesn't continue loading the file without this.
                unsafe { mpv_hook_continue(inner.mpv.0, hook.id) };
            }
            MPV_EVENT_START_FILE => inner.file_loaded.store(false, Ordering::Release),
            MPV_EVENT_FILE_LOADED => {
                let subtitles = {
                    let mut pending = inner.pending_subtitles.lock().unwrap();
                    inner.file_loaded.store(true, Ordering::Release);
                    std::mem::take(&mut *pending)
                };
                for path in subtitles {
                    if let Err(e) = inner.command(&["sub-add", &path, "select"]) {
                        inner.emit(PlayerEventKind::Error, Some(e.to_string()));
                    }
                }
                let is_music = inner.detect_music();
                inner.refresh_music();
                // The property change event comes later, until then this would
                // be the duration of the previous file.
                let duration = read_duration(inner.mpv.0);
                {
                    let mut state = inner.state.lock().unwrap();
                    state.is_music = is_music;
                    state.duration = duration;
                }
                inner.emit(PlayerEventKind::FileLoaded, None);
            }
            MPV_EVENT_END_FILE => {
                inner.file_loaded.store(false, Ordering::Release);
                let end = unsafe { &*(event.data as *const mpv_event_end_file) };
                match end.reason {
                    MPV_END_FILE_REASON_EOF => inner.emit(PlayerEventKind::EndOfFile, None),
                    MPV_END_FILE_REASON_ERROR => {
                        inner.emit(PlayerEventKind::Error, Some(error_string(end.error)))
                    }
                    _ => {}
                }
            }
            _ => {}
        }
    }
}
