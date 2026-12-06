//! Native Aparat (`aparat.com`) video and playlist probing via Aparat's public v1 API.
//!
//! yt-dlp does not have a playlist extractor for Aparat (`aparat.com/playlist/<id>`), and its
//! single-video extractor frequently breaks on HTML changes. Aparat's JSON API exposes both
//! playlist entries and direct progressive MP4 streams per quality, which also lets Prism use
//! its accelerated segmented downloader.

use std::collections::HashSet;

use serde_json::Value;

use crate::choices::{self, VideoCodec};
use crate::error::{Result, VideoError};
use crate::model::{
    Container, Format, FormatKind, PlaylistEntry, PlaylistInfo, Probe, RequestContext, VideoInfo,
    VideoOptions,
};
use crate::tools;

const API_BASE: &str = "https://www.aparat.com";
const MAX_PLAYLIST_PAGES: usize = 50;

#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) enum AparatTarget {
    Video(String),
    Playlist(String),
}

fn is_aparat_host(host: &str) -> bool {
    let h = host.trim_end_matches('.').to_ascii_lowercase();
    h == "aparat.com" || h.ends_with(".aparat.com")
}

/// Extract the Aparat video UID or playlist ID from a URL, if it is one.
pub(crate) fn target(url: &str, want_playlist: bool) -> Option<AparatTarget> {
    let u = url::Url::parse(url).ok()?;
    if !is_aparat_host(u.host_str()?) {
        return None;
    }
    let segs: Vec<&str> = u
        .path_segments()
        .map(|s| s.filter(|p| !p.is_empty()).collect())
        .unwrap_or_default();

    // `https://www.aparat.com/playlist/<id>` (with optional trailing slug)
    if segs.first().is_some_and(|s| s.eq_ignore_ascii_case("playlist"))
        && let Some(id) = segs.get(1).filter(|id| !id.is_empty())
    {
        return Some(AparatTarget::Playlist((*id).to_string()));
    }

    // `https://www.aparat.com/v/<uid>` (optionally with `?playlist=<id>`)
    if segs.first().is_some_and(|s| s.eq_ignore_ascii_case("v"))
        && let Some(uid) = segs.get(1).filter(|id| !id.is_empty())
    {
        if want_playlist
            && let Some((_, pid)) = u.query_pairs().find(|(k, v)| k == "playlist" && !v.is_empty())
        {
            return Some(AparatTarget::Playlist(pid.into_owned()));
        }
        return Some(AparatTarget::Video((*uid).to_string()));
    }

    // `https://www.aparat.com/video/video/embed/videohash/<uid>`
    if segs.len() >= 5
        && segs[0].eq_ignore_ascii_case("video")
        && segs[1].eq_ignore_ascii_case("video")
        && segs[2].eq_ignore_ascii_case("embed")
        && segs[3].eq_ignore_ascii_case("videohash")
        && !segs[4].is_empty()
    {
        return Some(AparatTarget::Video(segs[4].to_string()));
    }

    None
}

/// Probe an Aparat video or playlist.
///
/// Returns `Ok(None)` for a single video whose API response has no direct MP4 streams so the
/// caller can fall back to `yt-dlp`.
pub(crate) async fn probe(
    target: &AparatTarget,
    page_url: &str,
    ctx: &RequestContext,
    opts: &VideoOptions,
) -> Result<Option<Probe>> {
    let client = tools::http_client(opts, true)?;
    match target {
        AparatTarget::Playlist(id) => probe_playlist(&client, id, page_url, ctx).await.map(Some),
        AparatTarget::Video(uid) => probe_video(&client, uid, page_url, ctx, opts).await,
    }
}

