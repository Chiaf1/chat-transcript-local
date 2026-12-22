# make check: everything that must hold before a commit, locally (hooks) and in CI.
check:
	shellcheck -x scripts/*.sh hooks/*
	@test -z "$$(gofmt -l .)" || { echo "gofmt: files to format:"; gofmt -l .; exit 1; }
	go vet ./...
	go test ./...
	scripts/check-repo.sh
	scripts/test-checks.sh

# What transcribe.sh shows while it works. Not in `check`: it fails until the task in
# COMPITO-percentuale.md is done. Needs tmux, jq and ffmpeg.
check-progress:
	scripts/test-progress.sh

build:
	go build -o bin/merge ./cmd/merge

.PHONY: check check-progress build
