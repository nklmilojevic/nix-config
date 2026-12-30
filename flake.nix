{
  description = "Nikola's flake for system configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    nixpkgs-stable.url = "github:NixOS/nixpkgs/nixpkgs-26.11";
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

    homebrew-llmkube = {
      url = "github:defilantech/homebrew-tap";
      flake = false;
    };

    homebrew-openai-tools = {
      url = "github:openai/homebrew-tools";
      flake = false;
    };

    krewfile = {
      url = "github:brumhard/krewfile";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };

    # sofka, vesnik, and metla compile from source; their own nixpkgs keeps
    # the store paths their CI pushes to Cachix.
    sofka = {
      url = "github:nklmilojevic/sofka";
      inputs.home-manager.follows = "home-manager";
    };

    vesnik.url = "github:nklmilojevic/vesnik";

    # Secure Enclave-backed SSH keys and Git SSH signing (github.com only).
    enklava = {
      url = "github:nklmilojevic/enklava";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
      inputs.home-manager.follows = "home-manager";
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
      inputs.home-manager.follows = "home-manager";
    };

    determinate.url = "https://flakehub.com/f/DeterminateSystems/determinate/3";
  };

  outputs =
    {
      nixpkgs,
      nixpkgs-stable,
      flake-utils,
      home-manager,
      darwin,
      nix-homebrew,
      sofka,
      vesnik,
      determinate,
      ...
    }@inputs:
    let
      localOverlay = import ./pkgs;
      overlays = [
        localOverlay
        (
          _final: prev:
          let
            system = prev.stdenv.hostPlatform.system;
          in
          {
            sofka = sofka.packages.${system}.sofka;
            vesnik = vesnik.packages.${system}.vesnik;
          }
          // nixpkgs.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
            # mtr 0.97 fails to compile on aarch64-darwin in nixpkgs-unstable
            # (ui/curses.c: undeclared identifier 'addwstr').
            inherit (import nixpkgs-stable { inherit system; }) mtr;
          }
        )
      ];
      supportedSystems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];

      overlayUpdateSpecs =
        let
          specPkgs = import nixpkgs {
            system = "aarch64-darwin";
            config.allowUnfree = true;
            overlays = [ localOverlay ];
          };
        in
        nixpkgs.lib.mapAttrs (name: drv: {
          file = "pkgs/${name}.nix";
          inherit (drv) pname version;
          update = drv.passthru.update or null;
        }) (localOverlay specPkgs specPkgs);

      # Import custom library functions
      lib = import ./lib { inherit (nixpkgs) lib; } // {
        inherit overlayUpdateSpecs;
      };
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
        # Local packages defined in ./pkgs, exposed so machines can build them directly.
        packages = nixpkgs.lib.filterAttrs (_name: drv: builtins.elem system (drv.meta.platforms or [ ])) (
          localOverlay pkgs pkgs
        );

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

        checks.update-overlays =
          pkgs.runCommand "update-overlays-test"
            {
              nativeBuildInputs = [ pkgs.python3 ];
            }
            ''
              python3 -m unittest discover -s ${./scripts} -p 'test_*.py'
              touch $out
            '';

        checks.tart-runner =
          pkgs.runCommand "tart-runner-test"
            {
              nativeBuildInputs = [ pkgs.python3 ];
            }
            ''
              python3 -B -m unittest discover -s ${./modules/darwin/programs/tart-runner} -p 'test_*.py'
              touch $out
            '';

        devShells.default = pkgs.mkShell {
          packages = with pkgs; [
            deadnix
            just
            nil
            nixfmt
            python3
            statix
          ];
        };
      }
    )
    // {
      # Expose library functions for external use
      inherit lib;
      overlays.default = localOverlay;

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
                        "openai/homebrew-tools" = inputs.homebrew-openai-tools;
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
              extraSpecialArgs = {
                inherit inputs;
                user = "nkl";
              };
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
