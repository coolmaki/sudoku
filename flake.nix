{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { nixpkgs, ... }: {
    apps = nixpkgs.lib.genAttrs [ "aarch64-linux" "x86_64-linux" ] (system:
      let pkgs = nixpkgs.legacyPackages.${system};
      in {
        default = {
          type = "app";
          program = toString (pkgs.writeShellScript "run" ''
            exec ${pkgs.zig}/bin/zig build run -- "$@"
          '');
        };
      });
  };
}
