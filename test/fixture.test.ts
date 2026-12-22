import { execFileSync, spawnSync } from 'node:child_process'
import { mkdtemp, readFile, rm } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'
import { afterEach, beforeEach, expect, expectTypeOf, it, vi } from 'vitest'
import type {
	Card,
	Contact,
	CreateInput,
	DateComponents,
	InstantMessageAddress,
	PostalAddress,
	SavedContact,
	SocialProfile,
} from '../src'
import { clear, createClient } from '../src'

const binary = resolve('native/cardio-swift/.build/debug/FixtureCLI')
const shipping = resolve('native/cardio-swift/.build/debug/cardio-swift')
const client = createClient(binary)
const text = { encoding: 'utf8' } as const
const helpEntry = /^ {2}[\-<]/v
const helpBeside = / {2,}\S/v
const helpBelow = /^ {20,}\S/v
const png =
	'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='
/** The card every fresh fixture holds. */
const hildaur = {
	displayName: 'Hildaur Neilsen',
	familyName: 'Neilsen',
	givenName: 'Hildaur',
	identifier: 'hildaur',
	kind: 'unified',
}
let directory: string
beforeEach(async () => {
	vi.stubEnv('CARDIO_FORBID_LIVE', '1')
	vi.stubEnv('CARDIO_FIXTURE_FILE', undefined)
	directory = await mkdtemp(join(tmpdir(), 'cardio test '))
})
afterEach(async () => {
	vi.unstubAllEnvs()
	await rm(directory, { force: true, recursive: true })
})

/** Keep the fixture's state between processes for the rest of a test. */
function persist() {
	const file = join(directory, 'state')
	vi.stubEnv('CARDIO_FIXTURE_FILE', file)
	return file
}

function print(...args: string[]) {
	return execFileSync(binary, args, text)
}

function found(...args: string[]) {
	return execFileSync('jq', ['-c', 'map(.identifier)'], {
		...text,
		input: print('search', ...args, '--json'),
	}).trim()
}