async fn get_json(client: &reqwest::Client, url: &str, ctx: &RequestContext) -> Result<Value> {
    let mut req = client.get(url).header("Accept", "application/json");
    if let Some(ua) = &ctx.user_agent {
        req = req.header("User-Agent", ua);
    }
    if let Some(r) = &ctx.referer {
        req = req.header("Referer", r);
    }
    let resp = req
        .send()
        .await
        .map_err(|e| VideoError::Other(format!("Aparat request failed: {e}")))?;
    if !resp.status().is_success() {
        return Err(VideoError::Other(format!(
            "Aparat returned HTTP {}",
            resp.status().as_u16()
        )));
    }
    let bytes = resp
        .bytes()
        .await
        .map_err(|e| VideoError::Other(format!("Failed reading Aparat response: {e}")))?;
    serde_json::from_slice::<Value>(&bytes)
        .map_err(|e| VideoError::Other(format!("Invalid Aparat JSON response: {e}")))
}

async fn probe_playlist(
    client: &reqwest::Client,
    playlist_id: &str,
    page_url: &str,
    ctx: &RequestContext,
) -> Result<Probe> {
    let api_url = format!("{API_BASE}/api/fa/v1/video/playlist/one/playlist_id/{playlist_id}");
    let root = get_json(client, &api_url, ctx).await?;
    let (mut info, expected_cnt, link_next) = parse_playlist_json(&root, playlist_id, page_url)?;

    if let Some(next_path) = link_next
        && expected_cnt.is_some_and(|cnt| info.entries.len() < cnt)
    {
        let mut seen: HashSet<String> = info
            .entries
            .iter()
            .filter_map(|e| e.id.clone())
            .collect();
        let fallback_uploader = info.uploader.clone();
        for page in 1..=MAX_PLAYLIST_PAGES {
            let paged_path = replace_page_segment(&next_path, page);
            let next_url = if paged_path.starts_with("http://") || paged_path.starts_with("https://")
            {
                paged_path
            } else {
                format!("{API_BASE}{paged_path}")
            };
            let Ok(page_json) = get_json(client, &next_url, ctx).await else {
                break;
            };
            let added = append_playlist_page(
                &page_json,
                &mut info.entries,
                &mut seen,
                fallback_uploader.as_deref(),
            );
            if added == 0 || expected_cnt.is_some_and(|cnt| info.entries.len() >= cnt) {
                break;
            }
        }
    }

    if info.entries.is_empty() {
        return Err(VideoError::Other(
            "No videos found in this Aparat playlist.".into(),
        ));
    }

    Ok(Probe::Playlist(info))
}

async fn probe_video(
    client: &reqwest::Client,
    uid: &str,
    page_url: &str,
    ctx: &RequestContext,
    opts: &VideoOptions,
) -> Result<Option<Probe>> {
    let api_url = format!("{API_BASE}/api/fa/v1/video/video/show/videohash/{uid}");
    let root = get_json(client, &api_url, ctx).await?;
    let prefer = VideoCodec::preferred(opts.preferred_codec.as_deref());
    Ok(parse_video_json(&root, uid, page_url, prefer).map(|v| Probe::Video(Box::new(v))))
}

fn replace_page_segment(path: &str, page: usize) -> String {
    if let Some(pos) = path.find("/page/") {
        let after = &path[pos + "/page/".len()..];
        if let Some(slash) = after.find('/') {
            return format!("{}/page/{}{}", &path[..pos], page, &after[slash..]);
        }
        return format!("{}/page/{}", &path[..pos], page);
    }
    path.to_string()
}

fn non_empty_str(v: Option<&Value>) -> Option<String> {
    v.and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(String::from)
}

fn parse_f64(v: Option<&Value>) -> Option<f64> {
    let v = v?;
    v.as_f64()
        .or_else(|| v.as_i64().map(|n| n as f64))
        .or_else(|| v.as_u64().map(|n| n as f64))
        .or_else(|| v.as_str().and_then(|s| s.trim().parse::<f64>().ok()))
        .filter(|n| n.is_finite() && *n >= 0.0)
}

