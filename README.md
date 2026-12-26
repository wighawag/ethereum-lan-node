# ethereum LAN node

A NixOS module that turns one small x86 box into a self-contained games-and-chain server you can carry to an event: a dev chain, an explorer with contract verification, a faucet, its own Wi-Fi hotspot, and browser games, all of it working with no internet and starting on boot with no manual step.

The previous Ubuntu + docker compose version is in [`legacy/`](legacy/README.md).

## What runs

| port | what |
| --- | --- |
| 80 | landing page: the games, the services and whether they run, the current block, the box's addresses, QR codes to join the Wi-Fi and to open the page |
| 8545 / 8546 | geth in dev mode (HTTP / WS), chain id 19216801, a block every 2 s |
| 4000 | blockscout explorer, with contract verification for the preloaded solc versions (0.8.24, 0.8.28) |
| 34010 | faucet (1 ETH a claim, no captcha) |
| one per game | each game's static site, plus any port its own server uses |

The genesis ([`nix/genesis.json`](nix/genesis.json)) funds the 20 accounts of the `test test test test test test test test test test test junk` mnemonic with 10000 ETH each and predeploys the deterministic-deployment proxy at `0x4e59b44847b379578588920ca78fbf26c0b4956c`, so CREATE2 deployments land at the same address on every box and after every reset. Its block gas limit is mainnet's, 60,000,000, from block 0, so any transaction under EIP-7825's per-transaction cap fits in a block. Every key involved is public: this is a toy chain.

Everything is in the system closure: the blockscout images are pinned by digest and never pulled, npm dependencies are vendored at build time, and the solc compilers are preloaded. The VM test runs with no network to prove it. The box survives a pulled power cable (geth, postgres and ext4 recover on their own).

## Hardware

Any x86_64 box that boots UEFI or BIOS, with 8 GB of RAM or more (blockscout and its postgres are the heavy part) and a disk of 64 GB or more.

**Two radios are best**: one for the hotspot, one to join networks, so they never have to agree on a channel. A USB dongle with a MediaTek mt76 chipset (this module was built on an MT7612U) makes a good hotspot radio; Intel cards are usually fine as the client but often refuse to start an access point on 5 GHz. Check a radio with `iw list`: it needs `AP` under "Supported interface modes", and "valid interface combinations" tells you whether one radio can do AP and client at once.

**Name the hotspot radio by driver**, not by the name the kernel happens to give it, so a replacement dongle of the same model just works:

```nix
systemd.network.links."10-hotspot" = {
  matchConfig.Driver = "mt76x2u";
  linkConfig.Name = "wlap0";
};
services.ethereumLanNode.network.ap.interface = "wlap0";
```

**Set a country** (`network.ap.countryCode`, default `GB`): without one, every 5 GHz channel is "no initiating radiation" and the hotspot cannot start there.

**Do not encrypt the disk** unless someone will be at a keyboard at every boot: an event box has to come up on its own.

**If the box also has another OS** (many mini PCs ship Windows on an eMMC), the firmware may put it first in the boot order after you install. Fix it once in the firmware setup, or keep NixOS first from NixOS itself with a boot-time `efibootmgr -o` (check the order with `bootctl status`).

## Install

Add the module to a NixOS configuration:

```nix
{
  inputs.ethereum-lan-node.url = "github:wighawag/ethereum-lan-node";
  outputs = {nixpkgs, ethereum-lan-node, ...}: {
    nixosConfigurations.my-box = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        ethereum-lan-node.nixosModules.default
        ./host.nix # start from examples/host.nix
        {
          services.ethereumLanNode = {
            enable = true;
            network.ap = {
              enable = true;
              interface = "wlap0"; # the radio that becomes the hotspot
            };
          };
        }
      ];
    };
  };
}
```