it('runs shipping help without constructing a store', () => {
	const help = execFileSync(shipping, ['--help'], text)
	expect(help).toContain('Start with `cardio auth`')
	for (const section of ['CONTACT', 'GROUP AND CONTAINER', 'ACCESS']) {
		expect(help).toContain(`${section} SUBCOMMANDS:`)
	}

	const commands = Array.from(
		help.matchAll(/^ {2}(?<name>[a-z]+) {2,}/gmv),
		(match) => match.groups?.name,
	)
	expect(commands).toEqual([
		'search',
		'get',
		'me',
		'create',
		'update',
		'delete',
		'export',
		'groups',
		'containers',
		'auth',
	])
	expect(execFileSync(shipping, ['groups', 'add', '-h'], text)).toContain('<group> <contact>')
})
it('explains every argument and option', () => {
	const commands = [
		'search',
		'get',
		'me',
		'create',
		'update',
		'delete',
		'export',
		'groups',
		'containers',
		'auth',
		...['create', 'rename', 'delete', 'add', 'remove'].map((verb) => `groups ${verb}`),
	]
	const unexplained = []
	for (const command of commands) {
		const lines = execFileSync(shipping, [...command.split(' '), '--help'], text).split('\n')
		for (const [index, entry] of lines.entries()) {
			// An entry is an option or argument indented by two spaces. Its help sits
			// on the same line, or on the next when the name runs long.
			const explained = helpBeside.test(entry.trimStart()) || helpBelow.test(lines[index + 1] ?? '')
			if (!explained && helpEntry.test(entry)) {
				unexplained.push(`${command}: ${entry.trim()}`)
			}
		}
	}

	expect(unexplained).toEqual([])
})
it('matches the Swift contract through shell and SDK', async () => {
	const output = print('search', 'Neilsen', '--json')
	expect(JSON.parse(output)).toMatchObject([hildaur])
	expect(execFileSync('jq', ['-r', '.[].identifier'], { ...text, input: output }).trim()).toBe(
		'hildaur',
	)
	expect(await client.auth()).toBe('authorized')
	// A search returns whole cards, with every property present.
	const [card] = await client.search('neilsen')
	expectTypeOf(card?.kind).toEqualTypeOf<'unified' | undefined>()
	expect(card).toMatchObject({
		...hildaur,
		contactType: 'person',
		emailAddresses: [{ label: 'Project desk', value: 'hildaur@example.org' }],
		postalAddresses: [],
	})
	expect(card).toHaveProperty('organizationName', undefined)
	expect(card).not.toHaveProperty('imageData')
	expect(await client.search()).toMatchObject([hildaur])
	// An identifier is one more filter, so an unknown one is simply absent.
	const [source] = await client.search({ ids: ['hildaur', 'absent', 'hildaur'], source: true })
	expectTypeOf(source?.containerIdentifier).toEqualTypeOf<string | undefined>()
	expect(source).toMatchObject({
		containerIdentifier: 'local',
		identifier: 'hildaur',
		kind: 'source',
	})
	expect(await client.search({ ids: ['absent'] })).toEqual([])
	expect(await client.search({ ids: [] })).toEqual([])
	expect(await client.search({ ids: 'hildaur '.repeat(5000).trim().split(' ') })).toHaveLength(1)
	expect(await client.search('absent')).toEqual([])
	expect(await client.search('--help')).toEqual([])
	// One card by its exact identifier is an object, in the shell as in the SDK.
	const one = await client.get('hildaur', { source: true })
	expectTypeOf(one.containerIdentifier).toEqualTypeOf<string>()
	expect(one).toMatchObject({ ...hildaur, containerIdentifier: 'local', kind: 'source' })
	expect(JSON.parse(print('get', 'hildaur', '--json'))).toMatchObject(hildaur)
	const pictured = await client.get('hildaur', { images: true })
	expectTypeOf(pictured).toEqualTypeOf<Card<{ images: true }>>()
	expectTypeOf(pictured.imageData).toEqualTypeOf<Uint8Array | undefined>()
	expect(pictured).toHaveProperty('imageData', undefined)
	expect(pictured).not.toHaveProperty('creationDate')
	// Dates come from AddressBook, only when asked for.
	const stamped = await client.get('hildaur', { timestamps: true })
	expectTypeOf(stamped.creationDate).toEqualTypeOf<Date | undefined>()
	expect(stamped.creationDate).toEqual(new Date('2009-10-15T23:12:48Z'))
	expect(stamped.modificationDate).toEqual(new Date('2024-08-29T13:53:51Z'))
	const [listed] = await client.search({ timestamps: true })
	expect(listed?.modificationDate).toEqual(stamped.modificationDate)
	expect(JSON.parse(print('get', 'hildaur', '--timestamps', '--json'))).toMatchObject({
		creationDate: '2009-10-15T23:12:48Z',
	})
	expect(print('get', 'hildaur', '--timestamps')).toContain(
		'modificationDate  2024-08-29T13:53:51Z',
	)
	await expect(client.get('absent')).rejects.toMatchObject({ code: 'missing' })
	await expect(client.get('neilsen')).rejects.toMatchObject({ code: 'missing' })
	expect(await client.me()).toBeUndefined()
	expect(print('me', '--json').trim()).toBe('null')
	expect(await client.containers()).toContainEqual(
		expect.objectContaining({ isDefault: true, type: 'local' }),
	)
	await expect(client.export([])).rejects.toMatchObject({ code: 'invalidInput' })
	await expect(client.search({ limit: 0 })).rejects.toMatchObject({ code: 'invalidInput' })
	await expect(client.search({ name: '' })).rejects.toMatchObject({ code: 'invalidInput' })
	await expect(client.search('  ')).rejects.toMatchObject({ code: 'invalidInput' })
})
it('finds text anywhere on a card, or in one named field', async () => {
	persist()
	const created = await client.create({
		emailAddresses: [{ label: 'work', value: 'zoe@example.org' }],
		familyName: 'Baker',
		givenName: 'Zoë',
		jobTitle: 'Director',
		organizationName: 'Studio North',
		phoneNumbers: [{ value: '+1 (202) 555-0101' }],
		postalAddresses: [{ value: { city: 'Portland', street: '2 Main' } }],
	})
	const id = created.identifier
	const only = JSON.stringify([id])
	// Case and accents are ignored, and every word must appear somewhere.
	for (const query of ['zoe', 'BAKER', 'direct', 'portland', 'north zoë']) {
		expect([query, found(query)]).toEqual([query, only])
		const matches = await client.search(query)
		expect(matches.map((match) => match.identifier)).toEqual([id])
	}

	// Words given apart are one query, so the shell needs no quotes.
	expect(found('zoe', 'north')).toBe(only)
	expect(found('hildaur', 'neilsen')).toBe('["hildaur"]')
	expect(found('zoe', 'neilsen')).toBe('[]')
	expect(found('example.org')).toBe(JSON.stringify(['hildaur', id]))
	// A phone number matches on its digits, however either side is punctuated.
	for (const number of ['2025550101', '202.555.0101', '555-0101']) {
		expect([number, found(number)]).toEqual([number, only])
	}

	// Labels and kinds are not text to find.
	for (const word of ['work', 'person', 'unified']) {
		expect([word, found(word)]).toEqual([word, '[]'])
	}

	// A whole identifier finds its card, as get would. Part of one does not.
	expect(found(id)).toBe(only)
	expect(found(id.slice(0, -1))).toBe('[]')
	const pasted = await client.search(id)
	expect(pasted.map((match) => match.identifier)).toEqual([id])

	// A name is looked up from the start of a word. An address and a number are
	// looked up whole. Partial text is what the free search is for.
	expect(found('--name', 'bak')).toBe(only)
	expect(found('--name', 'ake')).toBe('[]')
	expect(found('--name', 'studio')).toBe('[]')
	expect(found('--email', 'ZOE@example.org')).toBe(only)
	expect(found('--email', 'zoe')).toBe('[]')
	expect(found('--phone', '202.555.0101')).toBe(only)
	expect(found('--phone', '0101')).toBe('[]')
	expect(found('--organization', 'studio')).toBe(only)
	// Every filter given must match.
	expect(found('portland', '--name', 'zoe', '--organization', 'north')).toBe(only)
	expect(found('portland', '--name', 'hildaur')).toBe('[]')
	const narrowed = await client.search('portland', {
		email: 'zoe@example.org',
		organization: 'north',
	})
	expect(narrowed.map((match) => match.identifier)).toEqual([id])
	expect(await client.search({ name: 'studio' })).toEqual([])
	expect(await client.search('example.org', { limit: 1 })).toMatchObject([
		{ identifier: 'hildaur' },
	])
})

