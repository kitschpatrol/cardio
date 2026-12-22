import { z } from 'zod'
import type { Controls } from './bridge'
import type { Access, Contact, Container, CreateInput, Group, Patch, SavedContact } from './model'
import { binaryPath, CardioError, run } from './bridge'
import { access, account, card, changed, decode, dry, group, receipt } from './model'
export { CardioError } from './bridge'
export type { Controls } from './bridge'
export { clear } from './model'
export type {
	Access,
	Contact,
	Container,
	CreateInput,
	DateComponents,
	DateInput,
	Group,
	Identity,
	InstantMessageAddress,
	Label,
	Labeled,
	Patch,
	PostalAddress,
	SavedContact,
	SocialProfile,
} from './model'

/** Work with source cards instead of unified contacts. */
type Level = { source?: boolean }
/** Include each card's picture as `imageData`. */
type Pictured = { images?: boolean }
/** Include when each card was created and last changed. */
type Stamped = { timestamps?: boolean }
type Mine = Controls & Pictured & Stamped
type Reading = Level & Mine
type Writing = Controls & { dryRun?: boolean }
type Destination = Writing & { container?: string }
type Targeted = Level & Writing
type Exporting = Controls & Level
/**
 * Every filter given must match. `name`, `email` and `phone` use Apple's own
 * lookups: a name from the start of a word, an address or a number whole.
 * `organization` is found anywhere in the organization name. `group`,
 * `container` and `sourcesOf` return source cards. `sourcesOf` gives the one or
 * several behind a single contact.
 */
type Searching = Controls &
	Level &
	Pictured &
	Stamped & {
		container?: string
		email?: string
		group?: string
		ids?: readonly string[]
		limit?: number
		name?: string
		organization?: string
		phone?: string
		sourcesOf?: string
	}

/* eslint-disable unicorn/prefer-smaller-scope -- Module scope keeps these names in the published declarations. */
/** The options of a call that passes none. */
// eslint-disable-next-line ts/no-generated-empty-object-type -- An options object without keys is what is meant.
type None = Record<never, never>
/**
 * An inferred options type skips the usual check for stray keys, so a
 * misspelled option would pass. Bounding the type by itself, with each stray
 * typed as never, brings the check back and leaves the inference alone.
 */
type Only<Shape, O> = Record<Exclude<keyof O, keyof Shape>, never> & Shape
/**
 * Whether a value is certainly given, certainly absent, or only known when the
 * call runs. An untyped value could be either.
 */
type Present<V> = 0 extends 1 & V
	? 'maybe'
	: [V] extends [false | undefined]
		? 'no'
		: false extends V
			? 'maybe'
			: undefined extends V
				? 'maybe'
				: 'yes'
type Given<O, K extends PropertyKey> = K extends keyof O ? Present<O[K]> : 'no'
type Sourced<O> =
	Given<O, 'container' | 'group' | 'source' | 'sourcesOf'> extends infer S
		? 'yes' extends S
			? true
			: 'maybe' extends S
				? boolean
				: false
		: never
type Kind<S extends boolean> = S extends true
	? { containerIdentifier: string; kind: 'source' }
	: { kind: 'unified' }
/**
 * A picture is present only when asked for, and undefined on a card without
 * one.
 */
type Picture<O> =
	Given<O, 'images'> extends infer S
		? S extends 'yes'
			? { imageData: Uint8Array | undefined }
			: S extends 'no'
				? unknown
				: { imageData?: Uint8Array | undefined }
		: never
/**
 * Creation and modification dates are present only when asked for, and
 * undefined where AddressBook has none.
 */
type Stamps<O> =
	Given<O, 'timestamps'> extends infer S
		? S extends 'yes'
			? { creationDate: Date | undefined; modificationDate: Date | undefined }
			: S extends 'no'
				? unknown
				: { creationDate?: Date | undefined; modificationDate?: Date | undefined }
		: never
/**
 * A card as `get` and `search` return it for the options `O`. Each member of a
 * union of options is read on its own.
 */
export type Card<O> = O extends unknown
	? Contact & Kind<Sourced<O>> & Picture<O> & Stamps<O>
	: never
type Dry = z.output<typeof dry>
type Changed = z.output<typeof changed>
/** A dry run validates and reports that alone. */
type Outcome<O, T> = O extends unknown
	? Given<O, 'dryRun'> extends infer S
		? S extends 'yes'
			? Dry
			: S extends 'no'
				? T
				: Dry | T
		: never
	: never
