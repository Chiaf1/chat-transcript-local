# Task: a readable terminal while transcribing

Read AGENTS.md first. Then change `scripts/transcribe.sh`.

**Why:** today every sentence scrolls by, and nobody can tell how far the transcription is.

## Behavior

1. **When stdout is a terminal:** two lines, redrawn in place.

   ```text
   37% (3/8 pieces)
   Got it, how often does something go wro
   ```

   - Top line: overall progress. It counts the finished pieces of `me` and `others` together, in exactly this format. The percentage is rounded down.
   - Bottom line: the last transcribed sentence, without its timestamp, cut to the terminal width so that it never wraps. A cut sentence must not break an accented letter. It is text, not a format: `%` and `\` appear as they are.
   - Both lines are up to date within 2 seconds of a piece being finished, while whisper-cli is still running.
   - A piece can have several sentences, or none. A piece with none still counts as finished.
   - Progress never goes back, and ends at 100%. At the end the two lines stay, followed by `Done: …`.
   - It also works when the cursor is already at the bottom of the screen, and with any terminal width.
   - Nothing else that whisper-cli prints reaches the terminal.
2. **When stdout is not a terminal** (pipe, file, `scripts/measure.sh`): no control codes (no escape sequences, no `\r`) and no sentences. Only simple messages at the start and at the end. The last line stays `Done: <transcript path>`.
3. **Log:** the whole output of whisper-cli, stderr included, for both tracks, goes to `transcribe-<model>.log` in the recording's folder. Every run starts the file again.
4. **If whisper-cli fails:** the script exits with a code other than 0 and shows the last lines of the log, each on its own line. No 100%, no `Done`, no transcript. A failure of the VAD must still stop the script, as today.
5. **`transcript-<model>.md` stays the same, byte for byte.** whisper-cli still runs once per track, `me` first, with the same arguments. If one track or both have no speech, the script still ends with 0.
6. No remaining time, no new options, no new dependencies, no network. When the script ends, nothing it started keeps running.

Useful fact: whisper-cli writes `<piece>.wav.json` next to a piece as soon as that piece is finished, before it starts the next one.

## Documentation

README.md or PROCEDURE.md explains the two lines and the log. PROCEDURE.md also says what is in `measure-<model>.log`: correct it if it is no longer true.

## Files

You may change only `scripts/transcribe.sh`, `README.md` and `PROCEDURE.md`. If a test looks wrong, do not change it: stop and write why.

## Done when

1. `make check` passes.
2. `make check-progress` passes. It runs the script with a fake whisper-cli and a fake VAD, inside a real terminal (tmux). It fails until the task is done, so it is not part of `make check`.
3. Only the three files above have changed.
4. Everything is committed on the branch `percentuale`, in small commits. No `--no-verify`, no push.
