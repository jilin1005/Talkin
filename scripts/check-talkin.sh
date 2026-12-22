#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
binary=${TALKIN:-$PWD/dist/Talkin.app/Contents/MacOS/talkin}
export TALKIN_HOME=$(mktemp -d)
work=$TALKIN_HOME
cleanup() {
  if [[ -n ${runner:-} ]]; then
    kill -TERM "$runner" 2>/dev/null || true
    wait "$runner" || true
  fi
  rm -rf "$work"
}
trap cleanup EXIT

ffmpeg -loglevel error -f lavfi -i anullsrc=r=16000:cl=mono -t 600 "$work/silence.wav"
ffmpeg -loglevel error -f lavfi -i 'anoisesrc=sample_rate=16000:color=pink:amplitude=0.024:duration=40:seed=7' "$work/noise.wav"
for sample in silence noise; do
  result=$("$binary" transcribe "$work/$sample.wav" --lang ja-JP)
  [[ -z $result ]] || { echo "Unexpected $sample caption: $result"; exit 1; }
done
echo 'PASS: no Japanese captions from silence or pink noise'

for word in Yes No Hi; do
  voice=$("$binary" tts "$word." --lang en-US --voice Wobble --save "$work/$word.caf")
  [[ $voice != *Wobble* ]] || exit 1
  result=$("$binary" transcribe "$work/$word.caf" --lang en-US)
  grep -iq "$word" <<< "$result"
done
echo 'PASS: short answers and voice filtering'

"$binary" tts 'Good morning everyone.' --lang en-US --save "$work/english.caf"
"$binary" tts 'こんにちは、今日はいい天気ですね。' --lang ja-JP --save "$work/japanese.caf"
ffmpeg -loglevel error -i "$work/english.caf" -f lavfi -t 8 -i anullsrc=r=16000:cl=mono -i "$work/japanese.caf" \
  -filter_complex '[0:a][1:a][2:a]concat=n=3:v=0:a=1' "$work/call.wav"
"$binary" run --no-overlay --remote-lang en-US --my-lang zh-CN --no-output --subtitles-only \
  --remote-file "$work/call.wav" --mic-file "$work/noise.wav" &
runner=$!
waitFor() {
  for attempt in {1..40}; do
    if [[ -f $work/status.json ]] && [[ $(plutil -extract "$1" raw -o - "$work/status.json" 2>/dev/null) == "$2" ]]; then return 0; fi
    sleep 0.4
  done
  echo "Timed out waiting for $1=$2"
  return 1
}
waitFor remoteLines 1
session=$(plutil -extract session raw -o - "$work/status.json")
"$binary" switch ja-JP zh-CN
waitFor remoteLanguage ja-JP
waitFor remoteLines 2
"$binary" switch en-GB zh-CN
waitFor remoteLanguage en-GB
[[ $(plutil -extract session raw -o - "$work/status.json") == "$session" ]]
"$binary" stop
wait "$runner"
unset runner
transcript=$("$binary" transcript)
grep -iq 'morning' <<< "$transcript"
grep -q '天気' <<< "$transcript"
echo 'PASS: English → Japanese → English, same session and both captions retained'
