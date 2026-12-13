# make check: everything that must hold before a commit, locally (hooks) and in CI.
check:
	shellcheck -x scripts/*.sh hooks/*
	@test -z "$$(gofmt -l .)" || { echo "gofmt: files to format:"; gofmt -l .; exit 1; }
	go vet ./...
	go test ./...
	scripts/check-repo.sh
	scripts/test-checks.sh

build:
	go build -o bin/merge ./cmd/merge

.PHONY: check build
