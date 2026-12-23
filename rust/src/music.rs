//! Audio filters for music: a graphic equalizer plus a tap that measures how
//! loud each frequency band is, for the visualizer.
//!
//! Both live in one libavfilter graph inside mpv. The tap is a side branch, so
//! it never touches what is heard. It prints its measurements with timestamps
//! into a pipe, because audio is filtered a few hundred milliseconds before it
//! is audible and the UI needs to know when to show them.

use std::fmt::Write as _;
use std::io::BufRead;

/// mpv label of the filter graph, needed to send it commands.
pub(crate) const FILTER_LABEL: &str = "music";

/// Center frequencies of the equalizer bands in Hz, one octave apart.
pub(crate) const EQ_FREQUENCIES: [f64; 10] = [
    31.0, 62.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0,
];

/// Largest boost or cut of an equalizer band in dB.
pub(crate) const EQ_MAX_GAIN: f64 = 12.0;

pub(crate) type EqGains = [f64; EQ_FREQUENCIES.len()];

/// What the user picked versus what mpv is running.
#[derive(Default)]
pub(crate) struct Equalizer {
    pub gains: EqGains,
    /// True while music is loaded, so the filters are in mpv's `af` property.
    pub active: bool,
    /// Gains were changed on the running filters but not in the `af` property.
    pub out_of_sync: bool,
}

/// Copies `gains` into a valid set of band gains, missing bands stay flat.
pub(crate) fn sanitize_gains(gains: &[f64]) -> EqGains {
    let mut result = EqGains::default();
    for (band, gain) in result.iter_mut().zip(gains) {
        if gain.is_finite() {
            *band = gain.clamp(-EQ_MAX_GAIN, EQ_MAX_GAIN);
        }
    }
    result
}

/// libavfilter instance name of an equalizer band, target for `af-command`.
pub(crate) fn eq_filter_name(band: usize) -> String {
    format!("equalizer@b{band}")
}

/// The visualizer measures one band per channel, and 22.2 is the standard
/// layout with 24 of them. Filters can only pick channels by name.
const TAP_CHANNELS: [&str; 24] = [
    "FL", "FR", "FC", "LFE", "BL", "BR", "FLC", "FRC", "BC", "SL", "SR", "TC", "TFL", "TFC", "TFR",
    "TBL", "TBC", "TBR", "LFE2", "TSL", "TSR", "BFC", "BFL", "BFR",
];
const TAP_MIN_FREQUENCY: f64 = 40.0;
const TAP_MAX_FREQUENCY: f64 = 16000.0;

fn tap_octaves(band: usize) -> f64 {
    let range = (TAP_MAX_FREQUENCY / TAP_MIN_FREQUENCY).log2();
    range * band as f64 / (TAP_CHANNELS.len() - 1) as f64
}

/// Value for mpv's `af` property. `tap_fd` is the write end of the pipe for
/// the visualizer, None leaves the tap out.
pub(crate) fn filter_graph(gains: &EqGains, tap_fd: Option<i32>) -> String {
    let mut graph = format!("@{FILTER_LABEL}:lavfi=[");
    for (band, (frequency, gain)) in EQ_FREQUENCIES.iter().zip(gains).enumerate() {
        let name = eq_filter_name(band);
        let _ = write!(graph, "{name}=f={frequency}:t=o:w=1:g={gain},");
    }
    // Boosted bands can go over full scale, limit instead of clipping.
    graph.push_str("alimiter=limit=1:level=0:latency=1");
    if let Some(fd) = tap_fd {
        graph.push_str(",asplit[out][tap];[tap]");
        push_tap(&mut graph, fd);
    }
    graph.push(']');
    graph
}

fn push_tap(graph: &mut String, fd: i32) {
    // 1024 samples at 44.1 kHz give about 43 measurements per second.
    graph.push_str(
        "aformat=sample_rates=44100:channel_layouts=mono,asetnsamples=n=1024:p=0,pan=22.2",
    );
    for channel in 0..TAP_CHANNELS.len() {
        let _ = write!(graph, "|c{channel}=c0");
    }
    for (band, channel) in TAP_CHANNELS.iter().enumerate() {
        let frequency = TAP_MIN_FREQUENCY * tap_octaves(band).exp2();
        let _ = write!(
            graph,
            ",bandpass=f={frequency:.1}:t=o:w=0.4:channels={channel}"
        );
    }
    let _ = write!(
        graph,
        ",astats=metadata=1:reset=1:measure_overall=none:measure_perchannel=RMS_level\
         ,ametadata=mode=print:file='pipe\\:{fd}':direct=1,anullsink"
    );
}

