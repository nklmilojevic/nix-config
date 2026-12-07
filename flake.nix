{
  description = "Nikola's flake for system configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    nixpkgs-stable.url = "github:NixOS/nixpkgs/nixos-26.05";
    flake-utils = {
      url = "github:numtide/flake-utils";
      inputs.systems.follows = "systems";
    };

    # Not used directly. Declared so every input below can `follows` them,
    # which collapses the duplicate transitive copies in flake.lock.
    systems.url = "github:nix-systems/default";
    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    catppuccin = {
      url = "github:catppuccin/nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixvim = {
      url = "github:nix-community/nixvim";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
      inputs.systems.follows = "systems";
    };

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    darwin = {
      url = "github:nix-darwin/nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-homebrew = {
      url = "github:zhaofengli/nix-homebrew";
    };

    homebrew-freespin = {
      url = "github:nklmilojevic/homebrew-freespin";
      flake = false;
    };

    homebrew-katamaran = {
      url = "github:nklmilojevic/homebrew-katamaran";
      flake = false;
    };

    homebrew-omlx = {
      url = "github:jundot/omlx";
      flake = false;
    };

    homebrew-llmkube = {
      url = "github:defilantech/homebrew-tap";
      flake = false;
    };

    krewfile = {
      url = "github:brumhard/krewfile";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };

    claude-code-overlay = {
      url = "github:nklmilojevic/claude-code-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };

    codex-cli-nix = {
      url = "github:nklmilojevic/codex-cli-nix";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };

    antigravity-cli-nix = {
      url = "github:nklmilojevic/antigravity-cli-nix";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };

    talosctl = {
      url = "github:nklmilojevic/talosctl-flake";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };

    mailersend-cli = {
      url = "github:mailersend/mailersend-cli";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };

    mailerlite-cli = {
      url = "github:mailerlite/mailerlite-cli";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };

    atuin-nix = {
      url = "github:nklmilojevic/atuin-nix";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };

    # sofka and pi compile from source; their own nixpkgs keeps the store paths
    # their CI pushes to Cachix. The other personal flakes only fetch prebuilt
    # binaries, so they follow ours.
    sofka = {
      url = "github:nklmilojevic/sofka";
      inputs.home-manager.follows = "home-manager";
    };

    vesnik = {
      url = "github:nklmilojevic/vesnik";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    omp = {
      url = "github:nklmilojevic/omp-flake";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };

    pi = {
      url = "github:nklmilojevic/pi-flake";
      inputs.flake-parts.follows = "flake-parts";
    };

    # Secure Enclave-backed SSH keys and Git SSH signing (github.com only).
    enklava = {
      url = "github:nklmilojevic/enklava";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
      inputs.home-manager.follows = "home-manager";
    };

    varlock = {
      url = "github:nklmilojevic/varlock-flake";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };

    # App Store Connect CLI (asccli.sh) from its release binaries.
    asc = {
      url = "github:nklmilojevic/asc-flake";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };

    thurm = {
      url = "github:nklmilojevic/thurm";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sefko = {
      url = "github:nklmilojevic/sefko";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    # Finds finished git worktrees across ~/dev and removes them.
    metla = {
      url = "github:nklmilojevic/metla";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    determinate.url = "https://flakehub.com/f/DeterminateSystems/determinate/3";
  };

  outputs =
    {
      nixpkgs,
      flake-utils,
      home-manager,
      darwin,
      nix-homebrew,
      claude-code-overlay,
      codex-cli-nix,
      antigravity-cli-nix,
      talosctl,
      mailersend-cli,
      mailerlite-cli,
      atuin-nix,
      sofka,
      vesnik,
      omp,
      pi,
      varlock,
      nixpkgs-stable,
      determinate,
      ...
    }@inputs:
    let
      overlays = [
        (
          final: prev:
          let
            system = final.stdenv.hostPlatform.system;
            stable = import nixpkgs-stable { inherit system; };
          in
          {
            # nixpkgs lags behind bun releases; bump to the official prebuilt
            # binary. Drop this once nixpkgs-unstable reaches the same version.
            bun = prev.bun.overrideAttrs (
              let
                version = "1.4.0";
                sources = {
                  aarch64-darwin = {
                    url = "https://github.com/oven-sh/bun/releases/download/bun-v${version}/bun-darwin-aarch64.zip";
                    hash = "sha256-xmnpf2Fk4cluBwF0jbmN+ndJKQjL2DlMdVcTSnNd44E=";
                  };
                  aarch64-linux = {
                    url = "https://github.com/oven-sh/bun/releases/download/bun-v${version}/bun-linux-aarch64.zip";
                    hash = "sha256-SxozLuhhmD65O8/m93D/+U4+MbLDiL2uo8jtNeWO7Q4=";
                  };
                  x86_64-linux = {
                    url = "https://github.com/oven-sh/bun/releases/download/bun-v${version}/bun-linux-x64-baseline.zip";
                    hash = "sha256-GE+0WV8NQBohfPfHjBvEMLqDMU2reouUgFurv3+nCX8=";
                  };
                };
              in
              {
                inherit version;
                src = final.fetchurl sources.${system};
              }
            );
            # tmux 3.7 configure aborts on darwin unless jemalloc is explicitly
            # chosen; pinned nixpkgs passes neither flag. Drop once nixpkgs
            # handles it upstream.
            tmux = prev.tmux.overrideAttrs (old: {
              configureFlags = (old.configureFlags or [ ]) ++ [ "--disable-jemalloc" ];
            });
            claude-code = claude-code-overlay.packages.${system}.default;
            talosctl = talosctl.packages.${system}.talosctl;
            sofka = sofka.packages.${system}.sofka;
            vesnik = vesnik.packages.${system}.vesnik;
            omp = omp.packages.${system}.omp;
            pi = pi.packages.${system}.pi;
            varlock = varlock.packages.${system}.varlock;
            codex = codex-cli-nix.packages.${system}.default;
            antigravity-cli = antigravity-cli-nix.packages.${system}.default;
            mailersend = mailersend-cli.packages.${system}.default;
            mailerlite = mailerlite-cli.packages.${system}.default;
            atuin = atuin-nix.packages.${system}.default;
            # Vikunja's agent CLI; keep the version in step with the Vikunja server.
            veans = final.callPackage ./pkgs/veans.nix { };
            # Copy-on-write Git worktrees for coding agents.
            git-twig = final.callPackage ./pkgs/git-twig.nix { };
            # Terminal reader for PDFs, Markdown, diffs, PRs and agent plans.
            leaf = final.callPackage ./pkgs/leaf.nix { };
            # Slim iOS simulators by disabling unneeded background daemons.
            simslim = final.callPackage ./pkgs/simslim.nix { };
            # Headless iOS simulator control, streaming, and input injection.
            baguette = final.callPackage ./pkgs/baguette.nix { };
            # redis 8.10.3 dropped the hardcoded CLT SDK path from its module
            # Makefiles, so nixpkgs' darwin postPatch --replace-fail aborts.
            # Drop once nixpkgs-unstable fixes the redis derivation.
            inherit (stable)
              direnv
              pwgen
              rclone
              redis
              ;
          }
        )
      ];
      supportedSystems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];

      # Import custom library functions
      lib = import ./lib { inherit (nixpkgs) lib; };
    in
    flake-utils.lib.eachSystem supportedSystems (
      system:
      let
        pkgs = import nixpkgs {
          inherit system overlays;
          config.allowUnfree = true;
        };
      in
      {
        # Derivations this repo patches or pins itself, exposed so CI can build
        # and push them to Cachix and so other machines can build them directly.
        packages = {
          inherit (pkgs) bun k9s tmux;
        };

        formatter = pkgs.nixfmt-tree;

        checks.lint =
          pkgs.runCommand "nix-config-lint"
            {
              nativeBuildInputs = with pkgs; [
                deadnix
                nixfmt
                statix
              ];
            }
            ''
              cd ${./.}
              find . -name '*.nix' -exec nixfmt --check {} +
              statix check .
              deadnix --fail .
              touch $out
            '';

        checks.fish-prompt =
          pkgs.runCommand "fish-prompt-test"
            {
              nativeBuildInputs = with pkgs; [
                fish
                git
                python3
              ];
            }
            ''
              fish ${./modules/shared/programs/fish-prompt}/test.fish
              touch $out
            '';

        devShells.default = pkgs.mkShell {
          packages = with pkgs; [
            deadnix
            just
            nil
            nixfmt
            statix
          ];
        };
      }
    )
    // {
      # Expose library functions for external use
      inherit lib;

      darwinConfigurations =
        let
          mkDarwin =
            {
              hostName,
              isRemote ? false,
            }:
            darwin.lib.darwinSystem {
              modules = [
                { nixpkgs.overlays = overlays; }
                home-manager.darwinModules.home-manager
                determinate.darwinModules.default
                ./hosts/darwin
                nix-homebrew.darwinModules.nix-homebrew
                (
                  { lib, user, ... }:
                  {
                    nix-homebrew = {
                      enable = true;
                      inherit user;
                      taps = {
                        "nklmilojevic/homebrew-freespin" = inputs.homebrew-freespin;
                        "nklmilojevic/homebrew-katamaran" = inputs.homebrew-katamaran;
                        "defilantech/homebrew-tap" = inputs.homebrew-llmkube;
                      }
                      // lib.optionalAttrs isRemote {
                        "jundot/homebrew-omlx" = inputs.homebrew-omlx;
                      };
                      mutableTaps = true;
                    };
                  }
                )
              ];
              specialArgs = {
                inherit inputs hostName isRemote;
                user = "nkl";
              };
            };
        in
        {
          daedalus = mkDarwin { hostName = "daedalus"; };
          knossos = mkDarwin {
            hostName = "knossos";
            isRemote = true;
          };
        };

      homeConfigurations =
        let
          mkLinuxHome =
            system:
            home-manager.lib.homeManagerConfiguration {
              pkgs = import nixpkgs {
                inherit system overlays;
                config.allowUnfree = true;
              };
              modules = [
                ./hosts/linux
              ];
              extraSpecialArgs = { inherit inputs; };
            };
        in
        {
          # x86_64 Linux
          linux = mkLinuxHome "x86_64-linux";
          server = mkLinuxHome "x86_64-linux";
          # aarch64 Linux
          "linux-aarch64" = mkLinuxHome "aarch64-linux";
          "server-aarch64" = mkLinuxHome "aarch64-linux";
        };
    };
}
