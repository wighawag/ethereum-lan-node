# lib.mkRockethGame over a small game (./game: two contracts, one guarded setup
# call, a one-page web app) that carries both toolchains' configs, built once
# with each.
#
# ./game's contracts leave the metadata out, so Hardhat and forge give the same
# bytecode and both builds must record the SAME transactions; the web page must
# hold the addresses and the box's genesis hash. forge's are then replayed
# twice on geth, from the box's genesis: everything is sent once and nothing
# the second time. And each thing a build must refuse is refused, by forge's
# too, for the reason it should be.
#
# When ./game/pnpm-lock.yaml changes, so does ./game/nix/pnpm-deps.hash: write
# sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA= there and run this check,
# which fails with the right value.
{
  pkgs,
  lib,
  mkRockethGame,
  # the flake's: the box's block 0
  genesisHash,
}: let
  game = args: mkRockethGame pkgs ({src = ./game;} // args);
  hardhat = game {toolchain = "hardhat";};
  forge = game {toolchain = "forge";};

  # The game with one rule broken (./game/contracts/deploy/001_deploy.ts).
  broken = toolchain: how:
    (game {inherit toolchain;}).overrideAttrs (old: {env = old.env // {LAN_FIXTURE = how;};});
  # What must be refused, and what the log must say.
  refused = {
    hardhat-unguarded = {
      drv = broken "hardhat" "unguarded";
      says = "could not replay (from 0xcd3b766ccdd6ae721141f452c550ca635964ce71";
    };
    forge-unguarded = {
      drv = broken "forge" "unguarded";
      says = "could not replay (from 0xcd3b766ccdd6ae721141f452c550ca635964ce71";
    };
    hardhat-nonce-address = {
      drv = broken "hardhat" "nonce-address";
      says = "could not replay (from 0xf39fd6e51aad88f6f4ce6ab8827279cfffb92266 to null)";
    };
    forge-nonce-address = {
      drv = broken "forge" "nonce-address";
      says = "could not replay (from 0xf39fd6e51aad88f6f4ce6ab8827279cfffb92266 to null)";
    };
    # FOUNDRY_SOLC would win over foundry.toml's version without a word.
    forge-other-solc = {
      drv = game {
        toolchain = "forge";
        solc = {
          version = "0.8.24+commit.e11b9ed9";
          hash = "sha256-+wOimlF0UrnxK89FnvN9ClQ3Zbs7vJEecKh9ajfDDV8=";
        };
      };
      says = "contracts/foundry.toml pins solc 0.8.28, and this build is given 0.8.24";
    };
  };
in
  pkgs.runCommand "rocketh-game" {
    # cacert: cast loads the system's certificates even for http.
    nativeBuildInputs = [pkgs.go-ethereum pkgs.foundry pkgs.jq pkgs.cacert];
    passthru = {inherit hardhat forge;};
  } ''
    transactions=share/lan-fixture/lan.transactions.json

    echo "== both toolchains record the same transactions"
    cmp ${hardhat}/$transactions ${forge}/$transactions
    jq -r '.transactions[] | .kind // "create2"' ${forge}/$transactions | paste -sd' ' | tee kinds
    [ "$(cat kinds)" = "create2 create2 call" ]

    echo "== the records name the box's genesis"
    for game in ${hardhat} ${forge}; do
      [ "$(jq -r .genesisHash $game/$transactions)" = "$(cat ${genesisHash})" ]
    done

    echo "== the page holds the addresses and the box's genesis hash"
    for game in ${hardhat} ${forge}; do
      for value in $(jq -r '.genesisHash, (.transactions[] | .address // empty)' $game/$transactions); do
        grep -qi "$value" $game/web/index.html || { echo "no $value in $game/web/index.html"; exit 1; }
      done
    done

    echo "== refusals"
    ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: case: ''
        grep -qiF ${lib.escapeShellArg case.says} ${pkgs.testers.testBuildFailure case.drv}/testBuildFailure.log \
          || { echo "${name}: refused for another reason"; exit 1; }
        echo "${name}: refused"
      '')
      refused)}

    echo "== replayed on geth, from the box's genesis"
    export HOME=$TMPDIR ETH_NODE_URI=http://127.0.0.1:28555 STATE_DIRECTORY=$TMPDIR
    export MNEMONIC="test test test test test test test test test test test junk"
    geth --datadir $TMPDIR/chain --state.scheme hash init ${../../genesis.json} 2> init.log
    geth --dev --dev.period 1 --datadir $TMPDIR/chain --state.scheme hash --gcmode archive \
      --http --http.port 28555 --authrpc.port 0 --port 0 --nodiscover --maxpeers 0 2> geth.log &
    geth=$!
    trap 'kill $geth' EXIT
    for _ in $(seq 60); do
      cast chain-id --rpc-url $ETH_NODE_URI > /dev/null 2>&1 && break
      sleep 0.5
    done
    deploy=${forge}/bin/lan-fixture-deploy
    $deploy | tee first
    $deploy | tee second
    grep -q "2 contracts and 1 setup calls on chain 19216801 (3 sent now)" first
    grep -q "(0 sent now)" second
    token=$(jq -r '.transactions[0].address' ${forge}/$transactions)
    sale=$(jq -r '.transactions[1].address' ${forge}/$transactions)
    [ "$(cast call --rpc-url $ETH_NODE_URI $token 'minter()(address)' | tr '[:upper:]' '[:lower:]')" = "$sale" ]

    cp ${forge}/$transactions $out
  ''
