#!/usr/bin/env bash
set -euo pipefail

# CLOUDFLARE_API_KEY lives in the interactive zsh profile. Sourcing a zsh rc
# from bash is fragile (interactive guards / zsh-only syntax abort the script),
# so extract just that one line instead of executing the whole file.
if [[ -z "${CLOUDFLARE_API_KEY:-}" && -r "$HOME/.zshrc" ]]; then
  _cf_line=$(grep -E '^[[:space:]]*(export[[:space:]]+)?CLOUDFLARE_API_KEY=' "$HOME/.zshrc" | tail -1 || true)
  if [[ -n "$_cf_line" ]]; then
    CLOUDFLARE_API_KEY=$(printf '%s' "$_cf_line" | sed -E "s/^[^=]*=//; s/^[\"']//; s/[\"']$//")
    export CLOUDFLARE_API_KEY
  fi
  unset _cf_line
fi

: "${CF_ACCOUNT_ID:=${CLOUDFLARE_ACCOUNT_ID:-}}"
: "${CF_ACCOUNT_EMAIL:=${CLOUDFLARE_EMAIL:-}}"
: "${CF_API_TOKEN:=${CLOUDFLARE_API_TOKEN:-}}"
export CLOUDFLARE_ACCOUNT_ID CLOUDFLARE_API_KEY CLOUDFLARE_EMAIL

# Download, prepare, transcribe, and upload self-hosted media on macOS.
#
# Usage:
#   media-pipeline.sh --url <URL> --slug <slug> --source <youtube|x> \
#     [--transcribe] [--audio] [--kind podcast|talks|piano] [--no-upload] [--cleanup]
#
# Project matrix:
#   podcast ep1  youtube  --audio --transcribe
#   podcast ep2  youtube  --audio --transcribe
#   talk-1       x        --transcribe
#   piano-1      youtube
#   piano-2      x
#   piano-3      x
#
# A scoped API token with Stream:Edit + R2:Edit is safer than a global API key.
# A further LLM cleanup pass for false starts and stutters is run separately by
# the caller; this script only performs deterministic filler-token cleanup.

log() {
  printf '%s\n' "$*" >&2
}

die() {
  log "Error: $*"
  exit 1
}

usage() {
  cat <<'EOF'
Usage: media-pipeline.sh --url <URL|path> --slug <slug> --source <youtube|x|file> [options]

Options:
  --transcribe                 Generate VTT, text, and site transcript files
  --audio                      Generate a 128 kbps MP3 (podcasts only)
  --kind <podcast|talks|piano> R2 key prefix; inferred from known slug prefixes
  --no-upload                  Skip Cloudflare Stream and R2 uploads
  --cleanup                    Delete local media after successful uploads
  -h, --help                   Show this help
EOF
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || die "Required command not found: $1"
}

URL=""
SLUG=""
SOURCE=""
KIND=""
TRANSCRIBE=false
AUDIO=false
NO_UPLOAD=false
CLEANUP=false
SKIP_VIDEO=false

while (($# > 0)); do
  case "$1" in
    --url|--slug|--source|--kind)
      (($# >= 2)) || die "$1 requires a value"
      case "$1" in
        --url) URL=$2 ;;
        --slug) SLUG=$2 ;;
        --source) SOURCE=$2 ;;
        --kind) KIND=$2 ;;
      esac
      shift 2
      ;;
    --transcribe)
      TRANSCRIBE=true
      shift
      ;;
    --audio)
      AUDIO=true
      shift
      ;;
    --no-upload)
      NO_UPLOAD=true
      shift
      ;;
    --cleanup)
      CLEANUP=true
      shift
      ;;
    --skip-video)
      SKIP_VIDEO=true
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      (($# == 0)) || die "Unexpected positional arguments: $*"
      ;;
    -*)
      die "Unknown option: $1 (use --help for usage)"
      ;;
    *)
      die "Unexpected positional argument: $1 (use --help for usage)"
      ;;
  esac
done

[[ -n "$URL" ]] || die "Missing required option: --url"
[[ -n "$SLUG" ]] || die "Missing required option: --slug"
[[ -n "$SOURCE" ]] || die "Missing required option: --source"
[[ "$SOURCE" == "youtube" || "$SOURCE" == "x" || "$SOURCE" == "file" ]] || \
  die "--source must be one of: youtube, x, file"
