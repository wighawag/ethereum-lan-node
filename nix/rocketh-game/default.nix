# A game from wighawag's template tree (jolly-roger and everything built on it:
# rocketh in contracts/, with Hardhat or forge, SvelteKit in web/), packaged for
# this box in the shape nix/games.nix expects:
#
#   $out/web/              the SvelteKit static build
#   $out/bin/<deployBin>   puts the contracts on the box's chain, idempotently
#   passthru.lan           how the box should run it (no server: the game is
#                          the chain plus the page)
#
# Used from the game's own flake, as `lib.mkRockethGame pkgs {...}` (see the
# flake, and "A game from the template tree" in README.md). The game's repo
# carries only that call and its own values; everything below lives here, so a
# fix reaches every game with a flake update instead of a template cascade.
#
# Built with NO network, like every Nix build, which is the point: nothing the
# game needs at play time may come from the internet either.
#
# - The toolchain is the repo's: Hardhat when contracts/ holds a hardhat.config,
#   forge when it holds a foundry.toml (`toolchain` below decides when it holds
#   both).
# - Solidity: either would download solc; it is given the official build
#   instead: the same compiler, so the same bytecode. Hardhat gets the WASM one
#   (SOLC_PATH, which the repo's contracts/hardhat.config.ts passes as the
#   compiler `path`), forge the native Linux one (FOUNDRY_SOLC, its own
#   setting), since it runs solc as a program.
# - Addresses: the contracts are deployed at BUILD time into a throwaway chain
#   with the box's chain id (./build/deploy.ts, copied into the repo's
#   contracts/scripts/lan-build/ for the build). Every one goes through the
#   CREATE2 factory the box's genesis predeploys, so the box gets the same
#   addresses; the web app is built with them, and the deploy command replays
#   the recorded transactions on the box (./deploy.sh).
# - URLs: ./env.lan (unless the repo has its own web/.env.lan) names only
#   same-host urls (`//:8545`, the faucet at `//:34010`), so one build works on
#   the hotspot, on a venue network and by name.
#
# WHAT THE REPO MUST STILL CARRY, because nothing outside it can supply it:
# - with Hardhat, `path: process.env.SOLC_PATH || undefined` on each solc
#   profile of contracts/hardhat.config.ts (hardhat has no other way to take a
#   compiler it did not download);
# - with forge, a `production` profile and a pinned solc version in
#   contracts/foundry.toml, and in contracts/package.json what compiles and
#   deploys without Hardhat: "Building with forge" in README.md lists it;
# - `withGuardRecording(extensions)` in contracts/rocketh/deploy.ts, with
#   contracts/rocketh/guard-recording.ts, so a guarded `execute` reports its
#   guard to ./build/record.ts (deploy scripts take `execute` from there, so
#   wrapping it here is not enough);
# - deploy scripts that deploy with `deterministic: true` and guard every other
#   transaction: ./build/replayable.ts refuses the build otherwise, and says
#   which transaction.
{
  # The repo, and the revision the web build is named after.
  src,
  rev ? "unknown",
  # THE GAME'S OWN VALUES, as plain data and no Nix. The hash is alone in a
  # file, since it changes with every lockfile change; the others are read from
  # the `"lan"` field of the repo's root package.json:
  #
  #   "lan": {
  #     "preBuild": "pnpm --filter ./circuits exec tsc",
  #     "deployBin": "duel-deploy"
  #   }
  #
  # An argument given here wins over the file, and over the field for the
  # other values (a host may override one); a `"lan".pnpmDepsHash` is refused
  # whatever is passed.
  #
  # pnpmDepsHash (REQUIRED): fetchPnpmDeps' hash of the packages the repo's
  # pnpm-lock.yaml names, read from nix/pnpm-deps.hash (one line). After any
  # lockfile change, write sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=
  # there and run `nix build git+file://$PWD#lan.pnpmDeps`, which fails with the
  # right value. Do not rely on a build passing: Nix trusts a hash it has
  # already seen, so a stale hash can quietly get another repo's packages. A
  # `"lan".pnpmDepsHash`, where it used to be, is refused, so that a stale one
  # never hides.
  pnpmDepsHash ? null,
  # Default: the root package.json's "name"; the package is "<name>-lan".
  name ? null,
  # Defaults: web/src/web-config.json's "title" and "description".
  title ? null,
  description ? null,
  # What the box runs to deploy. Default: "<name>-deploy".
  deployBin ? null,
  # "hardhat" or "forge": what compiles the contracts and gives the build its
  # throwaway chain. Default: the one whose config contracts/ holds
  # (hardhat.config.* or foundry.toml). Needed only when it holds both, which is
  # refused otherwise; naming one whose config is not there is refused too.
  toolchain ? null,
  # The official solc build, which must be the version the repo's config
  # compiles with: {"version": "0.8.28+commit.7893614a", "hash": "sha256-..."}.
  # The hash is of the build the toolchain runs, so it changes with it: the
  # sha256 in https://binaries.soliditylang.org/wasm/list.json for Hardhat, in
  # https://binaries.soliditylang.org/linux-amd64/list.json for forge, as an SRI
  # hash (nix hash convert --hash-algo sha256 --to sri <hex>). Default: 0.8.28.
  solc ? null,
  # Shell, run from the repo root before the contracts are compiled (what they
  # or the web app need built first). Default: nothing.
  preBuild ? null,
  # Shell, run from the repo root after the contracts are deployed and exported
  # (web/src/lib/deployments.ts written, the contracts' dist/ built) and before
  # the web app is built: what needs the addresses, other than the web app (a
  # second export of the same records, workspaces built from them). Default:
  # nothing.
  preWebBuild ? null,
  # A file holding the hash of the box's block 0 (the flake's `genesis-hash`,
  # which lib.mkRockethGame passes). The build's throwaway chain has a genesis
  # of its own, different at every build, and the app keys what it stores by
  # this hash while an indexer refuses a node whose block 0 is not the one its
  # records name ("this provider is serving a different chain"), so the
  # records are given the box's (./build/deploy.ts), and the deploy command
  # checks the box's chain against it. Null: the records keep the build's.
  genesisHash ? null,
  lib,
  stdenv,
  fetchurl,
  nodejs_24,
  pnpm_10,
  pnpm_11,
  fetchPnpmDeps,
  pnpmConfigHook,
  writeShellApplication,
  runCommand,
  foundry,
  jq,
  autoPatchelfHook,
}: let
  webConfig = lib.importJSON "${src}/web/src/web-config.json";
  packageJson = lib.importJSON "${src}/package.json";
  # The pnpm major the repo pins (packageManager): a tree still on pnpm 10
  # keeps pnpm 10 (pnpm 11 ignores its onlyBuiltDependencies and refuses its
  # lockfile's fresh packages), anything else gets pnpm 11.
  onPnpm10 = lib.hasPrefix "pnpm@10." (packageJson.packageManager or "");
  pnpm =
    if onPnpm10
    then pnpm_10
    else pnpm_11;
  # fetchPnpmDeps refuses fetcherVersion 3 with pnpm 11; a pnpm 10 tree keeps
  # 3, so its pnpmDepsHash does not change.
  fetcherVersion =
    if onPnpm10
    then 3
    else 5;
  # The argument when given, else the package.json "lan" field's, else null.
  fromRepo = packageJson.lan or {};
  value = arg: field:
    if arg != null
    then arg
    else fromRepo.${field} or null;
  # The hash: the argument, else nix/pnpm-deps.hash. Never the package.json
  # field it used to be read from: one left there is refused.
  hashFile = "${src}/nix/pnpm-deps.hash";
  hash' =
    if fromRepo ? pnpmDepsHash
    then
      throw (
        "${packageJson.name}: package.json's \"lan\".pnpmDepsHash is no longer read. "
        + "Move its value to nix/pnpm-deps.hash (one line) and remove the field."
      )
    else if pnpmDepsHash != null
    then pnpmDepsHash
    else if builtins.pathExists hashFile
    then lib.trim (builtins.readFile hashFile)
    else
      throw (
        "${packageJson.name}: no pnpmDepsHash. Write sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA= "
        + "to nix/pnpm-deps.hash, `git add` it (a git+file source sees only what git tracks), "
        + "and run `nix build git+file://$PWD#lan.pnpmDeps`, which fails with the right value."
      );
  name' = value name "name";
  title' = value title "title";
  description' = value description "description";
  deployBin' = value deployBin "deployBin";
  solc' = value solc "solc";
  toolchainArg = value toolchain "toolchain";
  preBuild' =
    if value preBuild "preBuild" != null
    then value preBuild "preBuild"
    else "";
  preWebBuild' =
    if value preWebBuild "preWebBuild" != null
    then value preWebBuild "preWebBuild"
    else "";
  pname =
    if name' != null
    then name'
    else packageJson.name;
  deployCommand =
    if deployBin' != null
    then deployBin'
    else "${pname}-deploy";

  # The toolchain: what contracts/ holds a config for, unless the game says.
  contractsHas = file: builtins.pathExists "${src}/contracts/${file}";
  configs = {
    hardhat = builtins.any contractsHas (map (ext: "hardhat.config.${ext}") ["ts" "mts" "cts" "js" "mjs" "cjs"]);
    forge = contractsHas "foundry.toml";
  };
  toolchain' =
    if toolchainArg != null
    then
      if !(configs ? ${toolchainArg})
      then throw "${packageJson.name}: the toolchain is \"hardhat\" or \"forge\", not \"${toolchainArg}\"."
      else if !configs.${toolchainArg}
      then throw "${packageJson.name}: the toolchain is said to be ${toolchainArg}, but contracts/ holds no ${configName.${toolchainArg}}."
      else toolchainArg
    else if configs.hardhat && configs.forge
    then
      throw (
        "${packageJson.name}: contracts/ holds both a hardhat.config and a foundry.toml. "
        + "Say which one builds the game, with \"toolchain\": \"hardhat\" or \"forge\" in package.json's \"lan\" field."
      )
    else if configs.hardhat
    then "hardhat"
    else if configs.forge
    then "forge"
    else
      throw (
        "${packageJson.name}: contracts/ holds neither a hardhat.config nor a foundry.toml "
        + "(a git+file source sees only what git tracks)."
      );
  configName = {
    hardhat = "hardhat.config";
    forge = "foundry.toml";
  };
  withForge = toolchain' == "forge";

  # The official solc build (https://binaries.soliditylang.org, whose sha256 the
  # hash is), of the version in the repo's config: a repo that compiles with
  # another one says so with `solc`.
  solcBuild =
    if solc' != null
    then solc'
    else {
      version = "0.8.28+commit.7893614a";
      hash =
        if withForge
        then "sha256-mg+34NssBkHbrhxcxkXcaGggyDr1FiJquxwKL3ZjbyU="
        else "sha256-cu9YCm7FlDEwAo5SlDE/JOlDVSCsyJ+Mnb/QE52a4UY=";
    };
  # "0.8.28" of "0.8.28+commit.7893614a": what a config names.
  solcVersion = lib.head (lib.splitString "+" solcBuild.version);
  # Hardhat's: the WASM build, the same compiler as the native build hardhat
  # would download, with nothing to patch. (The native build wants /lib64's
  # loader, and once patched, hardhat's binary-or-wasm sniffing takes it for
  # text.)
  soljson = fetchurl {
    url = "https://binaries.soliditylang.org/wasm/soljson-v${solcBuild.version}.js";
    inherit (solcBuild) hash;
  };
  # forge's: the native build, which forge runs as a program (it refuses the
  # WASM one), with its loader patched where it has one.
  solcNative = stdenv.mkDerivation {
    pname = "solc-linux-amd64";
    inherit (solcBuild) version;
    src = fetchurl {
      url = "https://binaries.soliditylang.org/linux-amd64/solc-linux-amd64-v${solcBuild.version}";
      inherit (solcBuild) hash;
    };
    dontUnpack = true;
    dontStrip = true;
    nativeBuildInputs = [autoPatchelfHook];
    buildInputs = [stdenv.cc.cc.lib];
    installPhase = "install -Dm755 $src $out/bin/solc";
    doInstallCheck = true;
    installCheckPhase = "$out/bin/solc --version | grep -F 'Version: ${solcBuild.version}'";
  };

  # forge only warns about a profile that is not there, and compiles with the
  # default one: other bytecode, so other addresses.
  foundryToml = lib.importTOML "${src}/contracts/foundry.toml";
  compileWithForge =
    if !(foundryToml ? profile.production)
    then throw "${packageJson.name}: contracts/foundry.toml has no [profile.production] of its own (one from a file it `extends` is not seen), which the contracts are built with."
    else ''
      export FOUNDRY_PROFILE=production
      # FOUNDRY_SOLC wins over the version foundry.toml names, so another one
      # would compile without a word: compare them.
      wanted=$(env -u FOUNDRY_SOLC ${foundry}/bin/forge config --json | node -p 'JSON.parse(fs.readFileSync(0, "utf8")).solc')
      if [ "$wanted" != "${solcVersion}" ]; then
        echo "${pname}: contracts/foundry.toml pins solc $wanted, and this build is given ${solcVersion}. Pin the version (solc_version) and, when it is not the default 0.8.28, name its native build in package.json's \"lan\".solc." >&2
        exit 1
      fi
      ${foundry}/bin/forge build --skip test --skip script
      pnpm exec rocketh-forge artifacts
    '';
  # Per toolchain: compile the contracts with the production profile, and run a
  # script of theirs.
  compile =
    if withForge
    then compileWithForge
    else "pnpm exec hardhat compile --build-profile production";
  runDeploy =
    if withForge
    then "pnpm exec tsx"
    else "pnpm exec hardhat run --build-profile production";
  runExport =
    if withForge
    then "pnpm exec tsx"
    else "pnpm exec hardhat run";

  # The deploy needs `cast` alone: copied out of foundry, it is 90 MB instead
  # of foundry's 370 (forge, anvil, chisel...), which matters when the closure
  # is copied to the box over an event's network.
  cast = runCommand "cast-${foundry.version}" {} ''
    install -Dm755 ${foundry}/bin/cast $out/bin/cast
  '';

  # The box's chain id, from the genesis it runs.
  chainId = (lib.importJSON ../genesis.json).config.chainId;

  deploy = writeShellApplication {
    name = "${deployCommand}-unwrapped";
    runtimeInputs = [cast jq];
    text = builtins.readFile ./deploy.sh;
  };
