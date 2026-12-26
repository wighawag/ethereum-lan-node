{
  description = "An ethereum LAN node: a dev chain, an explorer, a faucet, a Wi-Fi hotspot and browser games, on one NixOS box that works with no internet";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
  };

  outputs = {
    self,
    nixpkgs,
  }: let
    system = "x86_64-linux";
    pkgs = nixpkgs.legacyPackages.${system};
    lib = nixpkgs.lib;
  in {
    # The whole box as one module. Everything is under
    # `services.ethereumLanNode` and off until `enable = true`.
    nixosModules.default = import ./nix/module.nix;
    nixosModules.ethereumLanNode = self.nixosModules.default;

    # A game from wighawag's template tree (jolly-roger and everything built on
    # it), packaged for the box: `lan = ethereum-lan-node.lib.mkRockethGame pkgs
    # {src = self; rev = ...;};` in the game's own flake, which reads the game's
    # pnpm hash from its nix/pnpm-deps.hash and its other values from the
    # `"lan"` field of its package.json. Takes the game's `pkgs`, so it builds
    # with the game's nixpkgs (which the pnpm hash depends on). See
    # nix/rocketh-game/default.nix for the arguments and what the repo must
    # carry, and "A game from the template tree" in README.md.
    #
    # `solc` defaults to null HERE, not only in the function: callPackage fills
    # any argument nixpkgs has an attribute for, and nixpkgs has a native `solc`
    # (not the {version, hash} `solc` describes), so an unset one would get that.
    #
    # `genesisHash` is the box's block 0, computed by this flake's geth (the
    # game's nixpkgs' when its input follows it, as the README's does). The
    # hash is the genesis', not geth's: 1.17.3 and 1.17.8 give the same one,
    # and the deploy command checks it against the box's chain anyway.
    lib.mkRockethGame = pkgs: args:
      pkgs.callPackage ./nix/rocketh-game ({
          solc = null;
          genesisHash = self.packages.${system}.genesis-hash;
        }
        // args);

    packages.${system} = {
      faucet-server = pkgs.callPackage ./nix/pkgs/faucet-server {};
      # A stand-in game: a static page plus a tiny HTTP server, in the exact
      # shape a real game's `lan` package has. Used by the VM test and handy
      # for checking a fresh box before any real game is added.
      example-game = pkgs.callPackage ./nix/pkgs/example-game {};
      genesis = pkgs.writeText "genesis.json" (builtins.readFile ./nix/genesis.json);
      # The hash of the block 0 that `geth init` makes of that genesis, as the
      # chain unit runs it (nix/chain.nix: `--state.scheme hash`), in a file:
      # what a game's records must name for an indexer to accept the box's
      # chain (nix/rocketh-game/build/deploy.ts), and what its deploy command
      # checks the box's chain against.
      genesis-hash = pkgs.runCommand "genesis-hash" {nativeBuildInputs = [pkgs.go-ethereum];} ''
        d=$TMPDIR/geth
        geth --datadir $d --state.scheme hash init ${./nix/genesis.json}
        geth --datadir $d --nodiscover --maxpeers 0 --port 0 --authrpc.port 0 \
          --ipcpath $d/geth.ipc --exec 'eth.getBlock(0).hash' console \
          | tr -d '"\n' > $out
        grep -qE '^0x[0-9a-f]{64}$' $out
      '';
    };

    # A complete host anyone can birth (see examples/host.nix): this module,
    # a disk layout and the example game. Not a deployment of anybody's box.
    nixosConfigurations.example = nixpkgs.lib.nixosSystem {
      inherit system;
      modules = [
        self.nixosModules.default
        ./examples/host.nix
        {
          services.ethereumLanNode.games.example = {
            package = self.packages.${system}.example-game;
            webPort = 8001;
          };
        }
      ];
    };

    checks.${system} = {
      vm = import ./nix/tests/vm.nix {
        inherit pkgs lib;
        module = self.nixosModules.default;
        exampleGame = self.packages.${system}.example-game;
      };
      # Several games deploying onto a fresh chain at once, one of them broken.
      deploys = import ./nix/tests/deploys.nix {
        inherit pkgs lib;
        module = self.nixosModules.default;
      };
      # The Ethernet port: a direct cable, a switch with no router, a router
      # appearing on that switch, and a box that must never serve.
      wired = import ./nix/tests/wired.nix {
        inherit pkgs lib;
        module = self.nixosModules.default;
      };
      # Where lib.mkRockethGame takes a game's pnpmDepsHash and toolchain from
      # (evaluation only, over fixture repos).
      rocketh-game-args = import ./nix/tests/rocketh-game-args {
        inherit pkgs;
        inherit (self.lib) mkRockethGame;
      };
      # lib.mkRockethGame builds a small game with Hardhat and with forge, and
      # its deploy command runs against geth.
      rocketh-game = import ./nix/tests/rocketh-game {
        inherit pkgs lib;
        genesisHash = self.packages.${system}.genesis-hash;
        inherit (self.lib) mkRockethGame;
      };
    };

    formatter.${system} = pkgs.alejandra;
  };
}