/// One measurement of the visualizer tap.
#[derive(Debug, PartialEq)]
pub(crate) struct TapFrame {
    /// Playback position it belongs to, in seconds.
    pub position: f64,
    /// Loudness per band from low to high, 0..=1 relative to the song.
    pub bands: Vec<f32>,
}

/// Reads measurements until the write end of the pipe is closed.
pub(crate) fn read_tap(reader: impl BufRead, mut on_frame: impl FnMut(TapFrame)) {
    let mut position = None;
    let mut levels: Vec<f64> = Vec::with_capacity(TAP_CHANNELS.len());
    let mut scale = LevelScale::default();
    // Lines look like this, the first one starts a new measurement:
    //   frame:12   pts:12288   pts_time:0.278639
    //   lavfi.astats.1.RMS_level=-23.456789
    for line in reader.lines() {
        let Ok(line) = line else { break };
        if line.starts_with("frame:") {
            position = line
                .split_once("pts_time:")
                .and_then(|(_, time)| time.trim().parse::<f64>().ok());
            levels.clear();
        } else if let Some((_, level)) = line.split_once(".RMS_level=") {
            // Silence is printed as "-inf", which parses fine.
            levels.push(level.trim().parse().unwrap_or(f64::NEG_INFINITY));
            // Bands are printed in order, the last one completes the frame.
            if levels.len() == TAP_CHANNELS.len() {
                if let Some(position) = position.take() {
                    on_frame(TapFrame {
                        position,
                        bands: scale.apply(position, &levels),
                    });
                }
            }
        }
    }
}

/// Maps dB levels to 0..=1 relative to how loud the song has been lately.
/// Most music is mastered so loud that on a fixed scale all bands stay close
/// to the top and the beat is hardly visible.
#[derive(Default)]
struct LevelScale {
    /// Recent loudness per band in dB, empty before the first measurement.
    references: Vec<f64>,
    position: f64,
}

impl LevelScale {
    /// Measurements per second, see [`push_tap`].
    const RATE: f64 = 44100.0 / 1024.0;
    /// How fast references follow louder and quieter music, per second. Slow
    /// on the way down, so a quiet verse still looks quieter than the chorus.
    const RISE: f64 = 4.0;
    const FALL: f64 = 0.08;
    const SILENCE: f64 = -90.0;
    /// Keeps noise in quiet parts from being blown up.
    const MIN_REFERENCE: f64 = -50.0;
    /// Distance in dB from the bottom to the top, and the part of it that is
    /// left above the reference for beats.
    const RANGE: f64 = 26.0;
    const HEADROOM: f64 = 4.0;
    /// 1 scales every band on its own, 0 all of them by the loudest one.
    const OWN_REFERENCE: f64 = 0.7;
    /// Above 1 makes loud and quiet differ more.
    const CONTRAST: f64 = 1.3;

