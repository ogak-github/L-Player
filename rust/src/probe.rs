//! Reads duration and tags of files without playing them, for the playlist.
//!
//! One mpv opens the files one after another. Everything needed is known once
//! a file is opened, and since no track is ever selected nothing is decoded.

use std::ffi::{c_char, CStr, CString};
use std::ptr;

use anyhow::{bail, Result};

use crate::api::player::{read_music_info, MediaDetails};
use crate::mpv::*;

struct Prober(*mut mpv_handle);

impl Drop for Prober {
    fn drop(&mut self) {
        unsafe { mpv_terminate_destroy(self.0) };
    }
}

/// Calls `on_details` for every file that could be opened, until it returns
/// false.
pub(crate) fn probe(
    paths: &[String],
    mut on_details: impl FnMut(MediaDetails) -> bool,
) -> Result<()> {
    let handle = unsafe { mpv_create() };
    if handle.is_null() {
        bail!("mpv_create failed");
    }
    let mpv = Prober(handle);
    for (name, value) in [
        (c"idle", c"yes"),
        (c"terminal", c"no"),
        (c"ao", c"null"),
        (c"vo", c"null"),
        (c"aid", c"no"),
        (c"vid", c"no"),
        (c"sid", c"no"),
        // Don't search the folder for files that belong to this one.
        (c"sub-auto", c"no"),
        (c"audio-file-auto", c"no"),
        (c"cover-art-auto", c"no"),
    ] {
        check(
            unsafe { mpv_set_option_string(mpv.0, name.as_ptr(), value.as_ptr()) },
            &name.to_string_lossy(),
        )?;
    }
    check(unsafe { mpv_initialize(mpv.0) }, "mpv_initialize")?;
    check(
        unsafe { mpv_hook_add(mpv.0, 0, c"on_preloaded".as_ptr(), 0) },
        "mpv_hook_add",
    )?;

    for path in paths {
        let Ok(c_path) = CString::new(path.as_str()) else {
            continue;
        };
        // Usually the header is enough. Analyzing the content takes ten times
        // as long because it decodes the cover, but some files (MP3 without
        // Xing header, raw AAC, MPEG-TS) don't tell their duration otherwise.
        let mut details = open(&mpv, path, &c_path, c"nostreams")?;
        if details.as_ref().is_some_and(|found| found.duration <= 0.0) {
            details = open(&mpv, path, &c_path, c"auto")?.or(details);
        }
        if let Some(details) = details {
            if !on_details(details) {
                break;
            }
        }
    }
    Ok(())
}

/// Opens one file, None when that fails. `probe_info` is mpv's
/// `demuxer-lavf-probe-info`.
fn open(
    mpv: &Prober,
    path: &str,
    c_path: &CStr,
    probe_info: &CStr,
) -> Result<Option<MediaDetails>> {
    check(
        unsafe {
            mpv_set_property_string(
                mpv.0,
                c"demuxer-lavf-probe-info".as_ptr(),
                probe_info.as_ptr(),
            )
        },
        "demuxer-lavf-probe-info",
    )?;
    let mut details = None;
    let mut args: [*const c_char; 3] = [c"loadfile".as_ptr(), c_path.as_ptr(), ptr::null()];
    check(unsafe { mpv_command(mpv.0, args.as_mut_ptr()) }, "loadfile")?;
    loop {
        let event = unsafe { &*mpv_wait_event(mpv.0, -1.0) };
        match event.event_id {
            MPV_EVENT_HOOK => {
                let hook = unsafe { &*(event.data as *const mpv_event_hook) };
                let id = hook.id;
                details = Some(MediaDetails {
                    path: path.to_string(),
                    duration: read_duration(mpv.0),
                    music: read_music_info(mpv.0),
                });
                unsafe { mpv_hook_continue(mpv.0, id) };
            }
            // Always comes: files that open fine end because no track is
            // selected, the others because they failed.
            MPV_EVENT_END_FILE => return Ok(details),
            MPV_EVENT_SHUTDOWN => bail!("mpv shut down"),
            _ => {}
        }
    }
}
