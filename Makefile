.PHONY: check build

# Un solo comando per tutti i controlli. Lo lancia anche hooks/pre-commit.
check:
	shellcheck scripts/*.sh hooks/pre-commit
	@test -z "$$(gofmt -l .)" || { echo "gofmt: file da formattare:"; gofmt -l .; exit 1; }
	go vet ./...
	go test ./...

build:
	go build -o bin/unisci ./cmd/unisci
