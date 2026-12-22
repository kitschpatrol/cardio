import { mkdtemp, rm, writeFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { afterAll, beforeAll, expect, it } from 'vitest'
import { CardioError, createClient } from '../src'

const directory = await mkdtemp(join(tmpdir(), 'cardio process with spaces '))
const executable = join(directory, 'test child')
const client = createClient(executable)
beforeAll(async () => {
	await writeFile(
		executable,
		`#!/usr/bin/env node
const piped=process.argv.some(argument=>argument==='-'||argument.endsWith('=-'))?require('node:fs').readFileSync(0,'utf8'):undefined
const term=piped===undefined?process.argv.at(-1):piped.split('\\n')[0]
function response(value){process.stdout.write(JSON.stringify({version:1,value}))}
const scalars=['birthday','departmentName','displayName','familyName','jobTitle','middleName','namePrefix','nameSuffix','nickname','nonGregorianBirthday','organizationName','phoneticFamilyName','phoneticGivenName','phoneticMiddleName','phoneticOrganizationName','previousFamilyName']
const lists=['contactRelations','dates','emailAddresses','instantMessageAddresses','phoneNumbers','postalAddresses','socialProfiles','urlAddresses']
const card={kind:'unified',identifier:'id',contactType:'person',imageDataAvailable:false,givenName:'李 🥁',...Object.fromEntries(scalars.map(key=>[key,null])),...Object.fromEntries(lists.map(key=>[key,[]]))}
const images=process.argv.includes('--images')
const picture=Buffer.from([1,2,3]).toString('base64')
if(process.argv.includes('create')){
 process.exitCode=7
}else if(process.argv.includes('me')){
 response(images?{...card,imageData:picture}:null)
}else if(term==='failure'){
 response([])
 console.error('native chatter')
 console.error(JSON.stringify({version:1,error:{code:'access',paths:[],message:'blocked'}}))
 console.error('after')
 process.exitCode=3
}else if(term==='protocol'){process.stdout.write('{"version":2,"value":[]}')}
else if(term==='truncated'){process.stdout.write('{"version":1')}
else if(term==='missing'){response([{...card,organizationName:undefined}])}
else if(term==='empty'){response([{...card,givenName:''}])}
else if(term==='invalid'){response([{...card,identifier:1}])}
else if(term==='slow'){setInterval(()=>{},1000)}
else if(term==='large'){console.error('noise');response(Array(16000).fill(card))}
else if(term==='argv'){response([{...card,givenName:process.argv.slice(2).join(' ')}])}
else if(term==='partial'){response([{...card,birthday:{year:1985},dates:[{identifier:'d',value:{month:4}}]}])}
else if(term==='stdin'){response([{...card,givenName:JSON.stringify(piped)}])}
else if(term==='picture'){response([{...card,imageData:images?picture:undefined},{...card,imageData:images?null:undefined}])}
else if(term==='stamps'){const stamped=process.argv.includes('--timestamps');response([{...card,...(stamped?{creationDate:'2009-10-15T23:12:48Z',modificationDate:null}:{})}])}
else if(term==='broken stamp'){response([{...card,creationDate:'yesterday',modificationDate:null}])}
else if(process.argv.includes('--id=-')){
 const ids=piped.split('\\n').filter(Boolean)
 response([{...card,givenName:String(ids.length),familyName:ids[0],organizationName:ids.at(-1)}])
}else{response([])}
`,
		{ mode: 0o700 },
	)
})
afterAll(async () => {
	await rm(directory, { force: true, recursive: true })
})
it.each(['truncated', 'invalid', 'missing', 'empty', 'protocol'])(
	'rejects %s machine data',
	async (term) => {
		await expect(client.search(term)).rejects.toMatchObject({ code: 'protocol' })
	},
)
it('uses status and framed errors even after valid stdout', async () => {
	await expect(client.search('failure')).rejects.toMatchObject({ code: 'access' })
	await expect(client.create({ givenName: 'A' })).rejects.toMatchObject({
		cause: { code: 'process' },
		code: 'uncertain',
	})
	await expect(createClient(join(directory, 'missing')).search()).rejects.toMatchObject({
		cause: { code: 'ENOENT' },
		code: 'process',
	})
})
it('names where machine data broke the contract', async () => {
	await expect(client.search('invalid')).rejects.toThrow('Mismatch at: 0.identifier.')
	await expect(client.search('missing')).rejects.toThrow('Mismatch at: 0.organizationName.')
	// A missing text field is undefined, never an empty string.
	await expect(client.search('empty')).rejects.toThrow('Mismatch at: 0.givenName.')
})
it('keeps search text and identifier lists out of the argument list', async () => {
	const [echo] = await client.search('argv')
	expect(echo?.givenName).toBe('--protocol-v1 search -- -')
	const [email] = await client.search({ email: 'argv' })
	expect(email?.givenName).toBe('--protocol-v1 search --email=-')
	// Opaque identifiers and counts are the only values that ride as arguments.
	const [several] = await client.search('argv', { ids: ['a'], limit: 2, organization: 'x' })
	expect(several?.givenName).toBe('--protocol-v1 search --organization=- --id=- --limit=2 -- -')
	// Each value takes one line in a fixed order, and the identifiers follow.
	const [shared] = await client.search('stdin', {
		email: 'e',
		ids: ['a', 'b'],
		name: 'n',
		organization: 'o',
		phone: 'p',
	})
	expect(shared?.givenName).toBe(JSON.stringify('stdin\nn\ne\np\no\na\nb\n'))
	// @ts-expect-error A filter needs a string.
	await expect(client.search({ phone: 5 })).rejects.toMatchObject({ code: 'invalidInput' })
	await expect(client.search('a\nb')).rejects.toMatchObject({ code: 'invalidInput' })
	await expect(client.search({ name: 'a\nb' })).rejects.toMatchObject({ code: 'invalidInput' })
	await expect(client.search({ group: '' })).rejects.toMatchObject({ code: 'invalidInput' })
	// Far beyond the operating system's argument limit, and beyond what a call can spread.
	const ids = Array.from(
		{ length: 130_000 },
		(_, index) => `${String(index).padStart(36, '0')}:ABPerson`,
	)
	const [received] = await client.search({ ids })
	expect([received?.givenName, received?.familyName, received?.organizationName]).toEqual([
		String(ids.length),
		ids[0],
		ids.at(-1),
	])
	await expect(client.search({ ids: ['a\nb'] })).rejects.toMatchObject({ code: 'invalidInput' })
	await expect(client.export([''])).rejects.toMatchObject({ code: 'invalidInput' })
	// A name shares its line ending with the framing, so one of its own would be lost.
	await expect(client.groups.create('Tail\r')).rejects.toMatchObject({ code: 'invalidInput' })
	await expect(client.groups.rename('id', 'two\nlines')).rejects.toMatchObject({
		code: 'invalidInput',
	})
})
it('refuses options a call does not take before starting a child', async () => {
	// @ts-expect-error A misspelled filter would otherwise return everyone.
	await expect(client.search({ limit: 1, nme: 'x' })).rejects.toThrow('Unknown option nme.')
	// @ts-expect-error Every card comes back whole, so there is nothing to select.
	await expect(client.search('x', { fields: ['givenName'] })).rejects.toThrow(
		'Unknown option fields.',
	)
	// @ts-expect-error One card takes no filters.
	await expect(client.get('id', { container: 'local' })).rejects.toThrow('Unknown option')
	// @ts-expect-error The Me card is always unified.
	await expect(client.me({ source: true })).rejects.toThrow('Unknown option source.')
	// A misspelled dry run must not reach the store. This one borrows the flag's spelling.
	// @ts-expect-error The option is dryRun.
	const misspelled = client.create({ givenName: 'A' }, { container: 'c', 'dry-run': true })
	await expect(misspelled).rejects.toThrow('Unknown option dry-run.')
	// @ts-expect-error Nor may a truthy one that is no boolean.
	await expect(client.update('id', { givenName: 'A' }, { dryRun: 1 })).rejects.toThrow(
		'Expected dryRun as a boolean.',
	)
	// @ts-expect-error Deleting asks for no consent, so it takes none.
	await expect(client.delete('id', { confirm: true })).rejects.toThrow('Unknown option confirm.')
	// @ts-expect-error Every call checks, even one that only reports.
	await expect(client.auth({ timeout: 5 })).rejects.toMatchObject({ code: 'invalidInput' })
})
it('reports a child that cannot start as a process failure', async () => {
	const attempt = client.get('x'.repeat(3_000_000))
	await expect(attempt).rejects.toBeInstanceOf(CardioError)
	await expect(attempt).rejects.toMatchObject({ cause: { code: 'E2BIG' }, code: 'process' })
})
it('accepts dates with any subset of components', async () => {
	const [card] = await client.search('partial')
	expect(card?.birthday).toEqual({ year: 1985 })
	expect(card?.dates[0]?.value).toEqual({ month: 4 })
})
it('decodes pictures only when they are asked for', async () => {
	const [pictured, bare] = await client.search('picture', { images: true })
	expect(pictured?.imageData).toEqual(new Uint8Array([1, 2, 3]))
	expect(bare).toHaveProperty('imageData', undefined)
	const [plain] = await client.search('picture')
	expect(plain).not.toHaveProperty('imageData')
	expect(await client.me()).toBeUndefined()
	const me = await client.me({ images: true })
	expect(me?.imageData).toEqual(new Uint8Array([1, 2, 3]))
})
it('decodes dates only when they are asked for', async () => {
	const [stamped] = await client.search('stamps', { timestamps: true })
	expect(stamped?.creationDate).toEqual(new Date('2009-10-15T23:12:48Z'))
	expect(stamped).toHaveProperty('modificationDate', undefined)
	const [plain] = await client.search('stamps')
	expect(plain).not.toHaveProperty('creationDate')
	await expect(client.search('broken stamp', { timestamps: true })).rejects.toThrow(
		'Mismatch at: 0.creationDate.',
	)
})
it('decodes large UTF-8 output and ignores diagnostic noise', async () => {
	const result = await client.search('large')
	expect(result).toHaveLength(16_000)
	expect(result.at(-1)?.givenName).toBe('李 🥁')
})
it('supports cancellation and timeouts', async () => {
	await expect(client.search('slow', { timeoutMs: 80 })).rejects.toMatchObject({
		code: 'timeout',
	})
	// An interrupted write is uncertain, and the interruption stays visible.
	await expect(client.groups.rename('id', 'slow', { timeoutMs: 80 })).rejects.toMatchObject({
		cause: { code: 'timeout' },
		code: 'uncertain',
	})
	// A dry run saves nothing, so its interruption is just that.
	await expect(
		client.groups.rename('id', 'slow', { dryRun: true, timeoutMs: 80 }),
	).rejects.toMatchObject({ code: 'timeout' })
	await expect(client.search({ signal: AbortSignal.abort() })).rejects.toMatchObject({
		code: 'cancelled',
	})
})