fn parse_usize(v: Option<&Value>) -> Option<usize> {
    let v = v?;
    v.as_u64()
        .map(|n| n as usize)
        .or_else(|| v.as_str().and_then(|s| s.trim().parse::<usize>().ok()))
}

fn best_poster(attrs: &Value) -> Option<String> {
    non_empty_str(attrs.get("big_poster"))
        .or_else(|| non_empty_str(attrs.get("medium_poster")))
        .or_else(|| non_empty_str(attrs.get("small_poster")))
}

fn entry_from_video_obj(obj: &Value, fallback_uploader: Option<&str>) -> Option<PlaylistEntry> {
    if !obj
        .get("type")
        .and_then(|v| v.as_str())
        .is_some_and(|t| t.eq_ignore_ascii_case("video"))
    {
        return None;
    }
    let attrs = obj.get("attributes")?;
    let uid = non_empty_str(attrs.get("uid"))?;
    Some(PlaylistEntry {
        id: Some(uid.clone()),
        url: format!("{API_BASE}/v/{uid}"),
        title: non_empty_str(attrs.get("title")),
        duration: parse_f64(attrs.get("duration")),
        thumbnail: best_poster(attrs),
        uploader: non_empty_str(attrs.get("sender_name"))
            .or_else(|| non_empty_str(attrs.get("username")))
            .or_else(|| fallback_uploader.map(String::from)),
    })
}

pub(crate) fn parse_playlist_json(
    root: &Value,
    playlist_id: &str,
    page_url: &str,
) -> Result<(PlaylistInfo, Option<usize>, Option<String>)> {
    let attrs = root
        .get("data")
        .and_then(|d| d.get("attributes"))
        .ok_or_else(|| VideoError::Other("Aparat playlist not found.".into()))?;

    let title = non_empty_str(attrs.get("title"));
    let uploader = non_empty_str(attrs.get("channel_name"))
        .or_else(|| non_empty_str(attrs.get("username")));
    let cnt = parse_usize(attrs.get("cnt"));
    let link_next = attrs
        .get("list_videos_playlist")
        .and_then(|l| non_empty_str(l.get("link_next")));

    let mut entries = Vec::new();
    let mut seen = HashSet::new();
    if let Some(included) = root.get("included").and_then(|v| v.as_array()) {
        for item in included {
            if let Some(entry) = entry_from_video_obj(item, uploader.as_deref())
                && let Some(uid) = &entry.id
                && seen.insert(uid.clone())
            {
                entries.push(entry);
            }
        }
    }

    let info = PlaylistInfo {
        id: Some(playlist_id.to_string()),
        title,
        uploader,
        webpage_url: Some(page_url.to_string()),
        extractor: Some("aparat:playlist".into()),
        entries,
    };
    Ok((info, cnt, link_next))
}

fn append_playlist_page(
    page_json: &Value,
    entries: &mut Vec<PlaylistEntry>,
    seen: &mut HashSet<String>,
    fallback_uploader: Option<&str>,
) -> usize {
    let Some(items) = page_json.get("data").and_then(|v| v.as_array()) else {
        return 0;
    };
    let mut added = 0;
    for item in items {
        if let Some(entry) = entry_from_video_obj(item, fallback_uploader)
            && let Some(uid) = &entry.id
            && seen.insert(uid.clone())
        {
            entries.push(entry);
            added += 1;
        }
    }
    added
}

