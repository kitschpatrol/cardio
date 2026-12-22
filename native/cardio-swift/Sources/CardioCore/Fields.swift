import Contacts
import Foundation
import Security

struct Field {
  let key: CNKeyDescriptor
  let read: (CNContact) -> Any
  var edit: ((CNMutableContact, Any, Bool) throws -> Void)?
  var multiple = false
}
func scalar(
  _ key: String, _ read: KeyPath<CNContact, String>,
  _ write: ReferenceWritableKeyPath<CNMutableContact, String>
) -> Field {
  Field(
    key: key as CNKeyDescriptor,
    read: { contact in
      let value = contact[keyPath: read]
      if value.isEmpty { return NSNull() }
      return value
    },
    edit: { contact, input, creating in
      contact[keyPath: write] = try clear(input, creating) ? "" : string(input)
    })
}
/// Every ordinary property, with the display name leading the rest.
public var detail: [String] {
  ["displayName"] + fields.keys.filter { $0 != "note" && $0 != "displayName" }.sorted()
}
var fields: [String: Field] {
  [
    "namePrefix": scalar(CNContactNamePrefixKey, \.namePrefix, \.namePrefix),
    "givenName": scalar(CNContactGivenNameKey, \.givenName, \.givenName),
    "middleName": scalar(CNContactMiddleNameKey, \.middleName, \.middleName),
    "familyName": scalar(CNContactFamilyNameKey, \.familyName, \.familyName),
    "previousFamilyName": scalar(
      CNContactPreviousFamilyNameKey, \.previousFamilyName, \.previousFamilyName),
    "nameSuffix": scalar(CNContactNameSuffixKey, \.nameSuffix, \.nameSuffix),
    "nickname": scalar(CNContactNicknameKey, \.nickname, \.nickname),
    "organizationName": scalar(
      CNContactOrganizationNameKey, \.organizationName, \.organizationName),
    "departmentName": scalar(CNContactDepartmentNameKey, \.departmentName, \.departmentName),
    "jobTitle": scalar(CNContactJobTitleKey, \.jobTitle, \.jobTitle),
    "phoneticGivenName": scalar(
      CNContactPhoneticGivenNameKey, \.phoneticGivenName, \.phoneticGivenName),
    "phoneticFamilyName": scalar(
      CNContactPhoneticFamilyNameKey, \.phoneticFamilyName, \.phoneticFamilyName),
    "phoneticMiddleName": scalar(
      CNContactPhoneticMiddleNameKey, \.phoneticMiddleName, \.phoneticMiddleName),
    "phoneticOrganizationName": scalar(
      CNContactPhoneticOrganizationNameKey, \.phoneticOrganizationName, \.phoneticOrganizationName),
    "note": scalar(CNContactNoteKey, \.note, \.note),
    "birthday": Field(
      key: CNContactBirthdayKey as CNKeyDescriptor, read: { components($0.birthday) },
      edit: { contact, input, creating in
        contact.birthday = try clear(input, creating) ? nil : date(input)
      }),
    "nonGregorianBirthday": Field(
      key: CNContactNonGregorianBirthdayKey as CNKeyDescriptor,
      read: { components($0.nonGregorianBirthday, calendar: true) }),
    "emailAddresses": collection(
      CNContactEmailAddressesKey, \.emailAddresses, \.emailAddresses, encode: { $0 as String },
      decode: { try string($0) as NSString }),
    "urlAddresses": collection(
      CNContactUrlAddressesKey, \.urlAddresses, \.urlAddresses, encode: { $0 as String },
      decode: { try string($0) as NSString }),
    "phoneNumbers": collection(
      CNContactPhoneNumbersKey, \.phoneNumbers, \.phoneNumbers, encode: { $0.stringValue },
      decode: { try CNPhoneNumber(stringValue: string($0)) }),
    "contactRelations": collection(
      CNContactRelationsKey, \.contactRelations, \.contactRelations, encode: { $0.name },
      decode: { try CNContactRelation(name: string($0)) }),
    "dates": collection(
      CNContactDatesKey, \.dates, \.dates, encode: { components($0 as DateComponents) },
      decode: { try date($0) as NSDateComponents }),
    // Apple lays out the formatted text for the address's country, or for the
    // system region when the address has no country code.
    "postalAddresses": collection(
      CNContactPostalAddressesKey, \.postalAddresses, \.postalAddresses, encode: address,
      decode: postal,
      format: { CNPostalAddressFormatter.string(from: $0, style: .mailingAddress) }),
    "instantMessageAddresses": collection(
      CNContactInstantMessageAddressesKey, \.instantMessageAddresses, \.instantMessageAddresses,
      encode: { ["username": $0.username, "service": $0.service] }, decode: instant),
    "socialProfiles": collection(
      CNContactSocialProfilesKey, \.socialProfiles, \.socialProfiles,
      encode: {
        [
          "username": $0.username, "service": $0.service, "urlString": $0.urlString,
          "userIdentifier": $0.userIdentifier,
        ]
      }, decode: social),
    "displayName": Field(
      key: CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
      read: { card in
        guard let name = CNContactFormatter.string(from: card, style: .fullName), !name.isEmpty
        else { return NSNull() }
        return name
      }),
    "imageDataAvailable": Field(
      key: CNContactImageDataAvailableKey as CNKeyDescriptor, read: { $0.imageDataAvailable }),
    "contactType": Field(
      key: CNContactTypeKey as CNKeyDescriptor,
      read: { $0.contactType == .organization ? "organization" : "person" },
      edit: { contact, value, _ in
        switch try string(value) {
        case "person": contact.contactType = .person
        case "organization": contact.contactType = .organization
        default: throw invalid()
        }
      }),
  ]
}
func notesAllowed() -> Bool {
  guard let task = SecTaskCreateFromSelf(nil) else { return false }
  return SecTaskCopyValueForEntitlement(task, "com.apple.developer.contacts.notes" as CFString, nil)
    as? Bool == true
}
func invalid() -> Failure {
  Failure(.invalidInput, "Invalid value or operation. Check the input shape.")
}
func string(_ input: Any?) throws -> String {
  guard let text = input as? String, !text.isEmpty else { throw invalid() }
  return text
}
func clear(_ input: Any, _ creating: Bool) -> Bool {
  !creating && (input as? [String: String]) == ["operation": "clear"]
}
