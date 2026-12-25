/**
 * Hardhat's in-process network, for a game built with Hardhat (`hardhat run`
 * runs this).
 *
 * INSTANT MINING AND AN AUTOMATIC GAS PRICE are forced, since the `default`
 * network differs across the template tree.
 */
import {network} from 'hardhat';
import type {Provider} from './chain.js';

export async function hardhatChain(chainId: number): Promise<Provider> {
	const connection = await network.connect({
		network: 'default',
		override: {
			chainId,
			mining: {auto: true, interval: 0},
			gasPrice: 'auto',
		},
	});
	return connection.provider as Provider;
}