it('narrows by holders and returns source cards for them', async () => {
	// A container and a group hold source cards, and so does one contact.
	const held = await client.search({ container: 'local' })
	expectTypeOf(held).items.toHaveProperty('containerIdentifier').toEqualTypeOf<string>()
	expect(held).toMatchObject([
		{ containerIdentifier: 'local', identifier: 'hildaur', kind: 'source' },
	])
	expect(await client.search({ container: 'remote' })).toEqual([])
	await expect(client.search({ container: 'absent' })).rejects.toMatchObject({ code: 'missing' })
	await expect(client.search({ group: 'absent' })).rejects.toMatchObject({ code: 'missing' })
	const behind = await client.search({ sourcesOf: 'hildaur' })
	expectTypeOf(behind).items.toHaveProperty('kind').toEqualTypeOf<'source'>()
	expect(behind).toMatchObject([{ ...hildaur, containerIdentifier: 'local', kind: 'source' }])
	await expect(client.search({ sourcesOf: 'absent' })).rejects.toMatchObject({ code: 'missing' })
	expect(await client.search({ container: 'local', sourcesOf: 'hildaur' })).toHaveLength(1)
	expect(await client.search({ container: 'remote', sourcesOf: 'hildaur' })).toEqual([])
	expect(await client.search('neilsen', { ids: ['hildaur'] })).toHaveLength(1)
	expect(await client.search('absent', { ids: ['hildaur'] })).toEqual([])
	// An unknown holder fails even when no identifier could match.
	await expect(client.search({ container: 'absent', ids: [] })).rejects.toMatchObject({
		code: 'missing',
	})
	expect(await client.search({ limit: 1, source: true })).toMatchObject([
		{ containerIdentifier: 'local', identifier: 'hildaur' },
	])
	// Whether a runtime flag asks for source cards is only known when it runs.
	const either = await client.search({ source: everyoneIsSource() })
	expectTypeOf(either).items.toHaveProperty('kind').toEqualTypeOf<'source' | 'unified'>()
	expect(either).toHaveLength(1)
	// Nor is it known which member of a union of options a call will pass.
	const mixed = await client.search(oneOfTwo())
	expectTypeOf(mixed).items.toHaveProperty('kind').toEqualTypeOf<'source' | 'unified'>()
	expect(mixed).toMatchObject([{ kind: 'source' }])
})