/// Parse an Aparat size label like `"1.16 مگابایت"`, `"395 کیلوبایت"`, `"1.2 گیگابایت"` into bytes.
pub(crate) fn parse_size_bytes(raw: &str) -> Option<u64> {
    let s = raw.trim();
    if s.is_empty() {
        return None;
    }
    // Convert Persian/Arabic digits to ASCII if present.
    let ascii: String = s
        .chars()
        .map(|c| match c {
            '۰'..='۹' => char::from_u32('0' as u32 + (c as u32 - '۰' as u32)).unwrap_or(c),
            '٠'..='٩' => char::from_u32('0' as u32 + (c as u32 - '٠' as u32)).unwrap_or(c),
            '٫' => '.',
            _ => c,
        })
        .collect();
    let num_str: String = ascii
        .chars()
        .skip_while(|c| !c.is_ascii_digit() && *c != '.')
        .take_while(|c| c.is_ascii_digit() || *c == '.')
        .collect();
    let n: f64 = num_str.parse().ok()?;
    if !n.is_finite() || n <= 0.0 {
        return None;
    }
    let lower = ascii.to_ascii_lowercase();
    let mult = if lower.contains("گیگابایت") || lower.contains("gb") {
        1024.0 * 1024.0 * 1024.0
    } else if lower.contains("مگابایت") || lower.contains("mb") {
        1024.0 * 1024.0
    } else if lower.contains("کیلوبایت") || lower.contains("kb") {
        1024.0
    } else if lower.contains("بایت") || lower.ends_with('b') {
        1.0
    } else {
        return None;
    };
    Some((n * mult).round() as u64)
}

fn parse_height(profile: &str) -> Option<u32> {
    let digits: String = profile
        .trim()
        .chars()
        .take_while(|c| c.is_ascii_digit())
        .collect();
    digits.parse::<u32>().ok().filter(|&h| h > 0)
}

fn parse_upload_date(raw: Option<&Value>) -> Option<String> {
    let s = non_empty_str(raw)?;
    let date_part = s.split_whitespace().next()?;
    let compact: String = date_part.chars().filter(|c| c.is_ascii_digit()).collect();
    (compact.len() == 8).then_some(compact)
}

