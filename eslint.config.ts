import { eslintConfig } from '@kitschpatrol/eslint-config'

export default eslintConfig({
	md: {
		overridesEmbeddedScripts: {
			// Code samples in the Electron guide import Electron, which this package doesn't depend on.
			'import/no-unresolved': ['error', { ignore: ['^electron$'] }],
		},
	},
	type: 'lib',
})