[[ "$SLUG" != */* && "$SLUG" != "." && "$SLUG" != ".." ]] || \
  die "--slug must be a single safe path component"
[[ "$SLUG" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || \
  die "--slug may contain only letters, numbers, dots, underscores, and hyphens"

if [[ -z "$KIND" ]]; then
  case "$SLUG" in
    podcast*|ep1|ep2) KIND="podcast" ;;
    talk*) KIND="talks" ;;
    piano*) KIND="piano" ;;
    *) die "Cannot infer --kind from slug '$SLUG'; pass --kind podcast, talks, or piano" ;;
  esac
fi
[[ "$KIND" == "podcast" || "$KIND" == "talks" || "$KIND" == "piano" ]] || \
  die "--kind must be one of: podcast, talks, piano"
if [[ "$AUDIO" == true && "$KIND" != "podcast" ]]; then
  die "--audio is supported only with --kind podcast"
fi

[[ "$SOURCE" == "file" ]] || require_command yt-dlp
require_command ffmpeg
require_command ffprobe
[[ "$AUDIO" == false ]] || require_command jq
if [[ "$NO_UPLOAD" == false ]]; then
  require_command curl
  require_command aws

  missing=()
  for name in CF_ACCOUNT_ID R2_BUCKET CDN_BASE R2_ACCESS_KEY_ID R2_SECRET_ACCESS_KEY; do
    [[ -n "${!name:-}" ]] || missing+=("$name")
  done
  if [[ -z "${CF_API_TOKEN:-}" ]]; then
    [[ -n "${CF_ACCOUNT_EMAIL:-}" ]] || missing+=("CF_ACCOUNT_EMAIL")
    [[ -n "${CLOUDFLARE_API_KEY:-}" ]] || missing+=("CLOUDFLARE_API_KEY")
  fi
  if ((${#missing[@]} > 0)); then
    die "Missing upload environment variable(s): ${missing[*]}"
  fi
fi

WORKDIR="./media-work/$SLUG"
TRANSCRIPT_DIR="$WORKDIR/transcripts"
ASSET_TRANSCRIPT_DIR="./assets/transcripts"
mkdir -p "$WORKDIR"

# A local recording (--source file, --url <path>) is its own Stream master,
# unless it passes Stream's 30 GB cap (a 4K export at 60+ Mbps does within the
# hour): then download_master encodes a 20 Mbps master of the same frames.
if [[ "$SOURCE" == "file" ]]; then
  [[ -s "$URL" ]] || die "--source file needs --url to name an existing file: $URL"
  MASTER="$URL"
  (($(wc -c < "$URL") <= 30000000000)) || MASTER="$WORKDIR/$SLUG.master.mp4"
elif [[ "$SOURCE" == "youtube" ]]; then
  MASTER="$WORKDIR/$SLUG.master.mkv"
else
  MASTER="$WORKDIR/$SLUG.master.mp4"
fi
VIDEO="$WORKDIR/$SLUG.1080.mp4"
MP3="$WORKDIR/$SLUG.mp3"
VTT="$TRANSCRIPT_DIR/$SLUG.vtt"
PLAIN_TXT="$TRANSCRIPT_DIR/$SLUG.txt"
CLEAN_TXT="$TRANSCRIPT_DIR/$SLUG.clean.txt"
ASSET_MD="$ASSET_TRANSCRIPT_DIR/$SLUG.md"
STREAM_UID=""
STREAM_UID_FILE="$WORKDIR/.stream-uid"
if [[ -s "$STREAM_UID_FILE" ]]; then
  STREAM_UID=$(<"$STREAM_UID_FILE")
fi

download_master() {
  if [[ "$SKIP_VIDEO" == true ]]; then
    log "[1/6] Skipping Stream master download (--skip-video)"
    return
  fi
  if [[ -s "$MASTER" ]]; then
    log "[1/6] Master exists; skipping: $MASTER"
    return
  fi

  log "[1/6] Downloading Stream master"
  if [[ "$SOURCE" == "file" ]]; then
    ffmpeg -hide_banner -loglevel error -y -i "$URL" -c:v h264_videotoolbox -b:v 20M \
      -c:a copy -movflags +faststart "$MASTER.part.mp4"
    mv "$MASTER.part.mp4" "$MASTER"
  elif [[ "$SOURCE" == "youtube" ]]; then
    yt-dlp -f "bv*[height<=2160]+ba/b" --merge-output-format mkv \
      -o "$MASTER" "$URL"
  else
    # X currently caps downloads at roughly 1080p H.264.
    yt-dlp -f "bv*+ba/b" --merge-output-format mp4 -o "$MASTER" "$URL"
  fi
  [[ -s "$MASTER" ]] || die "Master download did not produce: $MASTER"
}

prepare_1080() {
  if [[ "$SKIP_VIDEO" == true ]]; then
    log "[2/6] Skipping 1080p MP4 (--skip-video)"
    return
  fi
  if [[ -s "$VIDEO" ]]; then
    log "[2/6] 1080p MP4 exists; skipping: $VIDEO"
    return
  fi

  log "[2/6] Preparing 1080p H.264 MP4"
  if [[ "$SOURCE" == "youtube" ]]; then
    yt-dlp -f "bv*[ext=mp4][vcodec^=avc1][height<=1080]+ba[ext=m4a]/b[ext=mp4]" \
      --merge-output-format mp4 -o "$VIDEO" "$URL"
  elif [[ "$SOURCE" == "file" ]]; then
    # Camera/editor exports run 10+ Mbps; the download copy matches YouTube's
    # 1080p weight instead, on the hardware encoder.
    ffmpeg -hide_banner -loglevel error -y -i "$URL" -vf "scale=-2:'min(1080,ih)'" \
      -c:v h264_videotoolbox -b:v 3M -c:a aac -b:a 160k -movflags +faststart "$VIDEO"
  else
    cp -p "$MASTER" "$VIDEO"
  fi
  [[ -s "$VIDEO" ]] || die "1080p stage did not produce: $VIDEO"
}

prepare_audio() {
  [[ "$AUDIO" == true ]] || {
    log "[3/6] Audio not requested; skipping"
    return
  }
  if [[ -s "$MP3" ]]; then
    log "[3/6] MP3 exists; skipping: $MP3"
    return
  fi

  # Listeners hear every episode at Apple's -16 LUFS target, and every app
  # sees the same title, cover, and chapters: two-pass loudnorm (measure,
  # then apply linearly) with ID3v2.3 tags, attached cover art, and CHAP
  # frames built from the source's own chapter list.
  log "[3/6] Encoding loudness-normalized 128 kbps MP3 with tags and chapters"
  local src="$WORKDIR/$SLUG.audio" info="$WORKDIR/$SLUG.audio.info.json"
  local meta="$WORKDIR/$SLUG.ffmeta" cover="$WORKDIR/cover.jpg" m
  # A local file has no yt-dlp metadata: $info is written by hand in the same
  # shape (title, upload_date, chapters[].start_time/end_time/title).
  [[ "$SOURCE" == "file" ]] && src="$URL"
  [[ -s "$src" ]] || yt-dlp -f bestaudio --write-info-json -o "$src" "$URL"
  [[ -s "$info" ]] || die "Missing $info (title, upload_date, chapters)"
  [[ -s "$cover" ]] || curl -fsSL -o "$cover" "${PODCAST_COVER_URL:-https://cdn.maxdesalle.com/podcast/cover.jpg}"

  m=$(ffmpeg -hide_banner -nostats -i "$src" \
        -af loudnorm=I=-16:TP=-1.5:LRA=11:print_format=json -f null - 2>&1 | \
      sed -n '/^{/,/^}/p')
  jq -r '";FFMETADATA1",
    "title=\(.title | gsub(" - "; " — "))",
    "artist=Maxime Desalle", "album_artist=Maxime Desalle", "album=Maxime Desalle",
    "genre=Podcast", "date=\(.upload_date[0:4])",
    (.chapters // [] | .[] |
      "[CHAPTER]", "TIMEBASE=1/1000",
      "START=\(.start_time * 1000 | floor)", "END=\(.end_time * 1000 | floor)",
      "title=\(.title)")' "$info" > "$meta"

  ffmpeg -hide_banner -loglevel error -y -i "$src" -i "$meta" -i "$cover" \
    -map 0:a -map 2:v -map_metadata 1 -map_chapters 1 \
    -af "loudnorm=I=-16:TP=-1.5:LRA=11:linear=true:$(jq -r \
      '"measured_I=\(.input_i):measured_TP=\(.input_tp):measured_LRA=\(.input_lra):measured_thresh=\(.input_thresh):offset=\(.target_offset)"' <<<"$m")" \
    -ar 44100 -c:a libmp3lame -b:a 128k -c:v copy -disposition:v attached_pic \
    -id3v2_version 3 "$MP3"
  [[ -s "$MP3" ]] || die "Audio stage did not produce: $MP3"
}

transcribe_media() {
  [[ "$TRANSCRIBE" == true ]] || {
    log "[4/6] Transcription not requested; skipping"
    return
  }
  local WHISPER_BIN=""
  for b in whisper-cli whisper-cpp; do
    command -v "$b" >/dev/null 2>&1 && { WHISPER_BIN="$b"; break; }
  done
  if [[ -z "$WHISPER_BIN" ]]; then
    log "[4/6] whisper.cpp not found; skipping transcription."
    log "Install it with: brew install whisper-cpp"
    return
  fi
  local MODEL="${WHISPER_MODEL:-$HOME/.cache/whisper-cpp/ggml-large-v3.bin}"
  if [[ ! -s "$MODEL" ]]; then
    log "[4/6] Downloading whisper large-v3 model -> $MODEL (~3 GB, one time)"
    mkdir -p "$(dirname "$MODEL")"
    curl -L --fail -o "$MODEL" \
      "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3.bin" \
      || die "Failed to download whisper model"
  fi

  mkdir -p "$TRANSCRIPT_DIR" "$ASSET_TRANSCRIPT_DIR"
  local input="$VIDEO"
  [[ -s "$MP3" ]] && input="$MP3"

  if [[ -s "$VTT" && -s "$PLAIN_TXT" ]]; then
    log "[4/6] Whisper outputs exist; skipping model run"
  else
    log "[4/6] Transcribing with whisper.cpp large-v3 ($WHISPER_BIN)"
    local wav="$TRANSCRIPT_DIR/$SLUG.16k.wav"
    local prefix="$TRANSCRIPT_DIR/$SLUG.whisper"
    ffmpeg -y -i "$input" -ar 16000 -ac 1 -c:a pcm_s16le "$wav" >/dev/null 2>&1 \
      || die "ffmpeg failed to produce 16 kHz wav from: $input"
    "$WHISPER_BIN" -m "$MODEL" -f "$wav" -l en -mc 0 -otxt -ovtt -of "$prefix" >&2 \
      || die "whisper.cpp transcription failed"
    mv -f "$prefix.vtt" "$VTT"
    mv -f "$prefix.txt" "$PLAIN_TXT"
    rm -f "$wav"
  fi

  if [[ -s "$CLEAN_TXT" ]]; then
    log "[4/6] Clean transcript exists; skipping filler cleanup"
  else
    log "[4/6] Applying deterministic filler cleanup"
    python3 - "$PLAIN_TXT" "$CLEAN_TXT" <<'PY'
import re
import sys
from pathlib import Path

source, destination = map(Path, sys.argv[1:])
text = source.read_text(encoding="utf-8")
text = re.sub(r"(?i)\b(?:um|uh|uhm|hmm|erm|er|ah|mm)\b", "", text)
text = re.sub(r"[ \t]+", " ", text)
text = re.sub(r" *\n *", " ", text)
text = re.sub(r"\s+([,.;:!?])", r"\1", text)
text = re.sub(r"(^|[.!?]\s+)[,;:]+\s*", r"\1", text)
text = re.sub(r"([,;:])(?:\s*[,;:])+", r"\1", text)
text = re.sub(r"\s+", " ", text).strip()
destination.write_text(text + ("\n" if text else ""), encoding="utf-8")
PY
  fi

  if [[ ! -s "$ASSET_MD" ]]; then
    cp "$CLEAN_TXT" "$ASSET_MD"
  else
    log "[4/6] Site Markdown transcript exists; skipping: $ASSET_MD"
  fi
  # The published VTT carries the edited text, so it is derived only after the
  # caller's cleanup pass on $ASSET_MD; whisper's raw VTT stays in $WORKDIR:
  #   scripts/retime-transcript.py "$VTT" "$ASSET_MD" > assets/transcripts/$SLUG.vtt
}

upload_stream() {
  local response auth_args
  if [[ -s "$STREAM_UID_FILE" ]]; then
    STREAM_UID=$(<"$STREAM_UID_FILE")
    log "[5/6] Stream upload already completed; skipping"
    printf 'STREAM_UID=%s\n' "$STREAM_UID"
    return
  fi

  response="$WORKDIR/.stream-response.json"
  auth_args=()
  if [[ -n "${CF_API_TOKEN:-}" ]]; then
    auth_args=(-H "Authorization: Bearer $CF_API_TOKEN")
  else
    auth_args=(-H "X-Auth-Email: $CF_ACCOUNT_EMAIL" -H "X-Auth-Key: $CLOUDFLARE_API_KEY")
  fi

  # tus, not a multipart POST: Stream refuses basic uploads over 200 MB with a
  # 413, and a 4K master of any real length is gigabytes. Chunks are 50 MiB
  # (a multiple of tus's 256 KiB unit), so offsets stay whole MiB for dd.
  # The upload URL and media id persist in $tus, so a dropped connection or a
  # rerun resumes from the server's own Upload-Offset instead of restarting.
  log "[5/6] Uploading master to Cloudflare Stream (tus)"
  local size location offset tries=0 chunk=50 tus="$WORKDIR/.stream-tus"
  size=$(wc -c < "$MASTER" | tr -d " ")
  header() { awk -F': ' -v h="$1" 'tolower($1)==h {gsub(/\r/, "", $2); print $2}' "$response"; }
  if [[ ! -s "$tus" ]]; then
    curl --fail --silent --show-error -X POST -D "$response" -o /dev/null \
      "https://api.cloudflare.com/client/v4/accounts/$CF_ACCOUNT_ID/stream" \
      "${auth_args[@]}" -H "Tus-Resumable: 1.0.0" -H "Upload-Length: $size" \
      -H "Upload-Metadata: name $(printf '%s' "$SLUG" | base64)"
    printf '%s %s\n' "$(header location)" "$(header stream-media-id)" > "$tus"
  fi
  read -r location STREAM_UID < "$tus"
  [[ -n "$location" && -n "$STREAM_UID" ]] || die "Stream tus create returned no Location/stream-media-id"
  offset=-1
  while ((offset < size)); do
    if ((offset < 0)); then
      ((tries++ < 5)) || die "Stream tus upload failed 5 times in a row"
      curl --fail --silent --show-error -I -D "$response" -o /dev/null "$location" \
        "${auth_args[@]}" -H "Tus-Resumable: 1.0.0" || { offset=-1; continue; }
    elif dd if="$MASTER" bs=1048576 skip=$((offset / 1048576)) count=$chunk status=none | \
      curl --fail --silent --show-error -X PATCH -D "$response" -o /dev/null "$location" \
        "${auth_args[@]}" -H "Tus-Resumable: 1.0.0" -H "Upload-Offset: $offset" \
        -H "Content-Type: application/offset+octet-stream" --data-binary @-; then
      tries=0
    else
      log "  chunk at $offset failed; asking the server where to resume"
      offset=-1; continue
    fi
    offset=$(header upload-offset); offset=${offset:--1}
    ((offset < 0)) || log "  $((offset * 100 / size))% ($offset / $size bytes)"
  done
  rm -f "$tus"
  printf '%s\n' "$STREAM_UID" > "$STREAM_UID_FILE"
  rm -f "$response"
  printf 'STREAM_UID=%s\n' "$STREAM_UID"
}

# The S3 API, not wrangler: wrangler refuses objects over 300 MiB, and a 1080p
# episode passes that in half an hour. aws s3 cp switches to multipart itself.
upload_r2_object() {
  local file=$1 key=$2 marker
  marker="$WORKDIR/.r2-${key##*/}.uploaded"
  if [[ -f "$marker" ]]; then
    log "R2 upload already completed; skipping: $key"
    return
  fi
  AWS_ACCESS_KEY_ID=$R2_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY=$R2_SECRET_ACCESS_KEY \
  AWS_DEFAULT_REGION=auto aws s3 cp "$file" "s3://$R2_BUCKET/$key" --only-show-errors \
    --endpoint-url "https://$CF_ACCOUNT_ID.r2.cloudflarestorage.com"
  : > "$marker"
}