in
  stdenv.mkDerivation (finalAttrs: {
    pname = "${pname}-lan";
    version = "0.0.0";
    inherit src;

    nativeBuildInputs = [nodejs_24 pnpm pnpmConfigHook] ++ lib.optional withForge foundry;

    pnpmDeps = fetchPnpmDeps {
      inherit (finalAttrs) pname version src;
      inherit pnpm fetcherVersion;
      hash = hash';
    };

    env =
      {
        LAN_CHAIN_ID = toString chainId;
        LAN_TOOLCHAIN = toolchain';
        # package.json pins a pnpm (packageManager), which pnpm would otherwise
        # try to download to run itself as; the one nixpkgs gives has the same
        # major (see `pnpm` above).
        npm_config_manage_package_manager_versions = "false";
      }
      // (
        if withForge
        then {
          FOUNDRY_SOLC = "${solcNative}/bin/solc";
          FOUNDRY_OFFLINE = "true";
        }
        else {
          SOLC_PATH = "${soljson}";
          HARDHAT_DISABLE_TELEMETRY_PROMPT = "true";
        }
      );

    preBuild = preBuild';
    preWebBuild = preWebBuild';

    buildPhase = ''
      export HOME=$TMPDIR
      ${lib.optionalString (genesisHash != null) "export LAN_GENESIS_HASH=$(cat ${genesisHash})"}
      # The same setting for a pnpm that a package.json script runs (`"build":
      # "... && pnpm build:bundle"`): `pnpm run` hands its scripts this
      # variable EMPTY, which reads as the default (true), so the inner pnpm
      # tries to download the pinned version and fails with no network. A user
      # .npmrc reaches every pnpm.
      echo "manage-package-manager-versions=false" >> $HOME/.npmrc
      runHook preBuild

      # The same-host urls, unless the game has its own.
      [ -e web/.env.lan ] || install -m644 ${./env.lan} web/.env.lan

      # The contracts, deployed into a throwaway chain with the box's chain id;
      # the transactions are kept for the deploy command, the records exported
      # to the app with the box's chain described (a chain no public list
      # knows, so the repo's rocketh config need not name it).
      pushd contracts
      mkdir -p scripts
      cp -r ${./build} scripts/lan-build
      chmod -R u+w scripts/lan-build
      ${compile}
      LAN_TRANSACTIONS=$TMPDIR/lan.transactions.json \
        ${runDeploy} scripts/lan-build/deploy.ts
      LAN_EXPORT_TS=../web/src/lib/deployments.ts \
        ${runExport} scripts/lan-build/export.ts
      # Gone before tsc, which compiles scripts/ into the package's JS.
      rm -r scripts/lan-build
      # The package's JS (dist/), which the web app may import: with/embedded-
      # chain's offline demo runs the deploy scripts in the browser.
      pnpm exec tsc
      popd

      runHook preWebBuild

      pushd web
      # The web config names the build after `git rev-parse`, falling back to a
      # timestamp that each build process computes differently, and then the
      # prerendered HTML names another build than its JS and never hydrates (as
      # found in conquest-demo's nix/lan.nix). There is no git here: pin it.
      # On SvelteKit 3 the tree's config (web/kit.config.ts) reads this
      # variable before git; a tree still on SvelteKit 2 keeps its
      # svelte.config.js, which has no such read, so its fallback line is
      # replaced as before.
      export SVELTEKIT_VERSION_NAME="${rev}"
      if [ -e svelte.config.js ]; then
        substituteInPlace svelte.config.js \
          --replace-fail 'let VERSION = `timestamp_''${Date.now()}`;' 'let VERSION = "${rev}";'
      fi
      # PWA icons: cosmetic on a LAN (no service worker over plain http).
      pnpm generate-pwa-icons || echo "${pname}: pwa icons skipped"
      pnpm exec svelte-kit sync
      pnpm exec vite build --mode lan
      popd
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall
      mkdir -p $out/bin $out/share/${pname}
      cp -r web/build $out/web
      cp $TMPDIR/lan.transactions.json $out/share/${pname}/
      cat > $out/bin/${deployCommand} <<EOF
      #!${stdenv.shell}
      export TRANSACTIONS=$out/share/${pname}/lan.transactions.json
      export NAME=${deployCommand}
      exec ${deploy}/bin/${deployCommand}-unwrapped "\$@"
      EOF
      chmod +x $out/bin/${deployCommand}
      runHook postInstall
    '';

    passthru.lan = {
      title =
        if title' != null
        then title'
        else webConfig.title;
      description =
        if description' != null
        then description'
        else webConfig.description;
      # SvelteKit's SPA shell for routes that were not prerendered.
      fallback = "/404.html";
      deploy.bin = deployCommand;
    };

    meta = {
      # The repo's own, from package.json, when it declares one.
      license = lib.optionals (packageJson ? license) [(lib.getLicenseFromSpdxId packageJson.license)];
      platforms = ["x86_64-linux"];
    };
  })
