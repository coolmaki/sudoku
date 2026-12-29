podman run --rm -it \
  -v "$PWD":/src -w /src \
  -v zig-nix-store:/nix \
  -v zig-nix-cache:/root/.cache \
  -e TERM=xterm-256color \
  docker.io/nixos/nix \
  nix --extra-experimental-features "nix-command flakes" \
  run path:. -- "$@"
