# chat-transcript-local

Record a voice call and get a timestamped transcript, **entirely on your Linux PC**: no bot joins the call, nothing goes to the cloud.

Example output (two lines of the Italian test call, translated here):

```text
[00:01:19] Me: Got it, how often does something go wrong?
[00:01:23] Others: Say one time in five, but when it happens it can take half a day.
```

## What it does, and why

- **Works with any call app** (Discord, Meet, Teams, …). It records two things on your PC: your physical microphone and the PC's audio output. It never talks to the call app.
- **Two separate tracks instead of diarization.** Your voice goes to `me.wav`, everyone else's to `others.wav`. Who is speaking comes from the track, so no speaker-recognition model is needed and it cannot guess wrong between you and the other side.
- **Offline transcription** with [whisper.cpp](https://github.com/ggml-org/whisper.cpp) (Vulkan GPU acceleration) and the Silero VAD. Once the models are downloaded, it needs no network: on 2026-12-13 it was run inside `unshare -rn` (a network namespace with only a loopback interface, where `curl` cannot connect), and the transcript had the same SHA256 as with the network. What the terminal shows was added later and does not use the network.
- **No telemetry, no accounts**, and every tool used is open source.

## Consent

Record only people who have agreed to it. Ask everyone on the call before you start. `record.sh` asks you again, and does not start without an explicit `y`. Recording without consent may also be illegal where you or they live.

## Requirements (tested versions)

Tested on 2026-12-13 with Fedora 45. Other versions may work, but they were not tried.

| What | Tested version | Used for |
|---|---|---|
| PipeWire (`pw-record`, `pw-link`, `pw-dump`, `pactl`) | 1.6.12, WirePlumber 0.5.19 | recording |
| jq | 1.8.2 | reading `pw-dump` |
| ffmpeg | ffmpeg-free 9.0.3 | cutting speech pieces |
| Go | 1.27.5 | the `merge` program |
| whisper.cpp | v1.9.6, built with Vulkan | transcription |
| cmake, glslc, vulkan-headers, vulkan-loader-devel, spirv-headers-devel | 4.3.0, 2026.4, 1.4.363, 1.4.363, 1.5.5 | building whisper.cpp |
| ShellCheck | 0.11.0 | `make check` only |
| GPU | NVIDIA RTX 2080 8 GB, driver 620.85.02 | via Vulkan; no CUDA toolkit |

You also need **headphones**. With speakers, the others' voices would leak into your microphone (an inference, not tested).

## Install

The full procedure, with why and how to verify each step, is in [PROCEDURE.md](PROCEDURE.md). In short:

```bash
# 1. Packages (Fedora)
sudo dnf install cmake glslc vulkan-headers vulkan-loader-devel spirv-headers-devel jq golang ffmpeg-free

# 2. whisper.cpp with Vulkan, kept in its own folder (no make install)
git clone --depth 1 --branch v1.9.6 https://github.com/ggml-org/whisper.cpp.git ~/src/whisper.cpp
cd ~/src/whisper.cpp
cmake -B build -DGGML_VULKAN=1 -DCMAKE_BUILD_TYPE=Release
cmake --build build -j 12 --config Release

# 3. Models (check the SHA256, see PROCEDURE.md)
mkdir -p ~/models/whisper && cd ~/models/whisper
curl -sSLO https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo.bin
curl -sSLO https://huggingface.co/ggml-org/whisper-vad/resolve/main/ggml-silero-v6.2.0.bin

# 4. Configuration
mkdir -p ~/.config/chat-transcript-local
pactl list short sources      # pick your physical microphone (alsa_input…, not a .monitor)
cat > ~/.config/chat-transcript-local/config <<'EOF'
microphone=alsa_input.usb-YOUR_HEADSET.analog-stereo
language=it
recordings_dir=~/recordings
EOF
```

`language` is a whisper language code (`it`, `en`, …, or `auto`); the default is `it`. Paths can be overridden with `WHISPER_CLI`, `WHISPER_MODELS` and `CHAT_TRANSCRIPT_CONFIG`.

## Use: two commands

```bash
# 1. After everyone has agreed: record, Ctrl-C to stop
scripts/record.sh -n Others weekly-call

# 2. Transcribe, offline
scripts/transcribe.sh -n Others ~/recordings/YYYY-MM-DD-HHMM-weekly-call
```

The result is `transcript-large-v3-turbo.md` in the recording's folder, one line per segment: `[hh:mm:ss] Name: text`. `-n` sets the label of the other side, and `-i` sets yours (default `Me`). `record.sh` refuses to write inside a git repo, so recordings cannot end up committed by mistake.

While it works, the terminal shows two lines, redrawn in place:

```text
37% (3/8 pieces)
[01:33:22] Others: Say one time in five, but when it happens it can t…
```

The first is the progress of the two tracks together. The second is the last sentence transcribed, as the transcript will have it: when it was said in the call, who said it, and the text, cut to the terminal width. Your track is transcribed first and then the others', so halfway through the time starts again from the beginning of the call.

Progress reaches 100% only when both tracks are done. If whisper-cli fails or skips a piece there is no 100% and no `Done`, no transcript is written, and the last lines of the log say why. A transcript from an earlier run stays as it was: without `Done`, it is the old one. Ctrl+C, `kill` or closing the terminal stop everything.

When the output is not a terminal (a pipe, `scripts/measure.sh`), only the start messages and `Done` appear. The whole output of whisper-cli, both tracks included, goes to `transcribe-<model>.log` in the recording's folder, and every run starts that file again.

Before quoting a sentence, listen to it again:

```bash
ffplay -nodisp -autoexit -ss 83 -t 10 ~/recordings/YYYY-MM-DD-HHMM-weekly-call/others.wav
```

## Measured numbers

On a fake two-voice call in Italian (275.8 s), with an RTX 2080 and the large-v3-turbo model:

| Measure | Result |
|---|---|
| Transcription time / audio duration | 0.051 (14.0 s) |
| Peak VRAM above the desktop | 1934 MiB |
| Without network (`unshare -rn`) | exit 0, same SHA256 as with the network |
| Sentences checked by ear | 3 out of 3 correct |
| Length of the two tracks | 275.84 s and 275.77 s |

`scripts/measure.sh <dir>` prints the same numbers for your own recording; it needs `nvidia-smi` for the VRAM.

## Limits

- **Word errors.** Each speech piece is transcribed on its own (see below), and this costs some words compared with transcribing the whole track. In the test, "lo so" became "non so" and "all'agente" became "alla gente", while other words got better. Two attempts did not change this: merging the pieces of a turn (each piece already was a whole turn), and passing the last turns to whisper with `--prompt`. So listen again before quoting.
- **Why pieces:** with VAD over the whole track, whisper.cpp glues the speech pieces together, and a segment can start in the preceding silence, during the other person's turn. That made the order of the lines wrong. Pieces fixed the order.
- **Idea for the future (not tested):** the errors may come from how much audio the model hears at a time, not from missing text context. One test would be to transcribe longer windows (several turns of one track) while keeping the piece start times.
- **`others.wav` contains all the PC's audio**, notifications and music included. Silence everything else during the call.
- **Several people on the other side share one track**, and therefore one name.
- **When two people talk at once,** the lines break into fragments, but they stay in order.
- **Timestamps** are the start of the speech segment, to the second.

## EasyEffects and `node.dont-move`

If you use an audio filter such as EasyEffects, do not record its virtual source. On the test PC, EasyEffects exposed `easyeffects_source` as the default source for applications. It also received the end of the *output* chain (a link `ee_soe_output_level -> easyeffects_source`), so a "microphone" recording contained the other person's voice:

| Recorded source, others talking, me silent | Mean | Max |
|---|---|---|
| `easyeffects_source` (virtual) | -19.4 dB | -5.2 dB |
| physical microphone | -67.3 dB | -53.9 dB (silence: -61.2 dB) |

EasyEffects also moved recording streams onto its source, even when they asked for a specific `--target`. So `record.sh`:

1. records the physical microphone named in the config, and refuses virtual sources;
2. sets `node.dont-move=true` on both streams, so no filter can move them;
3. after 2 s reads the real links with `pw-link -l`, and stops if they are not microphone → `me` and output monitor → `others`.

Your filter setup is not touched.

## Checks

Every rule is a command that runs on its own, not a sentence in a document:

- **`make check`** runs:
  - ShellCheck;
  - gofmt, `go vet` and `go test`;
  - `scripts/check-repo.sh`: no absolute home paths, no audio, transcripts or files over 200 kB tracked, no word from a private list of real names, no `rm` in the scripts outside `safe_rm`;
  - `scripts/test-checks.sh`, which plants one violation for each check in a throwaway repo and expects it to fail.
- **Git hooks** (`git config core.hooksPath hooks`): `pre-commit` runs `make check`, and `commit-msg` checks the message against the private list.
- **`make check-progress`** runs `transcribe.sh` with fake programs in a real terminal (tmux): the two lines, failures, Ctrl+C and `kill`. It needs tmux, jq and ffmpeg, and the hooks do not run it.
- **GitHub Actions** runs `make check` and `make check-progress` on every push and pull request, without GPU, models or the private list (the names check is skipped there, as `CI=true`).

The private list lives outside the repo, in `~/.config/chat-transcript-local/forbidden-words.txt`, one word per line. Locally the check fails if the list is missing.

## Test script

`sample/script-it.md` is the invented two-voice dialogue used for the measurements above. It is **in Italian**, because the tool was tested on Italian calls.

## License

MIT, see [LICENSE](LICENSE).
