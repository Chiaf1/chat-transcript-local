# Procedure

From preparing the PC to the transcript. For each step: what it does, why, and how to check that it worked. Tested on 2026-12-13 on Fedora 45, PipeWire 1.6.12, RTX 2080 8 GB. Commands that were not tested exactly as written are marked.

## Once: prepare the PC

### 1. Packages

```bash
sudo dnf install cmake glslc vulkan-headers vulkan-loader-devel spirv-headers-devel ShellCheck jq golang ffmpeg-free
```

Not tested as one command: on the test PC Go, jq and ffmpeg were already installed, and `spirv-headers-devel` was installed later, on its own.

- **Why:** cmake, glslc and the Vulkan/SPIR-V headers build whisper.cpp with Vulkan, which uses the GPU without the CUDA toolkit. ffmpeg cuts the speech pieces, Go builds `merge`, and ShellCheck is only for `make check`. Fedora's own `whisper-cpp` package does not fit: it is built for HIP/ROCm only (AMD GPUs) and has no `whisper-cli`.
- **Check:** `rpm -q cmake glslc vulkan-headers vulkan-loader-devel spirv-headers-devel` prints the versions. Without `spirv-headers-devel`, cmake stops with "Could not find … SPIRV-Headers".

### 2. whisper.cpp

```bash
git clone --depth 1 --branch v1.9.6 https://github.com/ggml-org/whisper.cpp.git ~/src/whisper.cpp
cd ~/src/whisper.cpp
cmake -B build -DGGML_VULKAN=1 -DCMAKE_BUILD_TYPE=Release
cmake --build build -j 12 --config Release
```

- **Why:** a fixed tag (v1.9.6, commit 96ec4d98) makes the procedure repeatable. No `make install`: everything stays in `~/src/whisper.cpp` and goes away when you delete that folder.
- **Check:** `ls build/bin/whisper-cli build/bin/whisper-vad-speech-segments`. On the test PC the build took 82 s.

### 3. Models

```bash
mkdir -p ~/models/whisper && cd ~/models/whisper
curl -sSL --fail -O https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo.bin
curl -sSL --fail -O https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.bin
curl -sSL --fail -O https://huggingface.co/ggml-org/whisper-vad/resolve/main/ggml-silero-v6.2.0.bin
```

- **Why:** large-v3-turbo is the model in use. small is optional: it uses less VRAM, but makes more word errors. Silero is the VAD, the model that finds where someone is speaking.
- **Check:** compare the SHA256 with the published one. The Hugging Face API publishes it, in the `lfs.oid` field of `https://huggingface.co/api/models/ggerganov/whisper.cpp/tree/main` (and `…/ggml-org/whisper-vad/tree/main`):

```bash
printf '%s\n' \
 "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69  ggml-large-v3-turbo.bin" \
 "1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b  ggml-small.bin" \
 "2aa269b785eeb53a82983a20501ddf7c1d9c48e33ab63a41391ac6c9f7fb6987  ggml-silero-v6.2.0.bin" | sha256sum -c -
```

These are the values of 2026-12-13. If the files change, read the values again from the API instead of trusting this page.

### 4. Configuration

```bash
pactl list short sources
```

Pick your **physical microphone**: an `alsa_input…` source, not a `.monitor`. Write it in the config file, together with the language and the folder for the recordings:

```bash
mkdir -p ~/.config/chat-transcript-local
cat > ~/.config/chat-transcript-local/config <<'EOF'
microphone=alsa_input.usb-YOUR_HEADSET.analog-stereo
language=it
recordings_dir=~/recordings
EOF
```

- **Why not the default source:** a filter such as EasyEffects exposes a virtual source (`easyeffects_source`), and that source can also carry the audio output. On the test PC the microphone track contained the other person's voice at -19.4 dB on average. From the physical microphone, in the same conditions, it was at -67.3 dB, which is background noise. `record.sh` refuses virtual sources. Details are in the README.
- **`language`** is a whisper language code (`it`, `en`, …, or `auto`); the default is `it`. `transcribe.sh -l` overrides it for one run.
- **Check:** run `scripts/record.sh x` without a `microphone` line. It lists the physical sources and exits.

### 5. The data guard (only if you work on the repo)

