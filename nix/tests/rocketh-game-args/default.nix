# Where lib.mkRockethGame takes a game's pnpmDepsHash from, checked at
# evaluation time over the fixture repos beside this file (each a package.json
# and a web-config.json, which is all the evaluation reads):
#
#   file/    nix/pnpm-deps.hash (with a trailing newline), no field: the file
#   field/   only "lan".pnpmDepsHash, the old place: refused (with no file, the
#            "no hash" error would refuse it too: both/ is the case that holds
#            the field's own refusal)
#   both/    the file and the field: refused, so a stale field never hides,
#            even behind an argument
#   none/    neither: refused
#
# and an argument wins over the file. Nothing is built: a failure is an
# evaluation error naming the case. tryEval cannot tell which error refused a
# case, so a fixture that broke for another reason would also read as refused;
# the fixtures are a package.json and a web-config.json each, kept minimal.
{
  pkgs,
  mkRockethGame,
}: let
  game = src: args: mkRockethGame pkgs ({inherit src;} // args);
  hashOf = src: args: (game src args).pnpmDeps.outputHash;
  # tryEval catches the throw; deepSeq forces the hash, where the throw is.
  fails' = src: args: !(builtins.tryEval (builtins.deepSeq (hashOf src args) true)).success;
  fails = src: fails' src {};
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
  };
  failed = builtins.filter (name: !cases.${name}) (builtins.attrNames cases);
in
  if failed == []
  then pkgs.writeText "rocketh-game-args" (builtins.concatStringsSep "\n" (builtins.attrNames cases) + "\n")
  else throw "rocketh-game-args: failed: ${builtins.concatStringsSep "; " failed}"
