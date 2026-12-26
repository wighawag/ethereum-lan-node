# Several games on one box, whose deploys all send from account 0, on a chain
# that starts empty: several times over (a reset empties the chain and starts
# every deploy at once, as a first boot does), since what this guards against is
# a race.
#
#   one, two   deploy four contracts each with lib.mkRockethGame's deploy.sh
#   plain      the same with a bare `cast send`, as a game's own deploy may
#   broken     deploys one contract, then fails, every time
#   stuck      never ends, and is stopped after its `deploy.timeout`
#
# The faucet pays from account 0 too, and serves a claim every few seconds, then
# (the "busy faucet" test) more than one a block, which a bare `cast send` cannot
# get past.
{
  pkgs,
  lib,
  module,
}: let
  rounds = 4;
  factory = "0x4e59b44847b379578588920ca78fbf26c0b4956c";
  # init code returning a 10-byte runtime that answers 42 to any call
  initCode = "600a600c600039600a6000f3602a60005260206000f3";

  # A game that is a page and a deploy. The deploy says when it begins and ends,
  # to tell whether two ever ran at once.
  package = name: deploy:
    pkgs.runCommand name {
      passthru.lan = {
        title = name;
        description = "";
        deploy.bin = "${name}-deploy";
      };
    } ''
      mkdir -p $out/web $out/bin
      echo "<h1>${name}</h1>" > $out/web/index.html
      cat > $out/bin/${name}-deploy <<'EOF'
      #!${pkgs.runtimeShell}
      echo "span ${name} begin $(date +%s%N)"
      code=0
      ${deploy}/bin/${name}-deploy || code=$?
      echo "span ${name} end $(date +%s%N)"
      exit $code
      EOF
      chmod +x $out/bin/${name}-deploy
    '';

  # `count` contracts, at salts of its own, one bare `cast send` each, then `end`.
  plainGame = {
    name,
    first,
    count ? 4,
    end ? "",
  }:
    package name (pkgs.writeShellApplication {
      name = "${name}-deploy";
      runtimeInputs = [pkgs.foundry];
      text = ''
        sent=0
        for i in $(seq ${toString first} ${toString (first + count - 1)}); do
          salt=$(printf '%064x' "$i")
          address=$(cast create2 --deployer ${factory} --salt "0x$salt" --init-code 0x${initCode})
          if [ "$(cast code --rpc-url "$ETH_NODE_URI" "$address")" = 0x ]; then
            cast send --rpc-url "$ETH_NODE_URI" --mnemonic "$MNEMONIC" ${factory} "0x''${salt}${initCode}" >/dev/null
            sent=$((sent + 1))
          fi
          [ "$(cast code --rpc-url "$ETH_NODE_URI" "$address")" != 0x ]
        done
        echo "${name}: ${toString count} contracts ($sent sent now)"
        ${end}
      '';
    });

  # The same four contracts, as the transactions lib.mkRockethGame records.
  rockethGame = {
    name,
    first,
  }: let
    transactions = pkgs.runCommand "${name}-transactions.json" {nativeBuildInputs = [pkgs.foundry pkgs.jq];} ''
      for i in $(seq ${toString first} ${toString (first + 3)}); do
        salt=$(printf '%064x' "$i")
        address=$(cast create2 --deployer ${factory} --salt "0x$salt" --init-code 0x${initCode})
        jq -n --arg address "$address" --arg data "0x''${salt}${initCode}" '{account: 0, $address, $data}'
      done | jq -s '{chainId: 19216801, factory: "${factory}", transactions: .}' > $out
    '';
  in
    package name (pkgs.writeShellApplication {
      name = "${name}-deploy";
      runtimeInputs = [pkgs.foundry pkgs.jq];
      text = ''
        export TRANSACTIONS=${transactions} NAME=${name}
        ${builtins.readFile ../rocketh-game/deploy.sh}
      '';
    });

  # A run of lib.mkRockethGame's deploy that starts while a setup call an earlier
  # one sent waits for its block must not send it again. The call adds one to a
  # counter, so twice shows. Several times, since the block may come first: the call
  # must have been waiting at least once.
  counterCode = "6015600a5f3960155ff336600c575f545f5260205ff35b60015f54015f5500";
  zeros = lib.concatStrings (lib.replicate 64 "0");
  interruptedCall = pkgs.writeShellApplication {
    name = "interrupted-call";
    runtimeInputs = [pkgs.foundry pkgs.jq];
    text = ''
      export ETH_NODE_URI=http://127.0.0.1:8545 NAME=counter
      export MNEMONIC="test test test test test test test test test test test junk"
      TRANSACTIONS=$(mktemp) STATE_DIRECTORY=$(mktemp -d)
      export TRANSACTIONS STATE_DIRECTORY
      deploy() { # <how many of the two transactions>
        jq -n --argjson n "$1" --arg address "$address" --arg salt "$salt" '{
          chainId: 19216801, factory: "${factory}", transactions: [
            {account: 3, address: $address, data: "0x\($salt)${counterCode}"},
            {kind: "call", account: 3, to: $address, data: "0x01", value: "0",
              check: {kind: "storage", to: $address, slot: "0x${zeros}", word: "0x${lib.substring 1 63 zeros}1"}}
          ][:$n]}' > "$TRANSACTIONS"
        bash ${pkgs.writeText "deploy.sh" (builtins.readFile ../rocketh-game/deploy.sh)}
      }
      from=$(cast wallet address --mnemonic "$MNEMONIC" --mnemonic-index 3)
      waiting=0
      for i in 901 902 903 904 905 906 907 908; do
        salt=$(printf '%064x' "$i")
        address=$(cast create2 --deployer ${factory} --salt "0x$salt" --init-code 0x${counterCode})
        deploy 1
        cast send --async --rpc-url "$ETH_NODE_URI" --mnemonic "$MNEMONIC" --mnemonic-index 3 "$address" 0x01
        # read in this order, a block between the two hides one that waits, and
        # never invents one
        pending=$(cast nonce --rpc-url "$ETH_NODE_URI" --block pending "$from")
        if [ "$(cast nonce --rpc-url "$ETH_NODE_URI" "$from")" -lt "$pending" ]; then waiting=$((waiting + 1)); fi
        deploy 2
        # spread over the block time, which is 1 s
        sleep "2.$((i % 10))"
        echo "counter $i: $(cast to-dec "$(cast storage --rpc-url "$ETH_NODE_URI" "$address" 0)")"
        [ "$(cast to-dec "$(cast storage --rpc-url "$ETH_NODE_URI" "$address" 0)")" = 1 ]
      done
      echo "$waiting of 8 calls were waiting"
      [ "$waiting" -gt 0 ]
    '';
  };