verify_size() {
  local file=$1 url=$2 label=$3 local_bytes remote_bytes
  local_bytes=$(wc -c < "$file" | tr -d " ")
  remote_bytes=$({ curl -sI "$url" || true; } | \
    awk -F': ' 'tolower($1)=="content-length" {gsub(/\r/, "", $2); print $2; exit}')
  if [[ -z "$remote_bytes" ]]; then
    log "Warning: $label verification returned no Content-Length: $url"
  elif [[ "$remote_bytes" != "$local_bytes" ]]; then
    log "Warning: $label size differs (local $local_bytes bytes, CDN $remote_bytes bytes)"
  else
    log "$label verified at $local_bytes bytes"
  fi
}

upload_media() {
  if [[ "$NO_UPLOAD" == true ]]; then
    log "[5/6] --no-upload set; skipping Stream and R2 uploads"
    return
  fi

  upload_stream
  upload_r2_object "$VIDEO" "$KIND/$SLUG.mp4"
  verify_size "$VIDEO" "${CDN_BASE%/}/$KIND/$SLUG.mp4" "Video"
  if [[ "$AUDIO" == true ]]; then
    upload_r2_object "$MP3" "$KIND/$SLUG.mp3"
    verify_size "$MP3" "${CDN_BASE%/}/$KIND/$SLUG.mp3" "Audio"
  fi
}