[`examples/host.nix`](examples/host.nix) is a complete minimal host (`nix build .#nixosConfigurations.example.config.system.build.toplevel` builds it). To install onto a box that runs any Linux you can ssh into as root, add a [disko](https://github.com/nix-community/disko) layout to your host and use [nixos-anywhere](https://github.com/nix-community/nixos-anywhere), which WIPES the disk you give it:

```
nix run github:nix-community/nixos-anywhere -- --flake .#my-box --target-host root@<box-ip>
```

## Reaching the box

- **On its own Wi-Fi**: SSID `master node`, passphrase `I am vitalik` (both options). The box is ALWAYS `http://10.42.0.1` there, so a printed card with the Wi-Fi QR (`http://10.42.0.1/qr/wifi.svg`) and that URL always works. Its DNS also answers `ethereum.lan`, `<hostname>.lan` and `<hostname>.local` (the last for Windows machines that ask DNS when their mDNS is blocked).
- **On a network it joined** (Ethernet by DHCP, or Wi-Fi on the other radio): it gets whatever address that network hands out, different at every venue. Devices that do mDNS (laptops, iPhones) reach `<hostname>.local` if you enable Avahi (the example host does); most Android phones cannot resolve `.local`, so give them the IP. The landing page lists every current address with a QR code: open it once from a laptop and show the QR.
- **On a cable with no router** (straight into a laptop, or a switch of PCs): set `network.wired.interface` to the Ethernet port. The box then takes a 169.254 link-local address when nobody hands out addresses, which macOS and Windows reach by themselves, and with `network.wired.fallbackServer.enable` it becomes the DHCP server there, at `http://10.43.0.1`, so every PC gets an address. It serves only after probing the cable and hearing no other DHCP server, keeps probing while it serves, and steps aside within seconds when a router appears, handing its clients over to it. It offers no gateway and no DNS, so a laptop also on Wi-Fi keeps its internet. The reasoning and the safeguards: [ADR 0001](docs/adr/0001-the-cable-gets-a-dhcp-server-only-when-nobody-else-serves-one.md). Leave `fallbackServer` off for link-local only.
- **Both at once** is the normal case: the hotspot keeps running beside an uplink, and hotspot clients get the internet through it when there is some, but never the uplink's private ranges (the venue LAN, its router, a tailnet).

### Windows and `<hostname>.local`

Windows 10 (1803 and later) and Windows 11 resolve `.local` names by mDNS, but often fail where a Mac or a Linux laptop succeeds. The usual cause is the **network profile**: a network Windows does not recognise (a cable straight into the box, a switch with no router, an unfamiliar venue) is classed as **Public**, and on a Public network Windows Firewall typically drops the incoming mDNS answers. Some VPN clients and endpoint-security tools also turn mDNS off.

To check, in PowerShell on the Windows machine while it is connected to the box:

```
Get-NetConnectionProfile                 # the box's network: NetworkCategory Public or Private?
Resolve-DnsName ethereum.local           # does .local resolve at all?
Resolve-DnsName ethereum.local -Type A   # IPv4 only, if the first answer was an IPv6 fe80:: address
```

- `Public` and the name fails: make that network Private (Settings, Network & internet, the connection, Network profile type: Private; or as admin `Set-NetConnectionProfile -InterfaceAlias "<name from the first command>" -NetworkCategory Private`), then try again. Only do this on a network you trust; at a venue, prefer the addresses below.
- `Private` and the name still fails: mDNS is off or blocked on that machine (a VPN, security software, a group policy). Use the addresses below.
- The name resolves but the browser does not load: try `http://<the IPv4 address>` to rule out the browser, then check the landing page's address list.

Names and addresses that work on Windows without mDNS:

- on the hotspot: `http://ethereum.lan` (the box's own DNS answers it) or `http://10.42.0.1`. The box's DNS answers `<hostname>.local` there too, which rescues a Windows machine that falls back to DNS for `.local`;
- on a cable or a switch with no router, with the fallback server: `http://10.43.0.1`;
- on a venue network: the address the landing page lists (open it once from any device that resolves `.local`, and scan its QR code).

Everything is served over plain `http://<ip>`, which browsers do not treat as a secure context: no `crypto.subtle`, no `crypto.randomUUID`, no service worker. Games must work without them. Every URL a page uses should be same-host (`//:8545` meaning "the host this page came from, port 8545"), never `localhost` (which on a phone is the phone) and never a fixed IP.

## Deploying changes

Every change is: edit your config, build, switch. With plain NixOS tooling, from the machine where your config lives:

```
nixos-rebuild switch --flake .#my-box --target-host <user>@<hostname>.local --sudo
```

(`<user>` is any account with sudo on the box and your ssh key; the example host only has `root`, in which case drop `--sudo`. `--ask-sudo-password` if sudo needs one.) Any other deploy tool (colmena, deploy-rs) works the same way. Only what changed restarts; a game whose contracts the box deploys redeploys, idempotently, at the same address.

Rolling back, on the box itself, needs no build: `sudo nixos-rebuild switch --rollback`, or pick the previous generation in the boot menu.

## Games

### Writing a game package

A game is a package its OWN repo builds, so this flake never learns how any game is built:

```
$out/web/              the static site
$out/bin/<server>      optional: a long-running service (a room server, an indexer)
$out/bin/<deploy>      optional: deploys its contracts, idempotently
passthru.lan = {
  title = "My game";
  description = "One line for the landing page.";
  fallback = "/404.html";            # SPA shell for unknown routes (default /index.html)
  server = { bin = "my-game-server"; port = 30042; args = ["--port" "30042" "--db" "file:$STATE_DIRECTORY/db"]; };
  deploy.bin = "my-game-deploy";
};
```

The server and the deploy get `ETH_NODE_URI` (the chain, local), `CHAIN_ID`, `MNEMONIC` and their own `STATE_DIRECTORY` (wiped by a reset). The deploy runs once the chain answers and before the server starts, one game's at a time, since they all send from the same accounts. One that fails is run again, up to five runs in all, so it must be idempotent, and it is stopped after `deploy.timeout` seconds; one that still fails is left failed and holds up no other game. See [`nix/games.nix`](nix/games.nix), the example game in [`nix/pkgs/example-game`](nix/pkgs/example-game/default.nix), and conquest-demo's `nix/lan.nix` for a real SvelteKit + node one.

Things worth knowing when packaging:

- **Build the web app with same-host URLs** (`PUBLIC_NODE_URL="//:8545"`, a faucet at `//:34010`, a room server at the page's host and its own port), so one build works on every address the box answers on.
- **Deploy deterministically** (CREATE2 through the predeployed proxy): then the addresses the web build embeds are right on every box and after every reset, and the build can even run its deploy against a throwaway chain from the same genesis to get them.
- **Send with the account's pending nonce** in a deploy of your own (`cast send --nonce "$(cast nonce --block pending <account>)"`): the faucet pays from account 0, and a bare `cast send` takes the nonce of the last block, which the node refuses while a claim is pending. `lib.mkRockethGame`'s deploy does this.
- **Pin anything a build derives from git**: there is no `.git` in the Nix sandbox. A SvelteKit config that falls back to a timestamp computes a different one in each build process, and the prerendered HTML then names a different build than its JS, so the page renders and never hydrates. `lib.mkRockethGame` exports `SVELTEKIT_VERSION_NAME` (the flake's revision) to the web build for a config to read before git, and on a tree still on SvelteKit 2 also rewrites the fallback line of its `svelte.config.js`.

### A game from the template tree

A game built on wighawag's template tree (jolly-roger and its descendants: rocketh in `contracts/`, with Hardhat or forge, SvelteKit in `web/`) does not write any of the above: `lib.mkRockethGame` builds the whole package, and the game's flake carries only the call. The templates carry no LAN package (a template is never put on a box): a game that goes on one adds this `flake.nix`, then `nix flake lock`, and `git add`s both (a `git+file` source sees only what git tracks, the hash file below included); where its template already has a flake (template-zk-game's, a devshell pinning nargo), it adds the `ethereum-lan-node` input and the `lan` output to that one.

```nix
{
  description = "The game packaged for a LAN box (github:wighawag/ethereum-lan-node): nix build .#lan";
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    ethereum-lan-node = {
      url = "github:wighawag/ethereum-lan-node";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };
  outputs = {
    self,
    nixpkgs,
    ethereum-lan-node,
  }: {
    # x86_64-linux only, as the box is.
    packages.x86_64-linux.lan = ethereum-lan-node.lib.mkRockethGame nixpkgs.legacyPackages.x86_64-linux {
      src = self;
      rev = self.shortRev or self.dirtyShortRev or "unknown";
    };
  };
}
```

The game's own values are plain data, so the flake above is the same in every game:

- **`nix/pnpm-deps.hash`** (required): one line, fetchPnpmDeps' hash of the packages `pnpm-lock.yaml` names. After any lockfile change (one merged from a template included), write `sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=` there and run `nix build git+file://$PWD#lan.pnpmDeps`, which fails with the right value (`got:`). Do not rely on a build passing: Nix trusts a hash it has already seen, so a stale one can quietly get another repo's packages. It is a file of its own because it changes with every lockfile change, and a line in a file the templates also change would conflict at every update. It used to be `"lan".pnpmDepsHash` in `package.json`: one left there is refused, with a message saying to move it.
- **A `"lan"` field in the root `package.json`**, optional: `name`, `title`, `description`, `deployBin`, `toolchain`, `solc`, `preBuild` (shell run before the contracts compile) and `preWebBuild` (shell run once the addresses are exported, before the web app is built: what else needs them, such as a game's indexer), which [`nix/rocketh-game/default.nix`](nix/rocketh-game/default.nix) documents.
- **A `web/.env.lan`, if the game adds one**: it replaces the same-host urls below.

An argument passed to the function wins over the file, and over the field for the other values; a `"lan".pnpmDepsHash` is refused whatever is passed. The build runs the pnpm major the game's `packageManager` pins: pnpm 10 for `pnpm@10.*`, pnpm 11 otherwise (with fetchPnpmDeps' `fetcherVersion` 5, so moving a game from pnpm 10 to 11 changes its hash).

```json
"lan": {
  "preBuild": "pnpm --filter ./circuits exec tsc",
  "deployBin": "duel-deploy"
}
```

The build has no network. It compiles with the game's own toolchain (below) and the official solc build, deploys into a throwaway chain with the box's chain id to learn the addresses, exports them to the web app with the box's chain described, and builds the web app with same-host urls ([`nix/rocketh-game/env.lan`](nix/rocketh-game/env.lan), unless the game has its own `web/.env.lan`). The deploy command it ships replays the recorded transactions on the box with `cast`, skipping what is already there, so the box can run it on every boot. Anything the game needs at play time must come from the box too: a font, an icon or a proving key fetched from a CDN is a page that breaks there.

**The toolchain** is Hardhat when `contracts/` holds a `hardhat.config.ts`, forge when it holds a `foundry.toml`. A repo that holds both, a Hardhat game with a `foundry.toml` for its Solidity tests included, must say which one builds the game, `"toolchain": "hardhat"` or `"forge"` in the `"lan"` field; that, neither config, or a toolchain named without its config stops the build with a message. Both compile with the `production` profile.

What the game's repo must still carry, since nothing outside it can supply it:

- with Hardhat, `path: process.env.SOLC_PATH || undefined` on each solc profile in `contracts/hardhat.config.ts`;
- with forge, what [Building with forge](#building-with-forge) lists;
- `withGuardRecording(extensions)` in `contracts/rocketh/deploy.ts` (with `contracts/rocketh/guard-recording.ts`), so a guarded setup call reports its guard to the build;
- deploy scripts that deploy with `deterministic: true` and send every other transaction as an `execute` with a `guard`. The build refuses anything else and names the transaction, because a box replaying it on every boot would repeat it.

The templates carry these for Hardhat, so a game made from one has them already.

#### Building with forge

The build runs `forge build` and `rocketh-forge artifacts`, then the deploy scripts on rocketh's in-process chain. It needs:

- **a `[profile.production]` in `contracts/foundry.toml`** itself (not in a file it `extends`), refused when missing, since forge only warns and compiles with the default profile;
- **the solc version pinned** there (`solc_version = "0.8.28"`). It must be the version the build is given, checked before compiling, because forge would otherwise use the one it is given without a word;
- **`evm_version` pinned** too, which the build does not check: unset, it is the default of the forge that runs (nixpkgs', not the one in `package.json`), so a `nix flake update` could change the bytecode and the addresses;
- **in `contracts/package.json`**: `rocketh` 0.33 or later, `@rocketh/node` 0.29 or later with the packages its in-process chain needs (`webevm`, `@webevm/devnode`, `evm2-wasm`), `@rocketh/forge`, `@rocketh/export`, `tsx` and `viem`;
- **deploy scripts that ask the chain for nothing it lacks**: it refuses a call at a past block, a transaction above 16,777,216 gas, `evm_setAutomine`, `evm_setIntervalMining` and `debug_traceTransaction`.

forge runs solc as a program, so it is given the native Linux build (through `FOUNDRY_SOLC`), where Hardhat is given the WASM one. The default is 0.8.28 for both. A game on another version names it in `"lan".solc`, and **the hash is of the build its toolchain runs**, so it changes when the game moves from Hardhat to forge: take it from [`linux-amd64/list.json`](https://binaries.soliditylang.org/linux-amd64/list.json) instead of [`wasm/list.json`](https://binaries.soliditylang.org/wasm/list.json) (`nix hash convert --hash-algo sha256 --to sri <hex>`). For 0.8.24, for example:

```json
"solc": {
  "version": "0.8.24+commit.e11b9ed9",
  "hash": "sha256-+wOimlF0UrnxK89FnvN9ClQ3Zbs7vJEecKh9ajfDDV8="
}
```

Moving a game from Hardhat to forge changes its addresses even when the code is the same: the metadata solc appends to the bytecode names the source files as each toolchain does.

**Check it in CI**, not in a local verify: on a machine that has built the old hash, `nix build` trusts it and passes with a stale one (`nix build --rebuild git+file://$PWD#lan.pnpmDeps` fetches again and compares). This job, on a fresh machine, fails on a stale hash, on a deploy the box could not replay and on a broken web build.

```yaml
# .github/workflows/lan.yml
name: LAN package
on:
  push:
    branches: [main]
  pull_request:
jobs:
  lan:
    runs-on: ubuntu-latest
    steps:
      # The build reads the checkout's files: images kept in Git LFS must be there.
      - uses: actions/checkout@v5
        with:
          lfs: true
      - uses: cachix/install-nix-action@v31
      - run: nix build .#lan -L
```

A game that also wants to run its e2e suite against the package as a box runs it has `scripts/rehearse-lan.sh` from jolly-roger's `with/local-signer` and the templates built on it: `bash scripts/rehearse-lan.sh` builds `.#lan` (or takes `E2E_LAN_PACKAGE`), starts geth from the box's genesis, the deploy twice, the faucet and the page on this machine's LAN address, and runs the suite with no internet.

### Adding, updating, removing

```nix
services.ethereumLanNode.games.my-game = {
  package = inputs.my-game.packages.x86_64-linux.lan;
  webPort = 8001; # one free port per game
};
```

- **Add**: a flake input for the game's repo, a `games.<name>` entry, deploy. The landing page lists it and the firewall opens its ports by themselves.
- **Update**: push to the game's repo, `nix flake update <input>`, deploy.
- **Remove**: delete the entry and its input, deploy. Its old state stays in `/var/lib/ethereum-lan-node/games/<name>/` until you delete it or reset.

**One port per game, never a hostname**: a port works the same on the hotspot, on a venue network, by IP and by mDNS name, with no DNS to set up, and a static build served at `/` needs no base path.

Today a game has ONE server. A game that needs several helper services needs the game module extended first.

## Services

The parts (`chain`, `explorer`, `faucet`, `network`, the landing page) each have their own `enable`. A service every LAN node should have goes in this repo as a file beside [`nix/faucet.nix`](nix/faucet.nix), following its pattern: a systemd unit under the shared `ethereum-lan-node` user, its state under `stateDir`, and two registrations, `services.ethereumLanNode.services.<id>` (so the landing page shows it) and `resetUnits` (so a reset restarts it). A helper only one game uses belongs in that game's package.

## Secrets

None are needed: every key here is public by design, and the hotspot passphrase is a public default meant to be printed. If you want a private one, use `network.ap.passphraseFile` with your secrets tool (sops-nix, agenix). Known Wi-Fi networks to join are plain NetworkManager config (`networking.networkmanager.ensureProfiles`, with `environmentFiles` for the passwords), or added on the box at the event (below).

## Before leaving for an event

The box itself needs no internet. Changing it at the event does, unless you prepare, because a deploy builds on the machine you deploy FROM and fetches whatever is not already in that machine's Nix store.

1. Deploy any pending change at home, and check the landing page.
2. From the laptop you will bring, run the same deploy once at home. Its store then holds the whole closure and the flake inputs, so the same deploy, or one that only changes options, can run offline. A change that needs NEW sources (a new game commit, new dependencies) cannot be built offline: build it before you go.
3. Print the hotspot card: the Wi-Fi QR and `http://10.42.0.1`.
4. Bring the hotspot dongle.

## At the event

- **Reach the box**: join its Wi-Fi and ssh to `<user>@10.42.0.1` (or `<hostname>.local`). A deploy tool that targets `<hostname>.local` can be pointed at the hotspot with `10.42.0.1 <hostname>.local` in the laptop's `/etc/hosts`.
- **Start clean** (wipes the chain, the explorer's database, the faucet's limits and every game's state; games redeploy at the same addresses):

  ```
  ssh <user>@10.42.0.1 sudo ethereum-lan-node-reset        # asks you to type `reset`; --yes skips it
  ```

- **Join the venue's Wi-Fi** on the client radio, no deploy needed (NetworkManager keeps it across reboots until you delete it):

  ```
  ssh <user>@10.42.0.1 sudo nmcli dev wifi connect "<venue SSID>" password "<password>" ifname <client radio>
  ssh <user>@10.42.0.1 sudo nmcli connection delete "<venue SSID>"   # afterwards
  ```

  Ethernet needs nothing: plug it in. To see which DHCP servers answer on the cable (other than the box's own): `sudo ethereum-lan-node-dhcp-probe`; whether the box is serving: `journalctl -u ethereum-lan-node-wired`.
- **See what runs**: the landing page, or `systemctl --failed` and `journalctl -b -u <unit>` on the box. The units: `ethereum-lan-node-chain`, `ethereum-lan-node-faucet`, `ethereum-lan-node-game-<name>`, `ethereum-lan-node-deploy-<name>`, `podman-blockscout-{backend,frontend,verifier}`, `postgresql`, `caddy`, `hostapd`, `dnsmasq`, `ethereum-lan-node-status` (the landing page's feed, every 10 s).
- **Something broke after a deploy**: `sudo nixos-rebuild switch --rollback` on the box.
- **Old phones cannot see the hotspot**: `network.ap.band = "2g";` (channel 6), deploy.
- **Turning it off**: `sudo systemctl poweroff` is cleanest; pulling the cable is survivable.

## Options

All under `services.ethereumLanNode`:

| option | default | |
| --- | --- | --- |
| `enable` | false | the whole box |
| `name` | `"LAN"` | the chain's display name |
| `stateDir` | `/var/lib/ethereum-lan-node` | everything the box remembers; the reset empties it |
| `openFirewall` | true | open every service port on every interface |
| `chain.{enable,package,genesis,blockTime,httpPort,wsPort,mnemonic}` | on, go-ethereum, `nix/genesis.json`, 2, 8545, 8546, test junk | `chain.chainId` and `chain.rpcUrl` are read-only, derived |
| `explorer.{enable,port,solc}` | on, 4000, 0.8.24 + 0.8.28 | `solc` entries are soliditylang's `list.json` entries |
| `faucet.{enable,package,port,amount,privateKey,corsOrigins}` | on, faucet-server, 34010, 1 ETH, account 0, `*` | `corsOrigins` lets a game page (another port, so another origin) call the faucet API |
| `network.networkmanager` | true | NetworkManager manages the uplinks |
| `network.shareInternet` | true | NAT hotspot clients out of any uplink |
| `network.wired.{interface,linkLocalFallback}` | null, true | the Ethernet port; when set, DHCP with a 169.254 fallback |
| `network.wired.fallbackServer.{enable,address,leaseTime,clientWait,probeInterval,probeWindow}` | off, `10.43.0.1`, 120, 30, 30, 6 | be the DHCP server on a cable that has none (ADR 0001) |
| `network.ap.{enable,interface,ssid,passphrase,passphraseFile,countryCode,band,channel,htCapabilities,address,blockPrivateNetworks}` | off, -, `master node`, `I am vitalik`, null, `GB`, `5g`, 36 (6 on 2g), HT40 + short GI, `10.42.0.1`, true | |
| `games.<name>.{package,webPort,title,description,fallback,server.*,deploy.*}` | | the rest default from `package.passthru.lan` |
| `landing.{enable,port}` | on, 80 | |

## Test

```
nix build .#checks.x86_64-linux.vm -L
nix build .#checks.x86_64-linux.wired -L
nix build .#checks.x86_64-linux.deploys -L
nix build .#checks.x86_64-linux.rocketh-game-args
nix build .#checks.x86_64-linux.rocketh-game -L
```

boots the whole box in a VM with no internet, with two simulated radios: it checks the chain, the faucet, the explorer (including that it answers on whatever host it is reached by), a deterministic game deploy, a phone joining the hotspot with WPA2 and getting a DHCP lease, and the reset. `wired` covers the Ethernet port: a link-local laptop reaching a box without the fallback server, a PC on a switch getting its address from the box, a router joining that switch (the box steps aside, the PC moves and keeps reaching the box by name), and a box booting onto a network with a router (it never serves).

`deploys` puts several games on a box whose chain is empty, a first boot and then several resets: every deploy that can end does, beside one that always fails, one that never ends and a faucet paying from the same account. It also kills a deploy halfway, adds a game to the running box and boots it again, which sends nothing.

`rocketh-game-args` only evaluates: where `lib.mkRockethGame` takes a game's pnpm hash from (`nix/pnpm-deps.hash`, an argument, never the old package.json field) and which toolchain it picks, over the fixture repos in `nix/tests/rocketh-game-args/`.

`rocketh-game` builds a small game with `lib.mkRockethGame`, with Hardhat and with forge: both must record the same transactions, a deploy that is not deterministic or not guarded must be refused, and the deploy command runs twice against geth on the box's genesis. Its first build downloads the game's npm packages.

Not covered yet: a deploy from a fully offline laptop, `<hostname>.local` from a phone on the hotspot, and a pulled Ethernet cable (the fallback server stops on lost carrier; the test never unplugs).

## Layout

```
flake.nix                 nixosModules.default, packages, the example host, checks.vm
nix/module.nix            top-level options, the reset command
nix/chain.nix             geth dev chain
nix/explorer.nix          blockscout + postgres + offline solc
nix/faucet.nix            the faucet
nix/network.nix           hotspot, uplinks, NAT
nix/wired.nix             the Ethernet port: link-local, the fallback DHCP server
nix/pkgs/wired-fallback/  the fallback server's watcher (probe, dnsmasq, hand-over)
nix/games.nix             games, landing page, status feed
nix/landing/              the landing page (plain HTML/JS, no CDN)
nix/genesis.json          the chain's genesis
nix/pkgs/                 faucet-server and the example game
nix/rocketh-game/         lib.mkRockethGame: a template-tree game's package
nix/tests/vm.nix          the VM test
nix/tests/wired.nix       the Ethernet port's VM test
nix/tests/deploys.nix     the games' deploys on one chain, in a VM
nix/tests/rocketh-game-args/  where mkRockethGame reads a game's hash and toolchain from (evaluation only)
nix/tests/rocketh-game/   a small game mkRockethGame builds with Hardhat and with forge
docs/adr/                 decisions and why
examples/host.nix         a minimal host to start from
legacy/                   the old docker compose setup
```

## License

AGPL-3.0-only, see [LICENSE](LICENSE).