function everyoneIsSource(): boolean {
	return true
}

function oneOfTwo(): { name: string } | { source: true } {
	return { source: true }
}

function rehearsing(): boolean {
	return true
}

it('returns the Me card when one is set', async () => {
	vi.stubEnv('CARDIO_FIXTURE_ME', 'hildaur')
	const me = await client.me()
	expectTypeOf(me?.kind).toEqualTypeOf<'unified' | undefined>()
	expect(me).toMatchObject(hildaur)
	expect(me).not.toHaveProperty('imageData')
	const pictured = await client.me({ images: true })
	expectTypeOf(pictured?.imageData).toEqualTypeOf<Uint8Array | undefined>()
	expect(pictured).toHaveProperty('imageData', undefined)
	const stamped = await client.me({ timestamps: true })
	expectTypeOf(stamped?.creationDate).toEqualTypeOf<Date | undefined>()
	expect(stamped?.creationDate).toEqual(new Date('2009-10-15T23:12:48Z'))
	expect(JSON.parse(print('me', '--json'))).toMatchObject(hildaur)
	expect(print('me')).toContain('displayName  Hildaur Neilsen')
})

it('names the value types a card holds', () => {
	expectTypeOf<Contact['birthday']>().toEqualTypeOf<DateComponents | undefined>()
	expectTypeOf<Contact['dates']>().items.toHaveProperty('value').toEqualTypeOf<DateComponents>()
	expectTypeOf<Contact['socialProfiles']>()
		.items.toHaveProperty('value')
		.toEqualTypeOf<SocialProfile>()
	expectTypeOf<Contact['instantMessageAddresses']>()
		.items.toHaveProperty('value')
		.toEqualTypeOf<InstantMessageAddress>()
})
it('formats each postal address for its country', async () => {
	const created = await client.create({
		postalAddresses: [
			{
				value: {
					city: 'Wien',
					isoCountryCode: 'at',
					postalCode: '1090',
					street: 'Ring 1',
				},
			},
		],
	})
	expectTypeOf(created.postalAddresses).items.toHaveProperty('formatted').toEqualTypeOf<string>()
	expectTypeOf(created.postalAddresses).items.toHaveProperty('value').toEqualTypeOf<PostalAddress>()
	expect(created.postalAddresses).toMatchObject([
		{ formatted: 'Ring 1\n1090 Wien', value: { city: 'Wien', postalCode: '1090' } },
	])
})
it('persists only synthetic state through create, targeted edit, groups, export and delete', async () => {
	const file = persist()
	const value = 'hildaur@example.org'
	const body: CreateInput = {
		birthday: { day: 29, month: 2 },
		emailAddresses: [
			{ label: { custom: 'Project desk' }, value },
			{ label: 'work', value },
		],
		familyName: 'Neilsen',
		givenName: 'Hildaur',
		phoneNumbers: [{ value: '123' }],
		urlAddresses: [{ value: 'matrix:room' }],
	}
	// Every write validates without saving when asked.
	const rehearsal = await client.create(body, { container: 'local', dryRun: true })
	expectTypeOf(rehearsal).toEqualTypeOf<{ dryRun: true }>()
	expect(rehearsal).toEqual({ dryRun: true })
	const created = await client.create(body, { container: 'local' })
	expectTypeOf(created.kind).toEqualTypeOf<'source'>()
	const id = created.identifier
	const [desk, sibling] = created.emailAddresses
	expect.assert(desk !== undefined && sibling !== undefined)
	expect(await client.update(id, { nickname: 'Dry' }, { dryRun: true })).toEqual({ dryRun: true })
	// Whether a runtime flag rehearses is only known when it runs.
	const maybe = await client.update(id, { nickname: 'Dry' }, { dryRun: rehearsing() })
	expectTypeOf(maybe).toEqualTypeOf<SavedContact | { dryRun: true }>()
	expect(maybe).toEqual({ dryRun: true })
	// A misspelled dry run is refused instead of saving, or deleting, for real.
	// @ts-expect-error The option is dryRun.
	await expect(client.delete(id, { 'dry-run': true, source: true })).rejects.toMatchObject({
		code: 'invalidInput',
	})
	expect(await readFile(file, 'utf8')).toContain('"saves":1')
	await client.update(id, { organizationName: 'Studio North' })
	await client.update(id, {
		emailAddresses: {
			update: [{ identifier: desk.identifier, label: { custom: 'Studio: 🎶' } }],
		},
	})
	const [updated] = await client.search({ ids: [id] })
	expect(updated?.emailAddresses).toEqual([
		{ ...desk, label: 'Studio: 🎶', localizedLabel: 'Studio: 🎶' },
		sibling,
	])
	expect(updated?.birthday).toEqual({ day: 29, month: 2 })
	expect(updated?.organizationName).toBe('Studio North')
	const cleared = await client.update(id, { birthday: clear })
	expect(cleared.birthday).toBeUndefined()
	// @ts-expect-error Invalid keys must also fail in Swift.
	await expect(client.update(id, { givenName: 'Other', unknown: 'x' })).rejects.toMatchObject({
		code: 'unsupportedField',
	})
	// @ts-expect-error Replacement requires an explicit operation.
	await expect(client.update(id, { phoneNumbers: [] })).rejects.toMatchObject({
		code: 'invalidInput',
	})
	const batch = await client.search({ ids: [id, 'hildaur', id] })
	expect(batch.map((person) => person.identifier)).toEqual(['hildaur', id])
	expect(await client.groups.create('Rehearsal', { dryRun: true })).toEqual({ dryRun: true })
	const group = await client.groups.create('Night shift')
	const renamed = await client.groups.rename(group.identifier, 'Team B')
	expect(await client.groups()).toContainEqual(renamed)
	expect(await client.groups.add(group.identifier, id, { dryRun: true })).toEqual({ dryRun: true })
	expect(await client.groups.add(group.identifier, id)).toEqual({ changed: true })
	expect(await client.groups.add(group.identifier, id)).toEqual({ changed: false })
	expect(await client.search({ group: group.identifier })).toMatchObject([
		{ identifier: id, kind: 'source' },
	])
	expect(await client.search('absent', { group: group.identifier })).toEqual([])
	expect(await client.groups.remove(group.identifier, id)).toEqual({ changed: true })
	expect(await client.groups.delete(group.identifier, { dryRun: true })).toEqual({ dryRun: true })
	expect(await client.groups.delete(group.identifier)).toEqual({ changed: true })
	expect(await client.groups()).toHaveLength(1)
	const exported = await client.export([id, 'hildaur'])
	expect(new TextDecoder().decode(exported).match(/BEGIN:VCARD/gv)).toHaveLength(2)
	// A picture is written as bytes and read back as bytes, when asked for.
	const image = new Uint8Array(Buffer.from(png, 'base64'))
	await client.update(id, { imageData: image })
	const [pictured, plain] = await client.search({ ids: [id, 'hildaur'], images: true })
	expectTypeOf(pictured?.imageData).toEqualTypeOf<Uint8Array | undefined>()
	expect([pictured?.identifier, pictured?.imageData]).toEqual(['hildaur', undefined])
	expect(plain?.imageData).toEqual(image)
	expect(print('search', '--id', id, '--images')).toContain(
		`imageData  ${String(image.length)} bytes`,
	)
	// A deletion saves at once, and only a dry run rehearses it.
	expect(await client.delete(id, { dryRun: true })).toEqual({ dryRun: true })
	expect(await client.delete(id, { source: true })).toEqual({ changed: true })
	expect(await client.search({ ids: [id] })).toEqual([])
}, 15_000)