pub(crate) fn parse_video_json(
    root: &Value,
    uid: &str,
    page_url: &str,
    prefer_codec: Option<VideoCodec>,
) -> Option<VideoInfo> {
    let attrs = root.get("data")?.get("attributes")?;
    let file_links = attrs.get("file_link_all").and_then(|v| v.as_array())?;

    let mut formats = Vec::new();
    for (idx, item) in file_links.iter().enumerate() {
        let Some(url) = item
            .get("urls")
            .and_then(|u| u.as_array())
            .and_then(|arr| arr.iter().find_map(|v| non_empty_str(Some(v))))
        else {
            continue;
        };
        let profile = non_empty_str(item.get("profile")).unwrap_or_else(|| format!("q{idx}"));
        let height = parse_height(&profile);
        let filesize_approx = non_empty_str(item.get("size")).and_then(|s| parse_size_bytes(&s));
        let protocol = if url.starts_with("http://") {
            "http"
        } else {
            "https"
        };
        formats.push(Format {
            format_id: format!("aparat-{profile}"),
            ext: "mp4".into(),
            kind: FormatKind::Muxed,
            vcodec: Some("avc1".into()),
            acodec: Some("mp4a".into()),
            height,
            filesize_approx,
            protocol: protocol.into(),
            url: Some(url),
            usable: true,
            ..Default::default()
        });
    }

    if formats.is_empty() {
        return None;
    }

    let channel_obj = root
        .get("included")
        .and_then(|v| v.as_array())
        .and_then(|arr| {
            arr.iter().find(|item| {
                item.get("type")
                    .and_then(|t| t.as_str())
                    .is_some_and(|t| t.eq_ignore_ascii_case("channel"))
            })
        })
        .and_then(|c| c.get("attributes"));

    let uploader = channel_obj
        .and_then(|c| non_empty_str(c.get("name")))
        .or_else(|| non_empty_str(attrs.get("sender_name")));
    let uploader_id = channel_obj
        .and_then(|c| non_empty_str(c.get("username")))
        .or_else(|| non_empty_str(attrs.get("username")));

    let id = non_empty_str(attrs.get("uid")).unwrap_or_else(|| uid.to_string());
    let title = non_empty_str(attrs.get("title")).unwrap_or_else(|| id.clone());
    let mut info = VideoInfo {
        id,
        title,
        uploader: uploader.clone(),
        channel: uploader,
        duration: parse_f64(attrs.get("duration")),
        upload_date: parse_upload_date(attrs.get("sdate_rss")),
        description: non_empty_str(attrs.get("description")),
        thumbnail: best_poster(attrs),
        webpage_url: page_url.to_string(),
        extractor: "aparat".into(),
        extractor_key: Some("Aparat".into()),
        uploader_id,
        formats,
        ..Default::default()
    };
    info.choices = choices::compute_choices_preferring(&info, Container::Mp4, prefer_codec);
    Some(info)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::{ChoiceKind, OutputOptions};
    use crate::plan::{self, Plan};
    use serde_json::json;

    #[test]
    fn url_target_detection() {
        assert_eq!(
            target("https://www.aparat.com/v/gxd3k9j", false),
            Some(AparatTarget::Video("gxd3k9j".into()))
        );
        assert_eq!(
            target("https://aparat.com/v/gxd3k9j/some-title", false),
            Some(AparatTarget::Video("gxd3k9j".into()))
        );
        assert_eq!(
            target("https://m.aparat.com/video/video/embed/videohash/abc123/vt/frame", false),
            Some(AparatTarget::Video("abc123".into()))
        );
        assert_eq!(
            target("https://www.aparat.com/playlist/822374", false),
            Some(AparatTarget::Playlist("822374".into()))
        );
        assert_eq!(
            target("https://www.aparat.com/playlist/822374/news", false),
            Some(AparatTarget::Playlist("822374".into()))
        );
        // Video-in-playlist URL respects want_playlist just like YouTube watch?v=&list=
        assert_eq!(
            target("https://www.aparat.com/v/gxd3k9j?playlist=822374", false),
            Some(AparatTarget::Video("gxd3k9j".into()))
        );
        assert_eq!(
            target("https://www.aparat.com/v/gxd3k9j?playlist=822374", true),
            Some(AparatTarget::Playlist("822374".into()))
        );
        assert_eq!(target("https://www.youtube.com/watch?v=abc", false), None);
        assert_eq!(target("https://notaparat.com/v/abc", false), None);
    }

    #[test]
    fn parses_persian_and_ascii_sizes() {
        assert_eq!(parse_size_bytes("395 کیلوبایت"), Some(395 * 1024));
        assert_eq!(
            parse_size_bytes("1.16 مگابایت"),
            Some((1.16 * 1024.0 * 1024.0_f64).round() as u64)
        );
        assert_eq!(
            parse_size_bytes("۲.۵ گیگابایت"),
            Some((2.5 * 1024.0 * 1024.0 * 1024.0_f64).round() as u64)
        );
        assert_eq!(parse_size_bytes("10 MB"), Some(10 * 1024 * 1024));
    }

    #[test]
    fn parses_playlist_and_paginates() {
        let root = json!({
            "data": {
                "type": "playlist",
                "id": "822374",
                "attributes": {
                    "title": "اخبار آپارات",
                    "channel_name": "آپارات",
                    "cnt": 3,
                    "list_videos_playlist": {
                        "link_next": "/api/fa/v1/video/playlist/get_list_video/page/1/playlist_id/822374/priority/2/type_opt/inc"
                    }
                }
            },
            "included": [
                {
                    "type": "Video",
                    "id": "1",
                    "attributes": {
                        "uid": "gxd3k9j",
                        "title": "ویدیو اول",
                        "duration": "13",
                        "small_poster": "https://static.cdn.asset.aparat.com/1.jpg",
                        "sender_name": "آپارات"
                    }
                },
                {
                    "type": "Video",
                    "id": "1-dup",
                    "attributes": {
                        "uid": "gxd3k9j",
                        "title": "ویدیو اول تکراری"
                    }
                },
                {
                    "type": "channel",
                    "id": "716532",
                    "attributes": { "name": "آپارات" }
                }
            ]
        });

        let (mut info, cnt, link_next) =
            parse_playlist_json(&root, "822374", "https://www.aparat.com/playlist/822374").unwrap();
        assert_eq!(info.title.as_deref(), Some("اخبار آپارات"));
        assert_eq!(info.uploader.as_deref(), Some("آپارات"));
        assert_eq!(cnt, Some(3));
        assert_eq!(
            replace_page_segment(link_next.as_deref().unwrap(), 2),
            "/api/fa/v1/video/playlist/get_list_video/page/2/playlist_id/822374/priority/2/type_opt/inc"
        );
        assert_eq!(info.entries.len(), 1);
        assert_eq!(info.entries[0].url, "https://www.aparat.com/v/gxd3k9j");
        assert_eq!(info.entries[0].duration, Some(13.0));

        let page2 = json!({
            "data": [
                {
                    "type": "Video",
                    "attributes": {
                        "uid": "pdf48z7",
                        "title": "ویدیو دوم",
                        "duration": 25
                    }
                }
            ]
        });
        let mut seen: HashSet<String> = info.entries.iter().filter_map(|e| e.id.clone()).collect();
        let added = append_playlist_page(&page2, &mut info.entries, &mut seen, info.uploader.as_deref());
        assert_eq!(added, 1);
        assert_eq!(info.entries.len(), 2);
        assert_eq!(info.entries[1].url, "https://www.aparat.com/v/pdf48z7");
        assert_eq!(info.entries[1].uploader.as_deref(), Some("آپارات"));
    }

    #[test]
    fn parses_single_video_with_accelerated_plan() {
        let root = json!({
            "data": {
                "type": "video",
                "attributes": {
                    "uid": "gxd3k9j",
                    "title": "تست آپارات",
                    "duration": "64",
                    "big_poster": "https://static.cdn.asset.aparat.com/thumb.jpg",
                    "file_link_all": [
                        {
                            "profile": "360p",
                            "size": "590 کیلوبایت",
                            "urls": ["https://caspian17.asset.aparat.com/video-360p.mp4"]
                        },
                        {
                            "profile": "720p",
                            "size": "1.16 مگابایت",
                            "urls": ["https://caspian17.asset.aparat.com/video-720p.mp4"]
                        }
                    ]
                }
            },
            "included": [
                {
                    "type": "channel",
                    "attributes": {
                        "name": "کانال تست",
                        "username": "testchan"
                    }
                }
            ]
        });

        let info =
            parse_video_json(&root, "gxd3k9j", "https://www.aparat.com/v/gxd3k9j", None).unwrap();
        assert_eq!(info.id, "gxd3k9j");
        assert_eq!(info.title, "تست آپارات");
        assert_eq!(info.uploader.as_deref(), Some("کانال تست"));
        assert_eq!(info.uploader_id.as_deref(), Some("testchan"));
        assert_eq!(info.duration, Some(64.0));
        assert_eq!(info.formats.len(), 2);

        let video_choices: Vec<_> = info
            .choices
            .iter()
            .filter(|c| c.kind == ChoiceKind::Video)
            .collect();
        assert_eq!(video_choices.len(), 2);
        assert_eq!(video_choices[0].height, Some(720));
        assert_eq!(video_choices[1].height, Some(360));
        assert!(info.choices.iter().any(|c| c.kind == ChoiceKind::Audio));

        let p = plan::plan(
            &info,
            video_choices[0],
            &OutputOptions::default(),
            &RequestContext::default(),
            None,
            true,
            8,
        );
        match p {
            Plan::Accelerated(acc) => {
                assert_eq!(acc.streams[0].url, "https://caspian17.asset.aparat.com/video-720p.mp4");
            }
            Plan::YtDlp(j) => panic!("expected accelerated plan, got yt-dlp: {}", j.reason),
        }
    }
}
