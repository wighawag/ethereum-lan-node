import {deployScript, artifacts} from '../rocketh/deploy.js';

// `LAN_FIXTURE` breaks one rule of a LAN package at a time: the test
// (../../../default.nix) expects the build to refuse each.
const broken = process.env.LAN_FIXTURE;

export default deployScript(
	async (env) => {
		const {deployer, owner} = env.namedAccounts;
		const token = await env.deploy(
			'Token',
			{account: deployer, artifact: artifacts.Token, args: [owner]},
			{deterministic: broken !== 'nonce-address'},
		);
		const sale = await env.deploy(
			'Sale',
			{account: deployer, artifact: artifacts.Sale, args: [token.address]},
			{deterministic: true},
		);
		const setMinter = {
			account: owner,
			functionName: 'setMinter',
			args: [sale.address],
		} as const;
		if (broken === 'unguarded') await env.execute(token, setMinter);
		else
			await env.execute(token, {
				...setMinter,
				guard: {kind: 'call', functionName: 'minter', equals: sale.address},
			});
	},
	{tags: ['Token', 'Sale']},
);
