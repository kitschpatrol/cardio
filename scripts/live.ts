// Deliberately outside test discovery. Exercise the built package by name.
import { CardioError, clear, contacts } from '@kitschpatrol/cardio'
import { spawnSync } from 'node:child_process'
import { randomUUID } from 'node:crypto'
import { fileURLToPath } from 'node:url'

const [action, container] = process.argv.slice(2)
const binary = fileURLToPath(new URL('cardio-swift', import.meta.resolve('@kitschpatrol/cardio')))
const source = { source: true }
const pictures = [
	'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
	// cspell:disable-next-line
	'R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7',
].map((encoded) => new Uint8Array(Buffer.from(encoded, 'base64')))
function ensure(condition: boolean): asserts condition {
	if (!condition) {
		throw new Error('Live check failed. Inspect permissions and any fixture IDs reported above.')
	}
}

async function read() {
	const state = await contacts.auth()
	const cli = spawnSync(binary, ['auth', '--json'], { encoding: 'utf8' })
	ensure(cli.status === 0 && cli.stdout.trim() === JSON.stringify(state))
	console.log(`Shell and Node report ${state}.`)
	const result = spawnSync(binary, ['search', '--limit', '1', '--json'], { encoding: 'utf8' })
	if (state !== 'authorized' && state !== 'limited') {
		ensure(result.status === 3 && result.stdout === '')
		try {
			await contacts.search({ limit: 1 })
		} catch (error) {
			ensure(error instanceof CardioError && error.code === 'access')
			console.log('Access refused cleanly. Skipping store checks.')
			return
		}

		ensure(false)
	}

	ensure(result.status === 0)
	await contacts.search({ limit: 1 })
	await contacts.groups()
	await contacts.me()
	const accounts = await contacts.containers()
	console.log(
		'Available account types',
		accounts.map((account) => account.type),
	)
}

async function local(id: string) {
	const accounts = await contacts.containers()
	ensure(accounts.some((account) => account.identifier === id && account.type === 'local'))
}

async function write(destination: string) {
	ensure(
		process.env.CI === undefined && destination !== '' && (await contacts.auth()) === 'authorized',
	)
	await local(destination)
	const marker = `Cardio-${randomUUID()}`
	let cardId: string | undefined
	let groupId: string | undefined
	const interruption = new AbortController()
	function interrupt() {
		interruption.abort()
	}

	process.on('SIGINT', interrupt)
	process.on('SIGTERM', interrupt)
	console.log('Run marker and local container', marker, destination)
	async function ownedCard(id: string) {
		await local(destination)
		const card = await contacts.get(id, source)
		const unified = await contacts.get(id)
		const me = await contacts.me()
		const sources = await contacts.search({ sourcesOf: unified.identifier })
		ensure(
			card.kind === 'source' &&
				card.containerIdentifier === destination &&
				card.identifier === id &&
				card.givenName === marker &&
				me?.identifier !== unified.identifier &&
				sources.length === 1 &&
				sources[0]?.identifier === id,
		)
		return card
	}

	async function ownedGroup(id: string) {
		await local(destination)
		const groups = await contacts.groups()
		const group = groups.find((entry) => entry.identifier === id)
		ensure(group?.name === marker && group.containerIdentifier === destination)
		const members = await contacts.search({ group: id })
		ensure(members.every((member) => member.identifier === cardId))
	}

	try {
		const created = await contacts.create(
			{
				birthday: { day: 29, month: 2 },
				emailAddresses: [{ label: { custom: 'Project desk' }, value: `${marker}@example.invalid` }],
				givenName: marker,
			},
			{ container: destination },
		)
		cardId = created.identifier
		console.log('Source ID', cardId)
		const first = await ownedCard(cardId)
		const [email] = first.emailAddresses
		ensure(
			email?.label === 'Project desk' &&
				first.birthday?.year === undefined &&
				first.birthday?.day === 29,
		)
		interruption.signal.throwIfAborted()
		await contacts.update(
			cardId,
			{
				emailAddresses: {
					update: [{ identifier: email.identifier, label: { custom: 'Studio desk' } }],
				},
			},
			source,
		)
		const edited = await ownedCard(cardId)
		interruption.signal.throwIfAborted()
		ensure(edited.emailAddresses[0]?.label === 'Studio desk')
		// Set, replace and clear a picture. Whether an account keeps the exact bytes is worth knowing.
		for (const picture of pictures) {
			await ownedCard(cardId)
			interruption.signal.throwIfAborted()
			await contacts.update(cardId, { imageData: picture }, source)
			const { imageData: saved } = await contacts.get(cardId, { images: true, source: true })
			ensure(saved !== undefined)
			console.log('Picture stored with identical bytes', Buffer.compare(saved, picture) === 0)
		}

		await ownedCard(cardId)
		interruption.signal.throwIfAborted()
		await contacts.update(cardId, { imageData: clear }, source)
		const bare = await contacts.get(cardId, { images: true, source: true })
		ensure(bare.imageData === undefined)
		await local(destination)
		interruption.signal.throwIfAborted()
		const group = await contacts.groups.create(marker, { container: destination })
		groupId = group.identifier
		console.log('Group ID', groupId)
		for (const add of [true, false]) {
			await ownedCard(cardId)
			await ownedGroup(groupId)
			interruption.signal.throwIfAborted()
			const change = add
				? await contacts.groups.add(groupId, cardId, source)
				: await contacts.groups.remove(groupId, cardId, source)
			ensure(change.changed)
		}
	} catch (error) {
		if (error instanceof CardioError && error.details?.createdIdentifier !== undefined) {
			const id = error.details.createdIdentifier
			console.error('Unverified creation ID', id)
			if (cardId === undefined) {
				cardId = id
			} else {
				groupId = id
			}
		}

		console.error(
			'Inspect the reported run marker in Contacts if creation returned no ID. Never retry a save automatically.',
		)
		throw error
	} finally {
		await cleanup()
	}

	async function cleanup() {
		try {
			try {
				if (groupId !== undefined) {
					await ownedGroup(groupId)
					await contacts.groups.delete(groupId)
				}
			} finally {
				if (cardId !== undefined) {
					await ownedCard(cardId)
					await contacts.delete(cardId, { source: true })
				}
			}

			console.log('Verified deletion of all fixtures with returned IDs.')
		} catch (error) {
			console.error(
				'Cleanup incomplete. Inspect only the reported IDs in the local account, verify the exact marker and unlink manually before removing a fixture if linked.',
			)
			throw error
		} finally {
			process.off('SIGINT', interrupt)
			process.off('SIGTERM', interrupt)
		}
	}
}

if (action === 'read') {
	await read()
} else if (action === 'write' && container !== undefined && process.argv.length === 4) {
	await write(container)
} else {
	throw new Error('Use live:read or live:write LOCAL_CONTAINER_ID.')
}