```bash
git config core.hooksPath hooks
echo "SomeRealName" >> ~/.config/chat-transcript-local/forbidden-words.txt
```

- **Why:** the hooks block a commit that contains audio, transcripts, files over 200 kB, or a word from the private list, in the files or in the message. The list stays outside the repo, so the names never reach GitHub. Locally, the check fails if the list is missing.
- **Check:** `git config --get core.hooksPath` prints `hooks`, and `make check` passes.

## Every call

### 1. Consent

Before recording, ask everyone on the call whether they agree. `record.sh` asks you again and does not start without a `y`.

### 2. Record

```bash
scripts/record.sh -n Others meeting
```

- `-n` is the name of the other side, used only for the transcript labels; `meeting` goes into the folder name.
- Wear headphones. With speakers, the others' voices would leak into the microphone.
- **What it does:** creates `YYYY-MM-DD-HHMM-meeting/` under `recordings_dir`, and refuses if that folder is inside a git repo. Then it records two tracks at 16 kHz mono: `me.wav` from the physical microphone and `others.wav` from the monitor of the default output. Both streams have `node.dont-move=true`, so EasyEffects cannot move them.
- **Check:** after 2 s the script reads the real links with `pw-link -l` and prints them. If they are not "microphone → me" and "output monitor → others", it stops by itself.
- Stop with Ctrl-C. `info.txt` keeps start, end, consent and devices.

### 3. Transcribe

```bash
scripts/transcribe.sh -n Others ~/recordings/YYYY-MM-DD-HHMM-meeting
```

- **What it does:** for each track, the VAD finds the speech pieces (minimum pause 1 s), ffmpeg cuts them and whisper-cli transcribes them one at a time. Then `merge` puts the pieces of the two tracks in time order.
- **Why one piece at a time:** with VAD over the whole track, whisper.cpp glues the pieces together, and a segment can start in the preceding silence, during the other person's turn. This made the order of the lines wrong.
- **Result:** `transcript-large-v3-turbo.md`, with lines `[hh:mm:ss] Name: text`.
- **While it works:** in a terminal, two lines redrawn in place: the progress of both tracks together, like `37% (3/8 pieces)`, and the last sentence as the transcript will have it, like `[01:33:22] Others: Say one time in five`, cut to the terminal width. The microphone track comes first, then the other one, so halfway through the time starts again from the beginning. The whole output of whisper-cli, both tracks, goes to `transcribe-<model>.log` in the recording's folder, and every run starts that file again. When the output is not a terminal, only the start messages and `Done` appear.
- **No network:** none is needed. On 2026-12-13 it was run inside `unshare -rn` (only a loopback interface; `curl` cannot connect) with the same SHA256 as with the network, and an earlier version with `nmcli networking off`. The two lines in the terminal were added later: they were tested without network only with fake programs.
- **Check:** before quoting a sentence, listen to it again:
  `ffplay -nodisp -autoexit -ss <seconds> -t 10 <folder>/others.wav` (or `me.wav`).

### 4. Measure (optional)

```bash
scripts/measure.sh ~/recordings/YYYY-MM-DD-HHMM-meeting large-v3-turbo
```

It prints the audio duration, the transcription time, their ratio and the peak VRAM above the baseline. The VRAM comes from `nvidia-smi`, so this works only on NVIDIA GPUs. `measure-<model>.log` holds only what `transcribe.sh` prints when its output is not a terminal: the start messages and `Done` or, if it fails, the error and the last lines of the whisper-cli log, which can hold sentences of the call. The whole output of whisper-cli is in `transcribe-<model>.log`, in the recording's folder.

## Numbers from the test (2026-12-13, fake call of 275.8 s)

| Version | Time | Time / duration | VRAM above the desktop |
|---|---|---|---|
| large-v3-turbo, piece by piece (in use) | 14.0 s | 0.051 | 1934 MiB |
| large-v3-turbo, whole track (wrong line order) | 7.9–9.2 s | 0.029–0.033 | 1900–1908 MiB |
| small, whole track | 8.0–8.9 s | 0.029–0.032 | 841 MiB |

The success criterion, written before the tests (see [AGENTS.md](AGENTS.md)), asked for time/duration ≤ 0.5 and VRAM < 6144 MiB.

## Limits

They are listed in the README, under "Limits".
