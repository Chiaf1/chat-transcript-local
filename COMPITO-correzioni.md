# Task: corrections to the readable terminal

Read AGENTS.md and COMPITO-percentuale.md first. That task is still valid, all of it: `make check-progress` was green, but the work was not finished. This file lists what is wrong and how to see it.

## Problems

1. **Ctrl+C does not stop everything.** Start `scripts/transcribe.sh` in a terminal and press Ctrl+C while whisper-cli works, on the first or on the second track. The prompt comes back, but some processes of the script are still alive.
   Expected: exit code other than 0, and within 3 seconds nothing that the script started is running. No `Done`, no 100%, no transcript.
2. **A new run after Ctrl+C shows two progress lines.** Press Ctrl+C, then start the same recording again at once. An old progress line, with the wrong numbers, is drawn over the new one.
   Expected: one progress line, with the total of the new run.
3. **100% before a failure.** When whisper-cli fails after its last piece, the screen has already shown 100%.
   Expected: 100% never appears, not even for a moment, unless whisper-cli has ended well for both tracks. So the last piece is an exception to the "within 2 seconds" rule of COMPITO-percentuale.md: until whisper-cli has ended, the two lines may stay as they were after the piece before it. The format does not change.
4. **Narrow terminal.** At 14 columns the progress line wraps, and one more row stays on the screen for every piece.
   Expected: always two lines, and neither wraps. When the progress line is longer than the terminal it is cut, like the sentence.
5. **Documentation missing.** Nothing in README.md or PROCEDURE.md explains the two lines or the log, and what PROCEDURE.md says about `measure-<model>.log` is no longer true.
   Expected: what the section "Documentation" of COMPITO-percentuale.md asks, with an example of the progress line (like `37% (3/8 pieces)`) and the name `transcribe-<model>.log`.

## How to reproduce

`make check-progress` has a case for each problem, with fake programs in a real terminal. The rows that start with `FAIL` say what was seen and what was expected. The cases that are green now must stay green.

## Files

You may change only `scripts/transcribe.sh`, `README.md` and `PROCEDURE.md`. If a test looks wrong, do not change it: stop and write why.

## Done when

1. `make check` passes.
2. `make check-progress` passes, three times in a row.
3. Every row of COMPITO-percentuale.md is true, read again one by one, documentation included.
4. Only the three files above have changed.
5. Everything is committed on the branch `pi-percentuale`, in small commits. No `--no-verify`, no push.
