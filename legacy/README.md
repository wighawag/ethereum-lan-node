# The LAN chain

An ethereum node to run on local network, without dependence on the internet.

It includes a blockchain explorer ([blockscout](https://www.blockscout.com/)) with contract verification and wallet connection

We used to run this setup on a Raspberry Pi and we have [doc for that](docs/raspberrypi.md) but due to ipoor availability of ARM docker image for extra feature like blockchain explorer, we recommend using traditional x64 architecture.

We run it on Ubuntu 22.04 but should work anywhere.

We also use it as a dual access point and connected wifi so it can make use of the internet if available

## geth

We run geth in dev mode.

the docker-compose.yml is already setup with the `test test test test test test test test test test test jumk` accounts

Feel free to modifiy to have other accounts

you can run it via

```
docker compose up
```

### NOTE

Note that if you wnat to change the genesis config, after updating genesis.json you'll need to execute `node generate-env.js`

## blockscout

we use blockscout as the blockchain explorer

It used to be included as a submodule (`legacy/blockscout`, wighawag/blockscout at b9115d9945940cfd9d053427c3545a779f250c75); it was removed because the empty folder a submodule leaves in a `github:` source gives the flake a different hash in Nix 2.34 and 2.35. Clone it into `legacy/blockscout` to use this setup. `legacy/AutoHotspot-Installer` (wighawag/AutoHotspot-Installer at 8440c8fb5a76803b5f4f14a71324aff72421511e) was removed with it.

to run it, you have to have geth running first

```
cd blockscout/docker-compose
docker compose -f geth.yml up
```

## have it run on boot

```
sudo ./install.sh
```

this will copy the files in the [install folder](./install). This assumes you are using systemd.