duration_hms() {
  local src="" seconds
  [[ -s "$VIDEO" ]] && src="$VIDEO"
  [[ -z "$src" && -s "$MP3" ]] && src="$MP3"
  [[ -n "$src" ]] || { printf '00:00:00'; return; }
  seconds=$(ffprobe -v error -show_entries format=duration \
    -of default=noprint_wrappers=1:nokey=1 "$src")
  awk -v seconds="$seconds" 'BEGIN {
    total = int(seconds + 0.5)
    printf "%02d:%02d:%02d", int(total / 3600), int((total % 3600) / 60), total % 60
  }'
}

print_backfill() {
  local video_bytes audio_bytes duration cdn_root
  if [[ -s "$VIDEO" ]]; then video_bytes=$(wc -c < "$VIDEO" | tr -d " "); else video_bytes=0; fi
  duration=$(duration_hms)
  cdn_root=${CDN_BASE:-<CDN_BASE>}
  cdn_root=${cdn_root%/}

  printf '\n===== MEDIA BACKFILL BEGIN =====\n'
  printf 'STREAM_UID=%s\n' "$STREAM_UID"
  printf 'VIDEO_URL=%s\n' "$cdn_root/$KIND/$SLUG.mp4"
  printf 'VIDEO_BYTES=%s\n' "$video_bytes"
  if [[ "$AUDIO" == true ]]; then
    audio_bytes=$(wc -c < "$MP3" | tr -d " ")
    printf 'AUDIO_URL=%s\n' "$cdn_root/$KIND/$SLUG.mp3"
    printf 'AUDIO_BYTES=%s\n' "$audio_bytes"
  fi
  if [[ -s "$ASSET_MD" ]]; then
    printf 'TRANSCRIPT_FILE=%s\n' "assets/transcripts/$SLUG.md"
  fi
  printf 'DURATION=%s\n' "$duration"
  printf '===== MEDIA BACKFILL END =====\n'
}

cleanup_media() {
  [[ "$CLEANUP" == true ]] || return 0
  if [[ "$NO_UPLOAD" == true ]]; then
    log "[cleanup] Skipping cleanup because nothing was uploaded (--no-upload)"
    return
  fi

  local video_marker="$WORKDIR/.r2-${SLUG}.mp4.uploaded"
  local audio_marker="$WORKDIR/.r2-${SLUG}.mp3.uploaded"
  if [[ ! -s "$STREAM_UID_FILE" || ! -f "$video_marker" || \
        ( "$AUDIO" == true && ! -f "$audio_marker" ) ]]; then
    log "[cleanup] Skipping cleanup because one or more uploads are incomplete"
    return
  fi

  log "[cleanup] Deleting uploaded local media for: $SLUG"
  [[ "$MASTER" == "$URL" ]] || rm -f "$MASTER"  # never the caller's own recording
  rm -f "$VIDEO" "$MP3"
  while IFS= read -r -d '' wav; do
    rm -f "$wav"
  done < <(find "$WORKDIR" -type f -name '*.wav' -print0)
}

download_master
prepare_1080
prepare_audio
transcribe_media
upload_media
log "[6/6] Media pipeline complete"
print_backfill
cleanup_media
