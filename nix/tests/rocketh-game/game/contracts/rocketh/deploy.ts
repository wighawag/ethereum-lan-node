import {setupDeployScripts} from 'rocketh';
import {
	type Accounts,
	type Data,
	type Extensions,
	extensions,
} from './config.js';
import {withGuardRecording} from './guard-recording.js';

export * as artifacts from '../generated/artifacts/index.js';
export const {deployScript} = setupDeployScripts<Extensions, Accounts, Data>(
	withGuardRecording(extensions),
);