in
  pkgs.testers.runNixOSTest {
    name = "ethereum-lan-node-deploys";

    nodes.box = {
      imports = [module];
      virtualisation.memorySize = 2048;
      virtualisation.cores = 4;
      environment.systemPackages = [pkgs.foundry interruptedCall];
      # The same box with one more game, to switch to while it runs.
      specialisation.more.configuration.services.ethereumLanNode.games.late = {
        package = plainGame {
          name = "late";
          first = 600;
        };
        webPort = 8006;
      };
      # Players claiming from the faucet, each at a fresh address.
      systemd.services.claims = {
        wantedBy = ["multi-user.target"];
        path = [pkgs.curl];
        script = ''
          n=1000000
          while true; do
            n=$((n + 1))
            curl -s -m 5 -X POST -H 'content-type: application/json' \
              -d "{\"token\":\"none\",\"chainId\":\"19216801\",\"address\":\"$(printf '0x%040x' $n)\"}" \
              http://127.0.0.1:34010/api/claim || true
            echo
            sleep $(cat /run/claim-every 2>/dev/null || echo 10)
          done
        '';
      };
      services.ethereumLanNode = {
        enable = true;
        explorer.enable = false;
        chain.blockTime = 1;
        network.networkmanager = false;
        games = {
          one = {
            package = rockethGame {
              name = "one";
              first = 100;
            };
            webPort = 8001;
          };
          two = {
            package = rockethGame {
              name = "two";
              first = 200;
            };
            webPort = 8002;
          };
          plain = {
            package = plainGame {
              name = "plain";
              first = 300;
            };
            webPort = 8003;
          };
          broken = {
            package = plainGame {
              name = "broken";
              first = 400;
              count = 1;
              end = "exit 1";
            };
            webPort = 8004;
          };
          stuck = {
            package = plainGame {
              name = "stuck";
              first = 500;
              count = 1;
              end = "sleep infinity";
            };
            webPort = 8005;
            deploy.timeout = 15;
          };
        };
      };
    };

    testScript = ''
      GOOD = ["one", "two", "plain"]
      BAD = ["broken", "stuck"]
      ACCOUNT_0 = "0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266"

      def unit(game):
          return f"ethereum-lan-node-deploy-{game}.service"

      def ended(what):
          """The state each deploy ended in."""
          for game in GOOD + BAD:
              box.wait_until_succeeds(f"systemctl show -P ActiveState {unit(game)} | grep -qE '^(active|failed)$'", timeout=300)
          states = {game: box.succeed(f"systemctl show -P ActiveState {unit(game)}").strip() for game in GOOD + BAD}
          print(what, states)
          return states

      def deployed(what):
          states = ended(what)
          assert states == {**{g: "active" for g in GOOD}, **{b: "failed" for b in BAD}}, f"{what}: {states}"

      def reset():
          # its exit status says that two of the deploys fail
          box.execute("ethereum-lan-node-reset --yes", timeout=600)

      box.start()

      with subtest("a first boot deploys every game that can be"):
          deployed("first boot")

      with subtest("and so does every reset"):
          for n in range(${toString rounds}):
              reset()
              deployed(f"reset {n + 1}")

      with subtest("no two deploys ever ran at once"):
          lines = box.succeed("journalctl -o cat | grep -E '^span [a-z]+ (begin|end) [0-9]+$'").splitlines()
          spans = sorted((int(t), game, what) for _, game, what, t in (line.split() for line in lines))
          assert len(spans) > 10 * (${toString rounds} + 1), spans
          for (_, game, what), (_, after, then) in zip(spans, spans[1:]):
              # one that is stopped for taking too long says no end
              if what == "begin" and game != "stuck":
                  assert (after, then) == (game, "end"), f"{after} {then} during {game}"

      with subtest("a setup call left waiting for its block is not sent twice"):
          print(box.succeed("interrupted-call"))

      with subtest("one stopped in the middle picks up where it was"):
          box.succeed('systemd-run --unit reset --setenv=PATH="$PATH" $(command -v ethereum-lan-node-reset) --yes')
          # running, on the new chain, with its first contract there
          first = box.succeed("cast create2 --deployer ${factory} --salt $(printf 0x%064x 100) --init-code 0x${initCode}").strip()
          box.wait_until_succeeds(f"systemctl show -P ActiveState {unit('one')} | grep -q '^activating$' && cast code --rpc-url http://127.0.0.1:8545 {first} | grep -q 0x6", timeout=300)
          box.succeed(f"systemctl kill -s KILL {unit('one')}")
          box.succeed(f"systemctl restart {unit('one')}")
          sent = box.succeed(f"journalctl -o cat -u {unit('one')} | grep 'sent now' | tail -1").strip()
          print("after a kill", sent)
          assert any(f"({n} sent now)" in sent for n in (1, 2, 3)), sent
          deployed("after a kill")

      with subtest("a busy faucet does not keep lib.mkRockethGame's games out"):
          box.succeed("echo 0.7 > /run/claim-every")
          reset()
          states = ended("busy faucet")
          assert states["one"] == states["two"] == "active", states
          assert int(box.succeed(f"cast nonce --rpc-url http://127.0.0.1:8545 {ACCOUNT_0}").strip()) > 40
          box.succeed("echo 10 > /run/claim-every")
          box.succeed(f"systemctl restart {unit('plain')}")

      with subtest("a game added to a running box deploys, and restarts no other"):
          def runs():
              return [box.succeed(f"systemctl show -P InvocationID {unit(g)}").strip() for g in GOOD]
          before = runs()
          # its exit status says that the broken ones are still so
          box.execute("/run/current-system/specialisation/more/bin/switch-to-configuration test", timeout=300)
          box.wait_until_succeeds(f"systemctl is-active {unit('late')}", timeout=300)
          assert runs() == before

      with subtest("a second boot sends nothing"):
          box.shutdown()
          box.start()
          deployed("second boot")
          for game in GOOD:
              line = box.succeed(f"journalctl -b -o cat -u {unit(game)} | grep 'sent now'").strip()
              print(line)
              assert "(0 sent now)" in line, line
    '';
  }
