import { z } from 'zod'
import { CardioError } from './bridge'

const text = z.string()
const identifier = text.min(1)
// The binary reports an empty text field as null, so callers never see an empty string.
const scalar = text
	.min(1)
	.nullable()
	.transform((value) => value ?? undefined)
// Another application can store any subset of components, so every part is optional on read.
const date = z.strictObject({
	day: z.int().optional(),
	month: z.int().optional(),
	year: z.int().optional(),
})
const postal = z.strictObject({
	city: text,
	country: text,
	isoCountryCode: text,
	postalCode: text,
	state: text,
	street: text,
	subAdministrativeArea: text,
	subLocality: text,
})
const social = z.strictObject({
	service: text,
	urlString: text,
	userIdentifier: text,
	username: text,
})
const instantMessage = z.strictObject({ service: text, username: text })

function entry<T extends z.ZodType>(value: T) {
	return z.strictObject({
		identifier,
		label: text.optional(),
		localizedLabel: text.optional(),
		value,
	})
}

function entries<T extends z.ZodType>(value: T) {
	return z.array(entry(value))
}

const properties = {
	birthday: date.nullable().transform((value) => value ?? undefined),
	contactRelations: entries(text),
	contactType: z.enum(['organization', 'person']),
	dates: entries(date),
	departmentName: scalar,
	displayName: scalar,
	emailAddresses: entries(text),
	familyName: scalar,
	givenName: scalar,
	imageDataAvailable: z.boolean(),
	instantMessageAddresses: entries(instantMessage),
	jobTitle: scalar,
	middleName: scalar,
	namePrefix: scalar,
	nameSuffix: scalar,
	nickname: scalar,
	nonGregorianBirthday: date
		.extend({
			calendar: text.optional(),
			era: z.int().optional(),
			isLeapMonth: z.boolean().optional(),
		})
		.nullable()
		.transform((value) => value ?? undefined),
	note: scalar,
	organizationName: scalar,
	phoneNumbers: entries(text),
	phoneticFamilyName: scalar,
	phoneticGivenName: scalar,
	phoneticMiddleName: scalar,
	phoneticOrganizationName: scalar,
	// Apple's mailing layout of the value, read-only, so it sits beside the value rather than in it.
	postalAddresses: z.array(entry(postal).extend({ formatted: text })),
	previousFamilyName: scalar,
	socialProfiles: entries(social),
	urlAddresses: entries(text),
}

type Field = keyof typeof properties
type Fields = { [K in Field]: z.output<(typeof properties)[K]> }
/** Every result identifies a unified contact or a source card in one container. */
export type Identity = ({ containerIdentifier: string; kind: 'source' } | { kind: 'unified' }) & {
	identifier: string
}
/**
 * Every ordinary property of a card. Notes are gated by Apple, and a picture
 * comes only when asked for.
 */
export type Contact = Identity & Omit<Fields, 'note'>
/** A verified write returns the saved source card. */
export type SavedContact = Contact & { kind: 'source'; note?: string | undefined }
/** A native label token, literal string, or absence of a label. */
export type Label =
	'home' | 'iPhone' | 'main' | 'mobile' | 'none' | 'other' | 'work' | { custom: string }
/** Target this value identifier within its own source card and field. */
export type Labeled<T> = { identifier: string; label?: string; localizedLabel?: string; value: T }
/** A Gregorian date as read. Another app can store any subset of its parts. */
export type DateComponents = z.output<typeof date>
/** The parts of a postal address. A missing part is an empty string. */
export type PostalAddress = z.output<typeof postal>
/** A social profile. A missing part is an empty string. */
export type SocialProfile = z.output<typeof social>
/** An instant message address. */
export type InstantMessageAddress = z.output<typeof instantMessage>
type NewValue<T> = { label?: Label; value: T }
type Edit<T> = { identifier: string } & ({ label: Label; value?: T } | { label?: Label; value: T })
type Changes<T> =
	| { add?: Array<NewValue<T>>; remove?: string[]; replace?: never; update?: Array<Edit<T>> }
	| { add?: never; remove?: never; replace: Array<NewValue<T>>; update?: never }