/* eslint-enable unicorn/prefer-smaller-scope */

/**
 * The options each call takes. A record needs every key of its shape and allows
 * no other, so these cannot drift from the types.
 */
const controls: Record<keyof Controls, true> = { signal: true, timeoutMs: true }
const writing: Record<keyof Writing, true> = { ...controls, dryRun: true }
const taken = {
	controls,
	create: { ...writing, container: true } satisfies Record<keyof Destination, true>,
	export: { ...controls, source: true } satisfies Record<keyof Exporting, true>,
	me: { ...controls, images: true, timestamps: true } satisfies Record<keyof Mine, true>,
	reading: {
		...controls,
		images: true,
		source: true,
		timestamps: true,
	} satisfies Record<keyof Reading, true>,
	search: {
		...controls,
		container: true,
		email: true,
		group: true,
		ids: true,
		images: true,
		limit: true,
		name: true,
		organization: true,
		phone: true,
		source: true,
		sourcesOf: true,
		timestamps: true,
	} satisfies Record<keyof Searching, true>,
	targeted: { ...writing, source: true } satisfies Record<keyof Targeted, true>,
	writing,
}
const switches = new Set(['dryRun', 'images', 'source', 'timestamps'])

/**
 * Refuse an option the call does not take, and a switch that is not a boolean.
 * JavaScript callers get no type check, and a misspelled or truthy dryRun would
 * otherwise save for real.
 */
function only(options: Record<string, unknown>, allowed: Record<string, true>) {
	for (const [key, value] of Object.entries(options)) {
		if (!Object.hasOwn(allowed, key)) {
			throw new CardioError('invalidInput', `Unknown option ${key}.`)
		}

		if (value !== undefined && typeof value !== 'boolean' && switches.has(key)) {
			throw new CardioError('invalidInput', `Expected ${key} as a boolean.`)
		}
	}
}

/** Values share stdin one per line, so none may span lines. */
const line = z.string().regex(/^[^\n\v\f\r\u{85}\u{2028}\u{2029}]*$/v)
const identifierLine = line.min(1)
const filters = ['name', 'email', 'phone', 'organization'] as const
const holders = { container: '--container', group: '--group', sourcesOf: '--sources-of' } as const

function scope(options: Level) {
	return options.source === true ? ['--source'] : []
}

function pictures(options: Pictured) {
	return options.images === true ? ['--images'] : []
}

function stamps(options: Stamped) {
	return options.timestamps === true ? ['--timestamps'] : []
}

function sourced(options: Searching) {
	return (
		options.source === true ||
		options.container !== undefined ||
		options.group !== undefined ||
		options.sourcesOf !== undefined
	)
}

function destination(options: Destination) {
	return options.container === undefined ? [] : [`--container=${options.container}`]
}

/**
 * A lone dash tells the binary to read the value from stdin. Search text, names
 * and identifier lists travel there, away from the process list and the
 * argument size limit. The binary drops one trailing line ending, so a value
 * that held a line break of its own would not arrive intact.
 */
function piped(value: unknown, what: string) {
	const result = line.safeParse(value)
	if (!result.success) {
		throw new CardioError('invalidInput', `Expected ${what} as one line of text.`)
	}

	return result.data
}

function pipedList(ids: unknown) {
	const result = z.array(identifierLine).readonly().safeParse(ids)
	if (!result.success) {
		throw new CardioError('invalidInput', 'Expected nonempty identifiers without line breaks.')
	}

	return result.data
}

/**
 * The binary reads one line of stdin per text value in this order, then the
 * identifiers.
 */
function searchRequest(query: string | undefined, options: Searching) {
	const args = [...pictures(options), ...stamps(options), ...scope(options)]
	const lines = query === undefined ? [] : [piped(query, 'the query')]
	for (const key of filters) {
		if (options[key] === undefined) {
			continue
		}

		lines.push(piped(options[key], key))
		args.push(`--${key}=-`)
	}

	// A list can run to hundreds of thousands of identifiers, so it is never spread into a call.
	const ids = options.ids === undefined ? [] : pipedList(options.ids)
	if (options.ids !== undefined) {
		args.push('--id=-')
	}

	for (const key of ['group', 'container', 'sourcesOf'] as const) {
		if (options[key] === undefined) {
			continue
		}

		const value = identifierLine.safeParse(options[key])
		if (!value.success) {
			throw new CardioError('invalidInput', `Expected ${key} as an identifier.`)
		}

		args.push(`${holders[key]}=${value.data}`)
	}

	if (options.limit !== undefined) {
		args.push(`--limit=${String(options.limit)}`)
	}

	if (query !== undefined) {
		args.push('--', '-')
	}

	return { args, text: [...lines, ...ids].map((value) => `${value}\n`).join('') }
}