    fn apply(&mut self, position: f64, levels: &[f64]) -> Vec<f32> {
        // Music gets quieter towards the treble, lift it to keep the balance.
        // `max` also turns NaN into silence.
        let levels: Vec<f64> = levels
            .iter()
            .enumerate()
            .map(|(band, level)| (level + tap_octaves(band)).max(Self::SILENCE))
            .collect();
        // Going back in time means a new song or a seek.
        if position < self.position || self.references.len() != levels.len() {
            self.references = levels.clone();
        }
        self.position = position;
        for (reference, level) in self.references.iter_mut().zip(&levels) {
            let speed = if level > reference {
                Self::RISE
            } else {
                Self::FALL
            };
            *reference += (level - *reference) * (1.0 - (-speed / Self::RATE).exp());
            *reference = reference.max(Self::MIN_REFERENCE);
        }
        let loudest = self
            .references
            .iter()
            .copied()
            .fold(Self::MIN_REFERENCE, f64::max);
        levels
            .iter()
            .zip(&self.references)
            .map(|(level, reference)| {
                let reference =
                    Self::OWN_REFERENCE * reference + (1.0 - Self::OWN_REFERENCE) * loudest;
                let bottom = reference + Self::HEADROOM - Self::RANGE;
                let normalized = ((level - bottom) / Self::RANGE).clamp(0.0, 1.0);
                normalized.powf(Self::CONTRAST) as f32
            })
            .collect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gains_are_clamped_and_padded() {
        let gains = sanitize_gains(&[3.5, 99.0, -99.0, f64::NAN]);
        assert_eq!(gains, [3.5, 12.0, -12.0, 0., 0., 0., 0., 0., 0., 0.]);
        assert_eq!(sanitize_gains(&[1.0; 20]), [1.0; 10]);
    }

    #[test]
    fn graph_has_gains_and_optional_tap() {
        let mut gains = EqGains::default();
        gains[5] = -4.5;
        let graph = filter_graph(&gains, None);
        assert!(graph.starts_with("@music:lavfi=[equalizer@b0=f=31:t=o:w=1:g=0,"));
        assert!(graph.contains("equalizer@b5=f=1000:t=o:w=1:g=-4.5,"));
        assert!(!graph.contains("asplit"));
        assert!(filter_graph(&gains, Some(7)).contains(r"file='pipe\:7'"));
    }

    fn frame_text(time: &str, level: &str) -> String {
        let mut text = format!("frame:0    pts:0       pts_time:{time}\n");
        for channel in 1..=TAP_CHANNELS.len() {
            text += &format!("lavfi.astats.{channel}.RMS_level={level}\n");
        }
        text
    }

    #[test]
    fn tap_output_is_parsed() {
        // The incomplete first frame is dropped.
        let text = format!(
            "frame:0 pts:0 pts_time:9\nlavfi.astats.1.RMS_level=-3\n{}{}{}",
            frame_text("1.5", "-inf"),
            frame_text("1.75", "0.0"),
            frame_text("2", "nan"),
        );
        let mut frames = Vec::new();
        read_tap(text.as_bytes(), |frame| frames.push(frame));
        let expected = [(1.5, 0.0), (1.75, 1.0), (2.0, 0.0)];
        assert_eq!(frames.len(), expected.len());
        for (frame, (position, level)) in frames.iter().zip(expected) {
            assert_eq!(frame.position, position);
            assert_eq!(frame.bands, vec![level; TAP_CHANNELS.len()]);
        }
    }

    /// Lowest and highest value of a middle band during 5 seconds of music at
    /// `level` dB with a beat 10 dB above it twice per second.
    fn beat_range(scale: &mut LevelScale, start: f64, level: f64) -> (f32, f32) {
        let (mut low, mut high) = (1.0f32, 0.0f32);
        for frame in 0..215 {
            let level = if frame % 21 < 4 { level + 10.0 } else { level };
            let position = start + f64::from(frame) / LevelScale::RATE;
            let value = scale.apply(position, &[level; TAP_CHANNELS.len()])[8];
            if frame > 86 {
                low = low.min(value);
                high = high.max(value);
            }
        }
        (low, high)
    }

    #[test]
    fn beats_are_visible_in_loud_and_quiet_songs() {
        for level in [-20.0, -40.0] {
            let (low, high) = beat_range(&mut LevelScale::default(), 0.0, level);
            assert!(low > 0.1 && high - low > 0.3, "{level} dB: {low}..{high}");
        }
    }

    #[test]
    fn quiet_part_looks_quieter_but_new_song_starts_fresh() {
        let mut scale = LevelScale::default();
        let (_, chorus) = beat_range(&mut scale, 0.0, -20.0);
        let (_, verse) = beat_range(&mut scale, 5.0, -32.0);
        assert!(verse < chorus - 0.2, "{verse} vs {chorus}");
        let (_, next_song) = beat_range(&mut scale, 0.0, -32.0);
        assert!((next_song - chorus).abs() < 0.05, "{next_song} vs {chorus}");
    }

    /// Prints the graph for checking it against a real libmpv.
    #[test]
    #[ignore]
    fn print_graph() {
        println!("{}", filter_graph(&EqGains::default(), Some(99)));
    }
}
