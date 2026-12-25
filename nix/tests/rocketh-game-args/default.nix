# Where lib.mkRockethGame takes a game's pnpmDepsHash and its toolchain from,
# checked at evaluation time over the fixture repos beside this file (each a
# package.json, a web-config.json and the toolchain's config, which is all the
# evaluation reads). The hash:
#
#   file/    nix/pnpm-deps.hash (with a trailing newline), no field: the file
#   field/   only "lan".pnpmDepsHash, the old place: refused (with no file, the
#            "no hash" error would refuse it too: both/ is the case that holds
#            the field's own refusal)
#   both/    the file and the field: refused, so a stale field never hides,
#            even behind an argument
#   none/    neither: refused
#
# and an argument wins over the file. The toolchain (the four above are Hardhat's):
#
#   forge/                only a foundry.toml: forge
#   forge-no-production/  the same without [profile.production]: refused
#   two-toolchains/       both configs, nothing said: refused, unless an
#                         argument says which
#   two-toolchains-said/  both, and "lan".toolchain says forge
#   no-toolchain/         neither: refused
#
# Nothing is built: a failure is an
# evaluation error naming the case. tryEval cannot tell which error refused a
# case, so a fixture that broke for another reason would also read as refused;
# the fixtures are kept minimal, and each refused one has a neighbour that differs
# by the refused thing alone and is accepted.
{
  pkgs,
  mkRockethGame,
}: let
  game = src: args: mkRockethGame pkgs ({inherit src;} // args);
  hashOf = src: args: (game src args).pnpmDeps.outputHash;
  # tryEval catches the throw; deepSeq forces the hash, where the throw is.
  fails' = src: args: !(builtins.tryEval (builtins.deepSeq (hashOf src args) true)).success;
  fails = src: fails' src {};
  # LAN_TOOLCHAIN, and the whole derivation, so that every refusal is reached.
  toolchainOf = src: args: let g = game src args; in builtins.seq g.drvPath g.LAN_TOOLCHAIN;
  refusesToolchain = src: args: !(builtins.tryEval (toolchainOf src args)).success;
  solcOf = src: args: let g = game src args; in g.FOUNDRY_SOLC or g.SOLC_PATH;
  aaa = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
  ccc = "sha256-CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCA=";
  cases = {
    "the file is read, its newline dropped" = hashOf ./file {} == aaa;
    "an argument wins over the file" = hashOf ./file {pnpmDepsHash = ccc;} == ccc;
    "an argument alone is enough" = hashOf ./none {pnpmDepsHash = ccc;} == ccc;
    "the other lan fields are still read" = (game ./file {}).passthru.lan.deploy.bin == "fixture-deploy";
    "a hash in the lan field alone is refused" = fails ./field;
    "a hash in the lan field beside the file is refused" = fails ./both;
    "a hash in the lan field is refused even behind an argument" = fails' ./both {pnpmDepsHash = ccc;};
    "no hash at all is refused" = fails ./none;
    "a hardhat.config alone is Hardhat" = toolchainOf ./file {} == "hardhat";
    "a foundry.toml alone is forge" = toolchainOf ./forge {} == "forge";
    "Hardhat is given the WASM solc" = pkgs.lib.hasSuffix "soljson-v0.8.28+commit.7893614a.js" (solcOf ./file {});
    "forge is given the native solc" = pkgs.lib.hasSuffix "solc-linux-amd64-0.8.28+commit.7893614a/bin/solc" (solcOf ./forge {});
    "both configs and nothing said is refused" = refusesToolchain ./two-toolchains {};
    "an argument settles both configs" = toolchainOf ./two-toolchains {toolchain = "hardhat";} == "hardhat";
    "the lan field settles both configs" = toolchainOf ./two-toolchains-said {} == "forge";
    "an argument wins over the lan field" = toolchainOf ./two-toolchains-said {toolchain = "hardhat";} == "hardhat";
    "neither config is refused" = refusesToolchain ./no-toolchain {};
    "a toolchain whose config is not there is refused" = refusesToolchain ./file {toolchain = "forge";} && refusesToolchain ./forge {toolchain = "hardhat";};
    "an unknown toolchain is refused" = refusesToolchain ./forge {toolchain = "foundry";};
    "forge without a production profile is refused" = refusesToolchain ./forge-no-production {};
  };
  failed = builtins.filter (name: !cases.${name}) (builtins.attrNames cases);
in
  if failed == []
  then pkgs.writeText "rocketh-game-args" (builtins.concatStringsSep "\n" (builtins.attrNames cases) + "\n")
  else throw "rocketh-game-args: failed: ${builtins.concatStringsSep "; " failed}"