function settle<T>(schema: z.ZodType<T>) {
	return (value: unknown) => decode(schema, value, true)
}

function input(body: CreateInput | Patch) {
	if (
		!z
			.looseObject({
				imageData: z
					.union([z.instanceof(Uint8Array), z.strictObject({ operation: z.literal('clear') })])
					.optional(),
			})
			.safeParse(body).success
	) {
		throw new CardioError('invalidInput', 'Expected a contact object and Uint8Array image data.')
	}

	return body.imageData instanceof Uint8Array
		? { ...body, imageData: Buffer.from(body.imageData).toString('base64') }
		: body
}

/**
 * Bind a client to an explicit absolute executable path. Use it for tests, and
 * in bundled applications that ship the binary somewhere of their own.
 */
export function createClient(executable: string) {
	async function report<T>(schema: z.ZodType<T>, args: string[], options: Controls) {
		only(options, taken.controls)
		return decode(schema, await run(executable, args, options))
	}

	/** A dry run saves nothing, so its failures are never uncertain. */
	async function write<T>(
		finish: (value: unknown) => T,
		command: string[],
		positional: string[],
		options: Writing,
		request: { input?: unknown; text?: string } = {},
	) {
		const dryRun = options.dryRun === true
		const args = [...command, ...(dryRun ? ['--dry-run'] : []), '--', ...positional]
		const value = await run(executable, args, { ...options, ...request, writing: !dryRun })
		return dryRun ? decode(dry, value) : finish(value)
	}

	async function membership(
		verb: 'add' | 'remove',
		groupId: string,
		id: string,
		options: Targeted,
	) {
		only(options, taken.targeted)
		return write(settle(changed), ['groups', verb, ...scope(options)], [groupId, id], options)
	}

	async function search<const O extends Only<Searching, O> = None>(
		options?: O,
	): Promise<Array<Card<O>>>
	async function search<const O extends Only<Searching, O> = None>(
		query: string,
		options?: O,
	): Promise<Array<Card<O>>>
	async function search(
		...given: [options?: Searching] | [query: string, options?: Searching]
	): Promise<unknown> {
		const [first, second] = given
		const query = typeof first === 'string' ? first : undefined
		const chosen = (typeof first === 'object' ? first : second) ?? {}
		only(chosen, taken.search)
		const request = searchRequest(query, chosen)
		const schema = card(sourced(chosen), chosen.images === true, chosen.timestamps === true)
		const data = await run(executable, ['search', ...request.args], {
			...chosen,
			text: request.text,
		})
		return decode(schema.array(), data)
	}

	const groups = Object.assign(
		async (options: Controls = {}): Promise<Group[]> => report(group.array(), ['groups'], options),
		{
			/** Add a source card to a group in its container, if absent. */
			async add<const O extends Only<Targeted, O> = None>(
				groupId: string,
				id: string,
				options?: O,
			): Promise<Outcome<O, Changed>> {
				return (await membership('add', groupId, id, options ?? {})) as Outcome<O, Changed>
			},
			/** Create a group in the default or given container. */
			async create<const O extends Only<Destination, O> = None>(
				name: string,
				options?: O,
			): Promise<Outcome<O, Group>> {
				const chosen: Destination = options ?? {}
				only(chosen, taken.create)
				return (await write(
					settle(group),
					['groups', 'create', ...destination(chosen)],
					['-'],
					chosen,
					{ text: `${piped(name, 'the name')}\n` },
				)) as Outcome<O, Group>
			},
			/** Delete a group at once and keep its cards. */
			async delete<const O extends Only<Writing, O> = None>(
				id: string,
				options?: O,
			): Promise<Outcome<O, Changed>> {
				const chosen: Writing = options ?? {}
				only(chosen, taken.writing)
				return (await write(settle(changed), ['groups', 'delete'], [id], chosen)) as Outcome<
					O,
					Changed
				>
			},
			/** Remove a source card from a group, if present. */
			async remove<const O extends Only<Targeted, O> = None>(
				groupId: string,
				id: string,
				options?: O,
			): Promise<Outcome<O, Changed>> {
				return (await membership('remove', groupId, id, options ?? {})) as Outcome<O, Changed>
			},
			/** Rename a group. */
			async rename<const O extends Only<Writing, O> = None>(
				id: string,
				name: string,
				options?: O,
			): Promise<Outcome<O, Group>> {
				const chosen: Writing = options ?? {}
				only(chosen, taken.writing)
				return (await write(settle(group), ['groups', 'rename'], [id, '-'], chosen, {
					text: `${piped(name, 'the name')}\n`,
				})) as Outcome<O, Group>
			},
		},
	)

	return {
		/**
		 * Ask macOS for Contacts access and report the result. macOS prompts only
		 * while access is undetermined.
		 */
		async auth(options: Controls = {}): Promise<Access> {
			return report(access, ['auth'], options)
		},
		/** List the containers that hold source cards. */
		async containers(options: Controls = {}): Promise<Container[]> {
			return report(account.array(), ['containers'], options)
		},
		/** Create a card and return the saved source card. */
		async create<const O extends Only<Destination, O> = None>(
			body: CreateInput,
			options?: O,
		): Promise<Outcome<O, SavedContact>> {
			const chosen: Destination = options ?? {}
			only(chosen, taken.create)
			return (await write(receipt, ['create', ...destination(chosen)], [], chosen, {
				input: input(body),
			})) as Outcome<O, SavedContact>
		},
		/** Delete one card at once. Pass `dryRun` to rehearse. */
		async delete<const O extends Only<Targeted, O> = None>(
			id: string,
			options?: O,
		): Promise<Outcome<O, Changed>> {
			const chosen: Targeted = options ?? {}
			only(chosen, taken.targeted)
			return (await write(settle(changed), ['delete', ...scope(chosen)], [id], chosen)) as Outcome<
				O,
				Changed
			>
		},
		/** Write one or more cards as native vCard bytes. */
		async export(ids: readonly string[], options: Exporting = {}): Promise<Uint8Array> {
			only(options, taken.export)
			return decode(
				z.instanceof(Uint8Array),
				await run(executable, ['export', ...scope(options), '--', '-'], {
					...options,
					binary: true,
					text: pipedList(ids)
						.map((id) => `${id}\n`)
						.join(''),
				}),
			)
		},
		/**
		 * Fetch one whole card by its exact identifier. A missing identifier
		 * rejects.
		 */
		async get<const O extends Only<Reading, O> = None>(id: string, options?: O): Promise<Card<O>> {
			const chosen: Reading = options ?? {}
			only(chosen, taken.reading)
			const schema = card(
				chosen.source === true,
				chosen.images === true,
				chosen.timestamps === true,
			)
			return decode(
				schema,
				await run(
					executable,
					['get', ...pictures(chosen), ...stamps(chosen), ...scope(chosen), '--', id],
					chosen,
				),
			) as Card<O>
		},
		/** List groups across containers. Its methods change them. */
		groups,
		/** Read the unified Me card. Returns undefined if none is set. */
		async me<const O extends Only<Mine, O> = None>(
			options?: O,
		): Promise<(Contact & Kind<false> & Picture<O> & Stamps<O>) | undefined> {
			const chosen: Mine = options ?? {}
			only(chosen, taken.me)
			const schema = card(false, chosen.images === true, chosen.timestamps === true)
			const data = await run(executable, ['me', ...pictures(chosen), ...stamps(chosen)], chosen)
			return data === null
				? undefined
				: (decode(schema, data) as Contact & Kind<false> & Picture<O> & Stamps<O>)
		},
		/**
		 * Find contacts and return each one whole, sorted by identifier. The text
		 * is looked for anywhere on a card, and every option narrows the result
		 * further. With neither, every contact comes back.
		 */
		search,
		/**
		 * Change only the given properties of one card and return the saved source
		 * card.
		 */
		async update<const O extends Only<Targeted, O> = None>(
			id: string,
			patch: Patch,
			options?: O,
		): Promise<Outcome<O, SavedContact>> {
			const chosen: Targeted = options ?? {}
			only(chosen, taken.targeted)
			return (await write(receipt, ['update', ...scope(chosen)], [id], chosen, {
				input: input(patch),
			})) as Outcome<O, SavedContact>
		},
	}
}

/** Lazy client using the adjacent packaged executable. */
export const cardio: ReturnType<typeof createClient> = createClient(binaryPath())
