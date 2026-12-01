//! The sound settings of desktop Devil Music (`src/music-sound-model.js`, `src/music-transition-model.js`,
//! `src/music-sleep.js`, `src/music-speed.js`) for the iPhone app: the same six equalizer bands, presets and
//! headroom, the crossfade lengths, the sleep timer's fade and the speeds. The app's audio tap runs the filters;
//! the coefficients are computed here, once per change, never on the audio thread.
use std::f64::consts::PI;

pub(crate) const FREQUENCIES: [f64; 6] = [60.0, 170.0, 350.0, 1000.0, 3500.0, 10000.0];
/// The desktop's peaking filters: alpha = sin(w) / 1.4, a Q of 0.7.
const Q_DIVISOR: f64 = 1.4;
pub(crate) const PRESETS: [(&str, [f64; 6]); 4] = [
    ("flat", [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]),
    ("bass", [5.0, 3.0, 0.0, -1.0, 0.0, 1.0]),
    ("voice", [-3.0, -2.0, 1.0, 3.0, 2.0, 0.0]),
    ("night", [-2.0, -1.0, 0.0, 1.0, -1.0, -3.0]),
];
pub(crate) const CROSSFADES: [u32; 6] = [0, 2, 4, 6, 8, 12];
pub(crate) const SPEEDS: [f64; 5] = [0.75, 1.0, 1.25, 1.5, 2.0];
pub(crate) const SLEEP_MINUTES: [u32; 5] = [15, 30, 45, 60, 90];
/// The last half minute of a timed sleep fades out.
pub(crate) const SLEEP_FADE_MS: f64 = 30_000.0;

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct EqualizerPreset {
    /// "flat", "bass", "voice" or "night": the app names it in the listener's language.
    pub key: String,
    pub bands: Vec<f64>,
}

/// The six gains, each within ±12 dB (missing or invalid: 0).
pub(crate) fn gains(bands: &[f64]) -> [f64; 6] {
    let mut out = [0.0; 6];
    for (i, slot) in out.iter_mut().enumerate() { *slot = bands.get(i).copied().filter(|v| v.is_finite()).map_or(0.0, |v| v.clamp(-12.0, 12.0)); }
    out
}

/// RBJ peaking filter for one band: b0, b1, b2, a1, a2, normalized by a0.
fn peaking(frequency: f64, gain: f64, sample_rate: f64) -> [f64; 5] {
    let a = 10f64.powf(gain / 40.0);
    let w = 2.0 * PI * frequency.min(sample_rate * 0.49) / sample_rate;
    let alpha = w.sin() / Q_DIVISOR;
    let c = w.cos();
    let a0 = 1.0 + alpha / a;
    [(1.0 + alpha * a) / a0, (-2.0 * c) / a0, (1.0 - alpha * a) / a0, (-2.0 * c) / a0, (1.0 - alpha / a) / a0]
}

/// Desktop equalizerHeadroom: the gain that keeps the summed boosts from clipping, with half a decibel spare.
pub(crate) fn headroom(bands: &[f64; 6], sample_rate: f64) -> f64 {
    let filters: Vec<([f64; 3], [f64; 3])> = FREQUENCIES.iter().zip(bands).map(|(f, gain)| {
        let a = 10f64.powf(gain / 40.0);
        let w = 2.0 * PI * f.min(sample_rate * 0.49) / sample_rate;
        let alpha = w.sin() / Q_DIVISOR;
        let c = w.cos();
        ([1.0 + alpha * a, -2.0 * c, 1.0 - alpha * a], [1.0 + alpha / a, -2.0 * c, 1.0 - alpha / a])
    }).collect();
    let mut peak: f64 = 1.0;
    for i in 0..=1024 {
        let w = PI * f64::from(i) / 1024.0;
        let (c, s, c2, s2) = (w.cos(), w.sin(), (2.0 * w).cos(), (2.0 * w).sin());
        let power = |v: &[f64; 3]| (v[0] + v[1] * c + v[2] * c2).powi(2) + (v[1] * s + v[2] * s2).powi(2);
        let response: f64 = filters.iter().map(|(b, a)| (power(b) / power(a)).sqrt()).product();
        peak = peak.max(response);
    }
    if peak > 1.00001 { 1.0 / (peak * 10f64.powf(0.5 / 20.0)) } else { 1.0 }
}