it('changes and deletes by exact identifier only', () => {
	persist()
	// Text that would find a card in a search names no card here.
	for (const args of [
		['get', 'neilsen'],
		['get', 'Hildaur'],
		['update', 'neilsen', '--set', 'nickname=Lex'],
		['update', 'Hildaur', '--set', 'nickname=Lex'],
		['delete', 'neilsen'],
		['delete', 'HILDAUR'],
		['groups', 'delete', 'Team'],
	]) {
		const result = spawnSync(binary, [...args, '--json'], text)
		expect([args.join(' '), result.status]).toEqual([args.join(' '), 4])
		expect(result.stderr).toContain('missing')
	}

	expect(found()).toBe('["hildaur"]')
	// A deletion asks nothing and saves at once. A dry run rehearses it.
	expect(print('delete', 'hildaur', '--dry-run')).toBe('dryRun  true\n')
	expect(found()).toBe('["hildaur"]')
	expect(print('delete', 'hildaur')).toBe('changed  true\n')
	expect(found()).toBe('[]')
	expect(JSON.parse(print('groups', 'delete', 'team', '--json'))).toEqual({ changed: true })
	expect(print('groups', '--json')).toBe('[]\n')
})
it('refuses malformed arguments, removed commands and existing output files', () => {
	for (const args of [
		// Commands and flags that no longer exist.
		['list'],
		['fields'],
		['image', 'hildaur'],
		['watch'],
		['get'],
		['auth', 'request'],
		['auth', 'status'],
		['groups', 'list'],
		['search', '--plain'],
		['search', '--fields', 'givenName'],
		['delete', 'hildaur', '--yes'],
		['delete', 'hildaur', '--no-input'],
		['export', 'hildaur', '--output', binary],
		['update', 'hildaur', '--set', 'givenName'],
		['update', 'hildaur', '--set', '=Hildaur'],
		['update', 'hildaur', '--set', 'givenName=A', '--set', 'givenName=B'],
		// An empty value is no way to clear a property.
		['update', 'hildaur', '--set', 'nickname='],
		['search', '--id', '-', '--id', '-'],
	]) {
		const result = spawnSync(binary, [...args, '--json'], text)
		expect([args.join(' '), result.status]).toEqual([args.join(' '), 2])
		expect(result.stdout).toBe('')
		expect(result.stderr).toContain('invalidInput')
	}

	const result = spawnSync(binary, ['update', 'hildaur', '--json'], {
		...text,
		input: '{"givenName":"ok","givenNam":"typo"}',
	})
	expect(result.status).toBe(2)
	expect(result.stderr).toContain('unsupportedField')
	// A machine caller that names no command gets an error, not the greeting.
	const bare = spawnSync(binary, ['--protocol-v1'], text)
	expect([bare.status, bare.stdout]).toEqual([2, ''])
	expect(bare.stderr).toContain('invalidInput')
	expect(print()).toContain('cardio --help')
	// A write with neither --set nor a JSON object on stdin has nothing to save.
	const empty = spawnSync(binary, ['create', '--json'], {
		...text,
		stdio: ['ignore', 'pipe', 'pipe'],
	})
	expect(empty.status).toBe(2)
	expect(empty.stderr).toContain('Expected a UTF-8 JSON object on stdin')
})
it('reads piped values, sets text properties and fails when output is lost', () => {
	function piped(input: string, ...args: string[]) {
		return execFileSync('jq', ['-c', 'map(.identifier)'], {
			...text,
			input: execFileSync(binary, ['search', ...args, '--json'], { ...text, input }),
		}).trim()
	}

	expect(piped('HILDAUR@example.org', '--email', '-')).toBe('["hildaur"]')
	// Several values share stdin, one line each, and identifiers take the rest.
	expect(piped('Neilsen\r\nhildaur@example.org\r\n', '-', '--email', '-')).toBe('["hildaur"]')
	expect(piped('Neilsen\nnobody\n', '-', '--email', '-')).toBe('[]')
	expect(piped('Neilsen\nhildaur\r\nabsent\n\nhildaur\n', '-', '--id', '-')).toBe('["hildaur"]')
	expect(piped('', '--id', '-')).toBe('[]')
	const uneven = spawnSync(binary, ['search', '-', '--json'], { ...text, input: 'one\ntwo\n' })
	expect(uneven.status).toBe(2)
	expect(uneven.stderr).toContain('Expected one line on stdin for each -')
	// The first equals sign divides, and the value keeps every character after it.
	// cspell:disable-next-line
	const joined = 'می\u{200C}خواهم \u{1F468}\u{200D}\u{1F469}'
	expect(
		JSON.parse(
			print(
				'update',
				'hildaur',
				'--json',
				'--set',
				`givenName=Tab\there ${joined}`,
				'--set=nickname=a=b',
			),
		),
	).toMatchObject({ givenName: `Tab\there ${joined}`, kind: 'source', nickname: 'a=b' })
	expect(JSON.parse(print('create', '--set', 'givenName=River 🎺', '--json'))).toMatchObject({
		containerIdentifier: 'local',
		givenName: 'River 🎺',
	})
	expect(
		execFileSync(binary, ['update', 'hildaur', '--dry-run', '--json'], {
			...text,
			input: JSON.stringify({ organizationName: 'Studio North' }),
		}),
	).toContain('dryRun')

	const closed = spawnSync(binary, ['search', '--json'], { ...text, stdio: ['ignore', 'ignore'] })
	expect(closed.status).toBe(0)
	const lost = spawnSync('sh', ['-c', 'exec "$0" search --json >&-', binary], text)
	expect(lost.status).toBe(1)
	expect(lost.stderr).toContain('Cannot write to standard output')
})
it('prints cards as labelled lines and flat rows as a table', () => {
	persist()
	// A card leads with its identity and name, and each labeled entry shows its value ID.
	const one = print('search', 'neilsen')
	expect(one.split('\n').slice(0, 3)).toEqual([
		'identifier  hildaur',
		'kind  unified',
		'displayName  Hildaur Neilsen',
	])
	expect(one).toContain('emailAddresses  Project desk  hildaur@example.org\n  value ID  ')
	// A blank line parts one card from the next.
	print('create', '--set', 'givenName=Sam')
	expect(print('search')).toContain('\n\nidentifier  new-1\nkind  unified\ndisplayName  Sam\n')
	// Away from a terminal a table is tab-separated under a heading row.
	expect(print('groups')).toBe('identifier\tname\tcontainerIdentifier\nteam\tTeam\tlocal\n')
	expect(print('containers').split('\n').slice(0, 2)).toEqual([
		'identifier\tname\ttype\tisDefault',
		'local\tLocal\tlocal\ttrue',
	])
	expect(print('auth')).toBe('authorized\n')
	expect(print('update', 'hildaur', '--set', 'nickname=Lex', '--dry-run')).toBe('dryRun  true\n')
	expect(print('search', 'nobody')).toBe('')
	// An unset Me card is null for a script and a note, not data, for a person.
	const me = spawnSync(binary, ['me'], text)
	expect([me.status, me.stdout, me.stderr]).toEqual([0, '', 'No Me card is set.\n'])
})
it('writes vCard bytes to stdout or a new file', async () => {
	// Redirected stdout is the default destination.
	expect(print('export', 'hildaur')).toContain('hildaur@example.org')
	expect(execFileSync(binary, ['export', '-'], { ...text, input: 'hildaur\nhildaur\n' })).toContain(
		'BEGIN:VCARD',
	)
	const output = join(directory, 'export.vcf')
	const args = ['export', 'hildaur', '--output', output, '--json']
	expect(print(...args)).toBe('')
	expect(await readFile(output, 'utf8')).toContain('hildaur@example.org')
	const existing = spawnSync(binary, args, text)
	expect(existing.status).toBe(2)
	expect(existing.stderr).toContain('Cannot create output')
	const absent = spawnSync(binary, ['export', 'absent', '--json'], text)
	expect(absent.status).toBe(4)
	expect(absent.stderr).toContain('missing')
})
