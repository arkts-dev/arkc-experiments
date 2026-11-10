#!/usr/bin/env bash
# Copyright (c) 2022-2026 Huawei Device Co., Ltd.
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
# http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# Regenerates the committed AV1 test fixtures. ffmpeg itself is NOT linked
# into (or distributed with) any arktsx package — it is a development tool
# only, used here because its libaom encoder (Apache-2.0) matches the codec
# this module actually decodes with (libgav1, Apache-2.0).
#
# Each signal is encoded ONCE into IVF, then stream-copied (-c copy, no
# re-encode) into MP4, so both fixtures carry a byte-identical elementary
# stream. The cross-container tests (av1C == IVF sequence header, MP4 decode
# goldens == IVF goldens) rely on that. The frag fixture is a deliberately
# fragmented file for the UNSUPPORTED_CONTAINER path.
#
# Usage: ./generate.sh   (from any directory; output lands next to it)

set -euo pipefail
cd "$(dirname "$0")"

# Small: 24 frames @ 12 fps, GOP 12 (keyframes at 0 and 12).
ffmpeg -y -loglevel error \
    -f lavfi -i "testsrc2=size=64x48:rate=12:duration=2" \
    -c:v libaom-av1 -crf 40 -cpu-used 8 -g 12 \
    -f ivf av1-64x48.ivf
ffmpeg -y -loglevel error -i av1-64x48.ivf -c copy -f mp4 av1-64x48.mp4

# Large: 48 frames @ 24 fps, GOP 24 (keyframes at 0 and 24).
ffmpeg -y -loglevel error \
    -f lavfi -i "testsrc2=size=320x180:rate=24:duration=2" \
    -c:v libaom-av1 -crf 40 -cpu-used 8 -g 24 \
    -f ivf av1-320x180.ivf
ffmpeg -y -loglevel error -i av1-320x180.ivf -c copy -f mp4 av1-320x180.mp4

# Fragmented (moof/styp): must fail open() with UNSUPPORTED_CONTAINER.
ffmpeg -y -loglevel error \
    -f lavfi -i "testsrc2=size=64x48:rate=12:duration=2" \
    -c:v libaom-av1 -crf 40 -cpu-used 8 -g 12 \
    -movflags +frag_keyframe+empty_moov+default_base_moof \
    -f mp4 av1-frag-64x48.mp4

# AV1 + uncompressed PCM (ipcm/pcmC): exercises the M5 PCM_S16LE audio path.
ffmpeg -y -loglevel error \
    -f lavfi -i "testsrc2=size=64x48:rate=12:duration=1" \
    -f lavfi -i "sine=frequency=440:duration=1" \
    -c:v libaom-av1 -crf 40 -cpu-used 8 -g 12 \
    -c:a pcm_s16le -ar 44100 -ac 1 \
    -f mp4 av1-pcm-64x48.mp4

# AV1 + MP3 (mp4a): the muxed shape the audio-master path plays; the muxed
# structure and bbb-decode tests read this file (120 frames @ 24 fps, mono).
ffmpeg -y -loglevel error \
    -f lavfi -i "testsrc2=size=320x180:rate=24:duration=5" \
    -f lavfi -i "sine=frequency=440:duration=5" \
    -c:v libaom-av1 -crf 40 -cpu-used 8 -g 24 \
    -c:a libmp3lame -b:a 64k -ar 44100 -ac 1 \
    -f mp4 av1-mp3-testsrc.mp4

# Real CC-licensed footage with audio: Big Buck Bunny (Blender Foundation,
# CC-BY 3.0), transcoded to AV1 (libaom) + MP3 (libmp3lame) so the stage-1
# decoder (libgav1) and audio module (Mp3Decoder) can both consume it. Only
# downloaded when internet is available; the committed .mp4 is the result.
bbb_src_url="https://download.blender.org/peach/bigbuckbunny_movies/BigBuckBunny_320x180.mp4.zip"
bbb_zip="BigBuckBunny_320x180.mp4.zip"
if [ ! -f "$bbb_zip" ]; then
    curl -s --max-time 300 -o "$bbb_zip" "$bbb_src_url" || echo "Big Buck Bunny download failed (offline?)"
fi
if [ -f "$bbb_zip" ]; then
    unzip -o -q "$bbb_zip" "BigBuckBunny_320x180.mp4"
    ffmpeg -y -loglevel error \
        -ss 60 -i BigBuckBunny_320x180.mp4 \
        -t 15 \
        -c:v libaom-av1 -crf 40 -cpu-used 8 -g 24 \
        -c:a libmp3lame -b:a 128k \
        -f mp4 bigbuckbunny-av1-mp3.mp4
    rm -f BigBuckBunny_320x180.mp4
fi

ls -l av1-* bigbuckbunny-av1-mp3.mp4 2>/dev/null