/// The filters for the audio tap: five coefficients per band (b0, b1, b2, a1, a2), then the headroom gain.
/// Flat bands give an empty list: the tap passes the sound through.
pub(crate) fn coefficients(bands: &[f64], sample_rate: f64) -> Vec<f64> {
    let bands = gains(bands);
    if bands.iter().all(|gain| gain.abs() < 0.01) || !(sample_rate > 1000.0) { return Vec::new(); }
    let mut out: Vec<f64> = FREQUENCIES.iter().zip(bands.iter()).flat_map(|(f, gain)| peaking(*f, *gain, sample_rate)).collect();
    out.push(headroom(&bands, sample_rate));
    out
}

/// Desktop sleepDim: the volume factor in the last half minute of a timed sleep.
pub(crate) fn sleep_dim(remaining_ms: f64) -> f64 {
    if !remaining_ms.is_finite() { return 1.0; }
    if remaining_ms >= SLEEP_FADE_MS { 1.0 } else { (remaining_ms / SLEEP_FADE_MS).max(0.0) }
}

/// Desktop stepSpeed: the next speed up or down the list.
pub(crate) fn step_speed(rate: f64, up: bool) -> f64 {
    let current = if rate.is_finite() && rate > 0.0 { rate } else { 1.0 };
    if up { SPEEDS.iter().copied().find(|s| *s > current + 0.001).unwrap_or(SPEEDS[SPEEDS.len() - 1]) }
    else { SPEEDS.iter().rev().copied().find(|s| *s < current - 0.001).unwrap_or(SPEEDS[0]) }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn flat_bands_pass_through_and_boosts_get_headroom() {
        assert!(coefficients(&[0.0; 6], 44100.0).is_empty());
        let bass = coefficients(&PRESETS[1].1, 44100.0);
        assert_eq!(bass.len(), 31);
        let gain = bass[30];
        assert!(gain < 1.0 && gain > 0.4, "{gain}");
        assert_eq!(headroom(&[-6.0; 6], 48000.0), 1.0);
        assert_eq!(gains(&[30.0, f64::NAN, -20.0]), [12.0, 0.0, -12.0, 0.0, 0.0, 0.0]);
    }

    #[test]
    fn a_peaking_filter_has_its_gain_at_its_frequency() {
        let [b0, b1, b2, a1, a2] = peaking(1000.0, 6.0, 48000.0);
        let w = 2.0 * PI * 1000.0 / 48000.0;
        let (c, s, c2, s2) = (w.cos(), w.sin(), (2.0 * w).cos(), (2.0 * w).sin());
        let num = (b0 + b1 * c + b2 * c2).powi(2) + (b1 * s + b2 * s2).powi(2);
        let den = (1.0 + a1 * c + a2 * c2).powi(2) + (a1 * s + a2 * s2).powi(2);
        let db = 10.0 * (num / den).log10();
        assert!((db - 6.0).abs() < 0.05, "{db}");
    }

    #[test]
    fn sleep_and_speed_follow_the_desktop() {
        assert_eq!(sleep_dim(60_000.0), 1.0);
        assert_eq!(sleep_dim(15_000.0), 0.5);
        assert_eq!(sleep_dim(-5.0), 0.0);
        assert_eq!(step_speed(1.0, true), 1.25);
        assert_eq!(step_speed(1.0, false), 0.75);
        assert_eq!(step_speed(2.0, true), 2.0);
    }
}
