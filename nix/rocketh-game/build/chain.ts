/**
 * The throwaway chain ./deploy.ts deploys into: in this process, with the box's
 * chain id, a block per transaction, and the test mnemonic's accounts funded.
 * It is the one the game's own toolchain brings, since only that is installed
 * in the game's repo (`LAN_TOOLCHAIN`, from ../default.nix). Each is imported
 * only when it is the one asked for.
 */

/** What the build needs of a chain: any EIP-1193 provider. */
export type Provider = {
	request(args: {method: string; params?: unknown[]}): Promise<unknown>;
};

export async function throwawayChain(
	toolchain: string,
	chainId: number,
): Promise<Provider> {
	if (toolchain === 'hardhat')
		return (await import('./chain-hardhat.js')).hardhatChain(chainId);
	if (toolchain === 'forge')
		return (await import('./chain-rocketh.js')).rockethChain(chainId);
	throw new Error(
		`lan-build: LAN_TOOLCHAIN is ${JSON.stringify(toolchain)}, neither "hardhat" nor "forge"`,
	);
}
