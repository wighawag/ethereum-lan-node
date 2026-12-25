/**
 * rocketh's in-process chain (@rocketh/node 0.29 or later, with its optional
 * packages webevm, @webevm/devnode and evm2-wasm), for a game built with forge,
 * which has no chain to run in a node process. It mines each transaction at
 * once.
 *
 * It answers no call at a past block and has no `evm_setAutomine`,
 * `evm_setIntervalMining` or `debug_traceTransaction`, so a deploy script of
 * such a game must do without them.
 */
import {createInProcessChain} from '@rocketh/node/in-process-chain';
import {MNEMONIC, MNEMONIC_ACCOUNTS} from './accounts.js';
import type {Provider} from './chain.js';

export async function rockethChain(chainId: number): Promise<Provider> {
	const chain = await createInProcessChain({
		chainId,
		// as many as a box can sign for: the default is the first 10
		localAccounts: {mnemonic: MNEMONIC, count: MNEMONIC_ACCOUNTS.length},
	});
	return chain.provider as Provider;
}
