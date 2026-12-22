{
  description = "Blood, a stupidly fast language for building anything.";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs =
    { self, nixpkgs }:
    let
      inherit (nixpkgs) lib;
      systems = [
        "x86_64-linux"
        "aarch64-darwin"
      ];
      forAllSystems = f: lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAllSystems (pkgs: rec {
        blood = pkgs.callPackage ./tools/nix/package.nix { };
        default = blood;
      });

      overlays.default = final: _prev: {
        blood = final.callPackage ./tools/nix/package.nix { };
      };

      checks = forAllSystems (pkgs: {
        blood = self.packages.${pkgs.stdenv.hostPlatform.system}.blood.tests.smoke;
      });

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShellNoCC {
          packages = [
            self.packages.${pkgs.stdenv.hostPlatform.system}.blood
            self.packages.${pkgs.stdenv.hostPlatform.system}.blood.toolchain
          ];
        };
      });
    };
}
