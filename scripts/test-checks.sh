#!/usr/bin/env bash
# Tests check-repo.sh and safe_rm: each check must pass on clean files and fail on a
# planted violation, in a throwaway git repo. Run by `make check`; needs no network and
# no private list. The dangerous safe_rm cases (/, the home) run only in dry-run mode.
set -euo pipefail

src="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=scripts/config.sh
. "$src/scripts/config.sh"
# In a hook git sets GIT_INDEX_FILE (and others) for the repo being committed: they must not
# reach the throwaway repos, or `git commit -a` fails with "invalid object".
# shellcheck disable=SC2046 # one variable name per word, on purpose
unset $(git rev-parse --local-env-vars)
tmp=$(mktemp -d)
trap 'safe_rm "$tmp"' EXIT
failures=0

# A fresh repo with only the checks and a clean file in the index.
fresh() {
	[ ! -e "$tmp/repo" ] || safe_rm "$tmp/repo"
	mkdir -p "$tmp/repo/scripts"
	cp "$src/scripts/check-repo.sh" "$src/scripts/config.sh" "$src/scripts/home-paths-allowed.txt" "$tmp/repo/scripts/"
	echo "Recordings go to ~/recordings, models to ~/models/whisper." >"$tmp/repo/README.md"
	git -C "$tmp/repo" init -q
	git -C "$tmp/repo" add -A
}

# report PASS|FAIL description status output: compares the result with the expectation.
report() {
	local want="$1" what="$2" status="$3" out="$4"
	if { [ "$want" = PASS ] && [ "$status" -eq 0 ]; } || { [ "$want" = FAIL ] && [ "$status" -ne 0 ]; }; then
		echo "ok   $what (exit $status)"
	else
		echo "FAIL $what: expected $want, got exit $status"
		failures=$((failures + 1))
	fi
	while IFS= read -r line; do printf '       %s\n' "$line"; done <<<"$out"
}

# expect PASS|FAIL description check-args...: runs check-repo.sh in the throwaway repo,
# as on a PC (CI unset), with the test's private list.
expect() {
	local want="$1" what="$2" out status=0
	shift 2
	out=$(cd "$tmp/repo" && env -u CI FORBIDDEN_WORDS="$tmp/words.txt" scripts/check-repo.sh "$@" 2>&1) || status=$?
	report "$want" "$what" "$status" "$out"
}

# expect_rm PASS|FAIL description path...: safe_rm in dry-run mode, nothing is deleted.
expect_rm() {
	local want="$1" what="$2" out status=0
	shift 2
	out=$(SAFE_RM_DRY_RUN=1 safe_rm "$@" 2>&1) || status=$?
	report "$want" "$what" "$status" "$out"
}

home="/ho""me" # split so this file does not trip the home-paths check itself
tilde="~"
remove="r""m"  # same for the deletion check
printf 'Zorro\n# comment\n' >"$tmp/words.txt"

echo "== check-repo.sh"
fresh
expect PASS "clean repo, all checks" all

fresh
echo "cd $home/someone/project" >"$tmp/repo/notes.md"
git -C "$tmp/repo" add notes.md
expect FAIL "absolute home path" home-paths

fresh
echo "see $tilde/Documents/secret.txt" >"$tmp/repo/notes.md"
git -C "$tmp/repo" add notes.md
expect FAIL "undeclared ~/ path" home-paths

fresh
head -c 1000 /dev/zero >"$tmp/repo/call.wav"
git -C "$tmp/repo" add -f call.wav
expect FAIL "audio file tracked" media

fresh
echo "[00:00:01] Me: hello" >"$tmp/repo/transcript-large-v3-turbo.md"
git -C "$tmp/repo" add -f transcript-large-v3-turbo.md
expect FAIL "transcript tracked" media

fresh
echo "[00:00:00.000 --> 00:00:02.000]   hello" >"$tmp/repo/transcribe-small.log"
git -C "$tmp/repo" add -f transcribe-small.log
expect FAIL "log with the conversation tracked" media

fresh
head -c 300000 /dev/zero >"$tmp/repo/big.bin"
git -C "$tmp/repo" add big.bin
expect FAIL "file over 200 kB" media

fresh
# shellcheck disable=SC2016 # $1 and $x must stay literal in the planted script
printf '#!/usr/bin/env bash\n%s -rf "$1"\n' "$remove" >"$tmp/repo/scripts/clean.sh"
git -C "$tmp/repo" add scripts/clean.sh
expect FAIL "$remove outside safe_rm in a script" "$remove"

fresh
# shellcheck disable=SC2016 # $1 and $x must stay literal in the planted script
printf '#!/usr/bin/env bash\ntrap '"'"'%s -f "$x"'"'"' EXIT\n' "$remove" >"$tmp/repo/scripts/clean.sh"
git -C "$tmp/repo" add scripts/clean.sh
expect FAIL "$remove hidden in a trap string" "$remove"

fresh
echo "Call with zorro on Monday" >"$tmp/repo/notes.md"
git -C "$tmp/repo" add notes.md
expect FAIL "private name in content" names

fresh
echo "notes" >"$tmp/repo/zorro-call.md"
git -C "$tmp/repo" add zorro-call.md
expect FAIL "private name in a file name" names

fresh
echo "Discovery with Zorro" >"$tmp/msg"
expect FAIL "private name in the commit message" message "$tmp/msg"

fresh
mv "$tmp/words.txt" "$tmp/words.off"
expect FAIL "no private list on a PC: names fails" names
status=0
out=$(cd "$tmp/repo" && CI=true FORBIDDEN_WORDS="$tmp/words.txt" scripts/check-repo.sh names 2>&1) || status=$?
report PASS "no private list with CI=true: names skipped" "$status" "$out"
mv "$tmp/words.off" "$tmp/words.txt"

echo "== safe_rm (dry run: nothing is deleted)"
expect_rm FAIL "empty path" ""
expect_rm FAIL "the root /" /
expect_rm FAIL "the home directory" "$HOME"
expect_rm FAIL "a file outside the temporary folder" "$src/README.md"
expect_rm FAIL ".. escaping the temporary folder" "$tmp/../not-mine"
expect_rm FAIL "one bad path among good ones" "$tmp/a" "$src/README.md"
expect_rm PASS "a file inside the mktemp folder" "$tmp/a"

echo "== safe_rm (real deletion, only of files made here)"
echo x >"$tmp/a"
status=0
out=$(safe_rm "$tmp/a" 2>&1) || status=$?
[ ! -e "$tmp/a" ] || status=99
report PASS "deletes a file in the mktemp folder" "$status" "$out"

# A fake recording outside the temporary root: only the pieces-* rule can allow it.
mkdir -p "$tmp/rec/pieces-small/me" "$tmp/tmproot"
touch "$tmp/rec/me.wav" "$tmp/rec/others.wav" "$tmp/rec/pieces-small/me/1.wav"
status=0
out=$(TMPDIR="$tmp/tmproot" safe_rm "$tmp/rec/pieces-small" 2>&1) || status=$?
[ ! -e "$tmp/rec/pieces-small" ] || status=99
report PASS "deletes a recording's pieces-* folder" "$status" "$out"
status=0
out=$(TMPDIR="$tmp/tmproot" SAFE_RM_DRY_RUN=1 safe_rm "$tmp/rec/me.wav" 2>&1) || status=$?
report FAIL "refuses the recording itself (me.wav)" "$status" "$out"

if [ "$failures" -ne 0 ]; then
	echo "test-checks: $failures case(s) wrong"
	exit 1
fi
echo "test-checks: all cases as expected"
