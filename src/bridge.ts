import { spawn } from 'node:child_process'
import { isAbsolute } from 'node:path'
import { arrayBuffer } from 'node:stream/consumers'
import { fileURLToPath } from 'node:url'
import { z } from 'zod'

const failure = z.strictObject({
	code: z.enum([
		'access',
		'invalidInput',
		'unsupportedField',
		'unavailable',
		'missing',
		'ambiguous',
		'conflict',
		'uncertain',
		'unexpected',
		'verificationFailed',
		'noImage',
	]),
	createdIdentifier: z.string().optional(),
	domain: z.string().optional(),
	message: z.string(),
	nativeCode: z.number().optional(),
	paths: z.array(z.string()),
})
const errorFrame = z.strictObject({ error: failure, version: z.literal(1) })
const frame = z.strictObject({ value: z.unknown(), version: z.literal(1) })

/** Operation controls. Timeout covers the entire process. */
export type Controls = { signal?: AbortSignal; timeoutMs?: number }
type Details = z.infer<typeof failure>
/**
 * Machine failure. Inspect code before deciding whether to refetch. An
 * uncertain write carries the interruption that caused it as `cause`.
 */
export class CardioError extends Error {
	readonly code: 'cancelled' | 'process' | 'protocol' | 'timeout' | Details['code']
	readonly details: Details | undefined
	constructor(code: CardioError['code'], message: string, details?: Details, cause?: unknown) {
		super(message, cause === undefined ? undefined : { cause })
		this.name = 'CardioError'
		this.code = code
		this.details = details
	}
}

function parse(text: string): unknown {
	try {
		return JSON.parse(text) as unknown
	} catch {
		return undefined
	}
}

function start(executable: string, args: string[]) {
	try {
		return spawn(executable, args, { shell: false })
	} catch (error) {
		// Some failures throw before a child exists, such as an oversized argument list.
		throw new CardioError('process', 'Cannot start the Cardio binary.', undefined, error)
	}
}

function launch(executable: string, args: string[], controls: Controls, writing = false) {
	if (!isAbsolute(executable)) {
		throw new CardioError('process', 'Expected an absolute executable path.')
	}

	if (!z.array(z.string().refine((argument) => !argument.includes('\0'))).safeParse(args).success) {
		throw new CardioError('invalidInput', 'Expected string arguments without NUL characters.')
	}

	if (controls.signal?.aborted) {
		throw new CardioError('cancelled', 'Cancelled.')
	}

	const timeout =
		controls.timeoutMs === undefined ? undefined : AbortSignal.timeout(controls.timeoutMs)
	// The protocol flag frames results as JSON and rules out prompts.
	const child = start(executable, ['--protocol-v1', ...args])
	let diagnostic = ''
	let failed: unknown
	let stopped: 'cancelled' | 'timeout' | undefined
	let escalation: ReturnType<typeof setTimeout> | undefined
	function stop() {
		if (escalation !== undefined || child.exitCode !== null || child.signalCode !== null) {
			return
		}

		child.kill()
		escalation = setTimeout(() => {
			child.kill('SIGKILL')
		}, 500)
	}

	function cancel() {
		stopped = timeout?.aborted ? 'timeout' : 'cancelled'
		stop()
	}

	controls.signal?.addEventListener('abort', cancel, { once: true })
	timeout?.addEventListener('abort', cancel, { once: true })
	child.on('error', (error) => {
		failed ??= error
	})
	child.stdin.on('error', (error) => {
		failed ??= error
	})
	child.stderr.setEncoding('utf8').on('data', (text: string) => {
		diagnostic = (diagnostic + text).slice(-65_536)
	})
	const closed = new Promise<number | undefined>((resolve) => {
		child.once('close', (code) => {
			clearTimeout(escalation)
			controls.signal?.removeEventListener('abort', cancel)
			timeout?.removeEventListener('abort', cancel)
			resolve(code ?? undefined)
		})
	})
	function problem(code: CardioError['code'] = 'protocol') {
		const reason = new CardioError(
			stopped ?? code,
			stopped === undefined
				? 'Check the Cardio binary and protocol version.'
				: 'Operation interrupted.',
			undefined,
			failed,
		)
		return writing && child.pid !== undefined
			? new CardioError(
					'uncertain',
					'Write outcome unknown. Refetch before retrying.',
					undefined,
					reason,
				)
			: reason
	}

	async function check() {
		const status = await closed
		if (status !== 0 && status !== undefined && stopped === undefined) {
			for (const line of diagnostic.split('\n').toReversed()) {
				const result = errorFrame.safeParse(parse(line))
				if (result.success) {
					const { error } = result.data
					throw new CardioError(error.code, error.message, error)
				}
			}
		}

		if (status !== 0 || failed !== undefined || stopped !== undefined) {
			throw problem('process')
		}
	}

	async function cleanup() {
		stop()
		await closed
	}

	return { check, child, cleanup, problem }
}

/** Send `input` as JSON or `text` verbatim on stdin, never both. */
type Request = Controls & { binary?: boolean; input?: unknown; text?: string; writing?: boolean }

/** One child per operation. Check process completion before interpreting stdout. */
export async function run(
	executable: string,
	args: string[],
	options: Request = {},
): Promise<unknown> {
	let body = options.text
	if (options.input !== undefined) {
		try {
			body = JSON.stringify(options.input, (_key, value: unknown) => {
				if (
					value === undefined ||
					typeof value === 'function' ||
					typeof value === 'symbol' ||
					(typeof value === 'number' && !Number.isFinite(value))
				) {
					throw new CardioError('invalidInput', 'Expected JSON values.')
				}

				return value
			})
		} catch {
			throw new CardioError(
				'invalidInput',
				'Expected a serializable mutation without undefined properties.',
			)
		}
	}

	const process = launch(executable, args, options, options.writing)
	try {
		process.child.stdin.end(body)
		let data: Uint8Array
		try {
			data = new Uint8Array(await arrayBuffer(process.child.stdout))
		} catch {
			throw process.problem()
		}

		await process.check()
		if (options.binary) {
			const header = new TextEncoder().encode('CARDIO/1\n')
			if (header.some((byte, index) => data[index] !== byte)) {
				throw process.problem()
			}

			return data.slice(header.length)
		}

		const result = frame.safeParse(parse(new TextDecoder().decode(data)))
		if (!result.success || result.data.value === undefined) {
			throw process.problem()
		}

		return result.data.value
	} finally {
		await process.cleanup()
	}
}

/**
 * Locate the adjacent native executable without consulting PATH. A bundler that
 * relocates this module breaks the lookup, so bundled applications should ship
 * the binary and pass its path to `createClient`.
 */
export function binaryPath() {
	return fileURLToPath(new URL('cardio-swift', import.meta.url))
}
