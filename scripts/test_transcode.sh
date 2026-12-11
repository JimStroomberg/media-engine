#!/usr/bin/env bash
set -euo pipefail

QUALITY="auto"
CODEC="auto"
QUALITY_PROFILE="balanced"
PIPELINE_VERSION="2"
POLL_INTERVAL=5
DOWNLOAD_OUTPUT="false"
INPUT_FILE=""
OUTPUT_FILE=""
MEDIA_ENGINE=""
API_KEY="${MEDIA_ENGINE_API_KEY:-}"

usage() {
  cat <<USAGE
Usage: ${0##*/} --input /path/to/video --media-engine https://host [options]

Options:
  --api-key <key>                      Scoped key with assets:write, jobs:write, and jobs:read
  --pipeline-version <1|2>             Transcode pipeline version (default: 2)
  --quality <preset>                   auto, low_360p through uhd_2160p, or audio_only
  --codec <auto|h264|h265>             Preferred codec (default: auto)
  --quality-profile <profile>          compact, balanced, or high (v2 only; default: balanced)
  --poll-interval <seconds>            Polling interval for job status (default: 5)
  --download                           Download the completed transcoded_media artifact
  --output <path>                      Output path used with --download
  -h, --help                           Show this help text

MEDIA_ENGINE_API_KEY may be used instead of --api-key.
USAGE
}

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Error: required command '$1' not found in PATH" >&2
    exit 1
  fi
}

parse_json() {
  local json_path="$1"
  python3 -c '
import json
import sys

value = json.load(sys.stdin)
for part in sys.argv[1].split("."):
    if not isinstance(value, dict):
        sys.exit(0)
    value = value.get(part)
if value is None:
    sys.exit(0)
if isinstance(value, (dict, list)):
    print(json.dumps(value))
else:
    print(value)
' "$json_path"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --input)
      INPUT_FILE=${2:-}
      shift 2
      ;;
    --media-engine)
      MEDIA_ENGINE=${2:-}
      shift 2
      ;;
    --api-key)
      API_KEY=${2:-}
      shift 2
      ;;
    --pipeline-version)
      PIPELINE_VERSION=${2:-}
      shift 2
      ;;
    --quality)
      QUALITY=${2:-}
      shift 2
      ;;
    --codec)
      CODEC=${2:-}
      shift 2
      ;;
    --quality-profile)
      QUALITY_PROFILE=${2:-}
      shift 2
      ;;
    --poll-interval)
      POLL_INTERVAL=${2:-}
      shift 2
      ;;
    --download)
      DOWNLOAD_OUTPUT="true"
      shift
      ;;
    --output)
      OUTPUT_FILE=${2:-}
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage
      exit 1
      ;;
  esac
done

if [[ -z "$INPUT_FILE" || -z "$MEDIA_ENGINE" || -z "$API_KEY" ]]; then
  echo "Error: --input, --media-engine, and an API key are required" >&2
  usage
  exit 1
fi

if [[ ! -f "$INPUT_FILE" ]]; then
  echo "Error: input file '$INPUT_FILE' not found" >&2
  exit 1
fi

if [[ "$PIPELINE_VERSION" != "1" && "$PIPELINE_VERSION" != "2" ]]; then
  echo "Error: --pipeline-version must be 1 or 2" >&2
  exit 1
fi

if [[ ! "$POLL_INTERVAL" =~ ^[0-9]+([.][0-9]+)?$ ]] || [[ "$POLL_INTERVAL" =~ ^0+([.]0+)?$ ]]; then
  echo "Error: --poll-interval must be a positive number" >&2
  exit 1
fi

require_cmd curl
require_cmd python3

MEDIA_ENGINE=${MEDIA_ENGINE%/}
AUTH_HEADER="Authorization: Bearer ${API_KEY}"

asset_response=$(curl -sSf \
  -H "$AUTH_HEADER" \
  -F "file=@${INPUT_FILE}" \
  -F "source_kind=smoke-test" \
  "${MEDIA_ENGINE}/v2/assets")

asset_id=$(parse_json "asset_id" <<<"$asset_response")
if [[ -z "$asset_id" ]]; then
  echo "Error: asset upload did not return an asset_id" >&2
  exit 1
fi

job_payload=$(python3 - "$asset_id" "$PIPELINE_VERSION" "$QUALITY" "$CODEC" "$QUALITY_PROFILE" <<'PY'
import json
import sys

asset_id, version, quality, codec, quality_profile = sys.argv[1:]
options = {"quality": quality, "codec": codec}
if version == "2":
    options["quality_profile"] = quality_profile
print(json.dumps({
    "asset_id": asset_id,
    "pipeline": "transcode",
    "pipeline_version": version,
    "options": options,
    "webhook": False,
}, separators=(",", ":")))
PY
)

job_response=$(curl -sSf \
  -H "$AUTH_HEADER" \
  -H "Content-Type: application/json" \
  -d "$job_payload" \
  "${MEDIA_ENGINE}/v2/jobs")

job_id=$(parse_json "job_id" <<<"$job_response")
job_status=$(parse_json "status" <<<"$job_response")
if [[ -z "$job_id" ]]; then
  echo "Error: job submission did not return a job_id" >&2
  exit 1
fi

printf '[%s] Job %s submitted (pipeline=v%s quality=%s codec=%s profile=%s, status=%s)\n' \
  "$(date '+%Y-%m-%d %H:%M:%S')" "$job_id" "$PIPELINE_VERSION" "$QUALITY" "$CODEC" \
  "$QUALITY_PROFILE" "$job_status"

while [[ "$job_status" == "queued" || "$job_status" == "running" ]]; do
  sleep "$POLL_INTERVAL"
  job_response=$(curl -sSf -H "$AUTH_HEADER" "${MEDIA_ENGINE}/v2/jobs/${job_id}")
  job_status=$(parse_json "status" <<<"$job_response")
  printf '[%s] status=%s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$job_status"
done

if [[ "$job_status" != "completed" ]]; then
  echo "Error: job ended with status '$job_status'" >&2
  echo "Inspect ${MEDIA_ENGINE}/v2/jobs/${job_id}/manifest for stage details." >&2
  exit 1
fi

artifacts_response=$(curl -sSf -H "$AUTH_HEADER" "${MEDIA_ENGINE}/v2/jobs/${job_id}/artifacts")
artifact_values=$(python3 -c '
import json
import sys

artifacts = json.load(sys.stdin)
artifact = next(
    (item for item in artifacts if item.get("artifact_type") == "transcoded_media" and item.get("available")),
    None,
)
if artifact:
    print(artifact.get("download_url") or "")
    print(artifact.get("format") or "media")
' <<<"$artifacts_response")
download_url=$(printf '%s\n' "$artifact_values" | sed -n '1p')
artifact_format=$(printf '%s\n' "$artifact_values" | sed -n '2p')

if [[ -z "$download_url" ]]; then
  echo "Error: completed job did not expose an available transcoded_media artifact" >&2
  exit 1
fi

echo "Job ${job_id} completed successfully."
if [[ "$DOWNLOAD_OUTPUT" == "true" ]]; then
  if [[ -z "$OUTPUT_FILE" ]]; then
    OUTPUT_FILE="${job_id}.${artifact_format:-media}"
  fi
  curl -sSfL "$download_url" -o "$OUTPUT_FILE"
  echo "Download finished: ${OUTPUT_FILE}"
else
  echo "The transcoded_media artifact is available. Re-run with --download to retrieve it."
fi
