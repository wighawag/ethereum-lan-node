import type {UserConfig} from 'rocketh/types';
import * as deployExtension from '@rocketh/deploy';
import * as readExecuteExtension from '@rocketh/read-execute';

export const config = {
	accounts: {
		deployer: {default: 0},
		// beyond the first 10 accounts, which a box signs for too
		owner: {default: 15},
	},
	data: {},
} as const satisfies UserConfig;

export const extensions = {...deployExtension, ...readExecuteExtension};
export type Extensions = typeof extensions;
export type Accounts = typeof config.accounts;
export type Data = typeof config.data;
