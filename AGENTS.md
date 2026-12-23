# chat-transcript-local

Records a voice call from any platform (Discord, Meet, Teams, …) on two tracks, your microphone and the audio output, and turns it into a timestamped transcript. Everything is local: PipeWire to record, whisper.cpp to transcribe, a small Go program to merge the tracks.

Are you an agent? Read this file and the README. The maintainer's working method is in the repo `Chiaf1/playbook-agenti`, file `AGENTS.md`. If it is in your session, follow it; this repo does not copy it.

## Repo rules

1. **No audio, transcripts or real names in the repo.** Recordings and transcripts live in `recordings_dir` (default `~/recordings`), outside any repo. `scripts/check-repo.sh` blocks:
   - audio, transcript and log files (a log holds the conversation too);
   - files over 200 kB;
   - absolute home paths;
   - words from the private list `~/.config/chat-transcript-local/forbidden-words.txt`.
2. **Consent comes first.** `scripts/record.sh` does not start without an explicit `y`.
3. **No external services.** Audio and text never leave the PC; no tool with telemetry.
4. **Names and devices are parameters**, never written in the code. The microphone is a physical source chosen in `~/.config/chat-transcript-local/config` (`microphone=<node.name>`), never the default source: a filter such as EasyEffects can expose a virtual source that also carries the audio output. The output is the monitor of the default sink.
5. **Scripts delete only through `safe_rm`** (in `scripts/config.sh`). It accepts only paths under a `mktemp` folder or under a `pieces-*` folder of a recording.

## Verification command

```bash
make check
```

It runs ShellCheck, gofmt, go vet, go test, `scripts/check-repo.sh` and `scripts/test-checks.sh`.

`make check-progress` tests what `transcribe.sh` shows while it works, with fake programs inside tmux. It is separate, so that commits stay fast: run it before pushing a change to `transcribe.sh` or `cmd/merge`.

- **Hooks:** `hooks/pre-commit` runs `make check`, and `hooks/commit-msg` checks the commit message against the private list. Enable them once per clone with `git config core.hooksPath hooks`. If `git config --get core.hooksPath` does not print `hooks`, run `make check` by hand before every commit.
- **CI:** GitHub Actions (`.github/workflows/check.yml`) runs `make check` with `CI=true`, which skips only the private-list check, and then `make check-progress`.

## Success criterion (written on 2026-12-13, before the tests)

On a fake recording of about 5 minutes, in Italian, with two voices:

- the procedure is 2 commands: `scripts/record.sh` and `scripts/transcribe.sh`;
- it runs with the network disconnected;
- transcription time ≤ 0.5 × the audio duration, with the chosen model;
- peak VRAM < 6 GB (6144 MiB) above the desktop;
- 3 sentences out of 3 correct, checked by ear by the maintainer.

It may change only before a test, never after seeing the numbers.

## Correction → check

When the maintainer corrects the same thing twice, propose a check, with its row below: a structure, a type, a lint whose message says what to do, or a test. Plain text only if no check can do it.

| Correction | Check |
|---|---|
| Audio, transcripts or real names do not enter the repo | `scripts/check-repo.sh` (media, names, home-paths) in `make check`, the hooks and CI |
| The microphone track must not contain the audio output | `record.sh` refuses virtual sources, and after 2 s checks the real links with `pw-link -l`. If they are not microphone → me and monitor → others, it stops |
| Scripts must not delete outside their own temporary files | `safe_rm`, and `check-repo.sh rm`, which fails on any `rm` in `scripts/` outside `safe_rm`; cases in `scripts/test-checks.sh` |
