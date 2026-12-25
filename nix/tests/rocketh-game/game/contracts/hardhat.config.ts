import type {HardhatUserConfig} from 'hardhat/config';
import HardhatDeploy from 'hardhat-deploy';

// no metadata: see foundry.toml
const metadata = {bytecodeHash: 'none', appendCBOR: false};

const config: HardhatUserConfig = {
	plugins: [HardhatDeploy],
	solidity: {
		profiles: {
			default: {
				version: '0.8.28',
				path: process.env.SOLC_PATH || undefined,
				settings: {evmVersion: 'cancun', metadata},
			},
			production: {
				version: '0.8.28',
				path: process.env.SOLC_PATH || undefined,
				settings: {
					evmVersion: 'cancun',
					metadata,
					optimizer: {enabled: true, runs: 999999},
				},
			},
		},
	},
	paths: {sources: ['src']},
	generateTypedArtifacts: {
		destinations: [{folder: './generated', mode: 'typescript'}],
	},
};
export default config;