type Writable = Exclude<Field, 'displayName' | 'imageDataAvailable' | 'nonGregorianBirthday'>
/**
 * A written Gregorian date needs a month and day. Dates read back may be
 * partial.
 */
export type DateInput = { day: number; month: number; year?: number }
type Value<T> = T extends z.output<typeof postal> | z.output<typeof social> ? Partial<T> : T
type Input<K extends Writable, IsPatch extends boolean> = K extends 'birthday'
	? DateInput | (IsPatch extends true ? Clear : never)
	: K extends 'dates'
		? IsPatch extends true
			? Changes<DateInput>
			: Array<NewValue<DateInput>>
		: Fields[K] extends Array<{ value: infer T }>
			? IsPatch extends true
				? Changes<Value<T>>
				: Array<NewValue<Value<T>>>
			: | Exclude<Fields[K], undefined>
				| (IsPatch extends true ? (K extends 'contactType' ? never : Clear) : never)
type Clear = { operation: 'clear' }
/** Remove an optional scalar or image explicitly. */
export const clear: Clear = { operation: 'clear' }
/** Initial properties. Omit a label for an unlabeled entry. */
export type CreateInput = { [K in Writable]?: Input<K, false> } & { imageData?: Uint8Array }
/** Omitted properties stay untouched. Collections require explicit operations. */
export type Patch = { [K in Writable]?: Input<K, true> } & { imageData?: Clear | Uint8Array }

export const group = z.strictObject({ containerIdentifier: identifier, identifier, name: text })
export const account = z.strictObject({
	identifier,
	isDefault: z.boolean(),
	name: text,
	type: z.enum(['local', 'exchange', 'cardDAV', 'unassigned', 'unknown']),
})
export const access = z.enum([
	'authorized',
	'denied',
	'restricted',
	'undetermined',
	'limited',
	'unknown',
])
export const changed = z.strictObject({ changed: z.boolean() })
export const dry = z.strictObject({ dryRun: z.literal(true) })
/** A store inside an account that holds source cards. */
export type Container = z.output<typeof account>
/** A named set of source cards in one container. */
export type Group = z.output<typeof group>
/** Authorization state as reported by the responsible host. */
export type Access = z.output<typeof access>

function propertiesKeys() {
	return Object.keys(properties) as Field[]
}

/** Validate machine data before it is typed. */
export function decode<T>(schema: z.ZodType<T>, data: unknown, writing = false): T {
	const result = schema.safeParse(data)
	if (!result.success) {
		// Paths hold positions and property names only, never contact values.
		const paths = new Set(result.error.issues.map((issue) => issue.path.join('.')))
		const where = [...paths].slice(0, 5).join(', ')
		throw new CardioError(
			writing ? 'uncertain' : 'protocol',
			`${
				writing
					? 'Invalid write receipt. Refetch before retrying.'
					: 'Unexpected data from Cardio. Check the binary version.'
			} Mismatch at: ${where === '' ? 'root' : where}.`,
		)
	}

	return result.data
}

/**
 * A picture travels as base64 and arrives as bytes. A card without one has
 * none.
 */
const picture = z
	.base64()
	.nullable()
	.transform((value) => (value === null ? undefined : new Uint8Array(Buffer.from(value, 'base64'))))

/**
 * An ISO 8601 time arrives as a Date. A card AddressBook does not know has
 * none.
 */
const instant = z.iso
	.datetime()
	.nullable()
	.transform((value) => (value === null ? undefined : new Date(value)))

/** One strict schema per request. A card always carries every ordinary property. */
export function card(source: boolean, images = false, timestamps = false) {
	const shape: Record<string, z.ZodType> = {
		identifier,
		kind: z.literal(source ? 'source' : 'unified'),
	}
	if (source) {
		shape.containerIdentifier = identifier
	}

	for (const key of propertiesKeys()) {
		if (key !== 'note') {
			shape[key] = properties[key]
		}
	}

	if (images) {
		shape.imageData = picture
	}

	if (timestamps) {
		shape.creationDate = instant
		shape.modificationDate = instant
	}

	return z.strictObject(shape)
}

/** Verify the source identity and every detail property of a saved card. */
export function receipt(value: unknown): SavedContact {
	const schema = card(true).extend({ note: scalar.optional() })
	return decode(schema, value, true) as SavedContact
}
