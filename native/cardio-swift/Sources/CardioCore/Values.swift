import Contacts
import Foundation

func date(_ input: Any?) throws -> DateComponents {
  let row = try object(input, allowed: ["year", "month", "day"])
  func number(_ key: String) throws -> Int {
    guard let value = row[key] as? Int, let number = row[key] as? NSNumber,
      CFGetTypeID(number) != CFBooleanGetTypeID()
    else { throw invalid() }
    return value
  }
  let year = try row["year"] == nil ? nil : number("year")
  let month = try number("month")
  let day = try number("day")
  let y = year ?? 2000
  let leap = y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)
  let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
  guard (1...9999).contains(y), (1...12).contains(month), (1...days[month - 1]).contains(day) else {
    throw invalid()
  }
  return DateComponents(
    calendar: Calendar(identifier: .gregorian), year: year, month: month, day: day)
}
func components(_ value: DateComponents?, calendar: Bool = false) -> Any {
  guard let value else { return NSNull() }
  var row = Object()
  row["year"] = value.year
  row["month"] = value.month
  row["day"] = value.day
  if calendar {
    row["calendar"] = value.calendar.map { String(describing: $0.identifier) }
    row["era"] = value.era
    row["isLeapMonth"] = value.isLeapMonth
  }
  return row
}
private let postalKeys = [
  "street", "city", "state", "subLocality", "subAdministrativeArea", "postalCode", "country",
  "isoCountryCode",
]
func postal(_ input: Any?) throws -> CNPostalAddress {
  let row = try object(input, allowed: Set(postalKeys))
  guard let parts = row as? [String: String], parts.values.contains(where: { !$0.isEmpty }) else {
    throw invalid()
  }
  let p = CNMutablePostalAddress()
  p.street = parts["street"] ?? ""
  p.city = parts["city"] ?? ""
  p.subLocality = parts["subLocality"] ?? ""
  p.subAdministrativeArea = parts["subAdministrativeArea"] ?? ""
  p.state = parts["state"] ?? ""
  p.postalCode = parts["postalCode"] ?? ""
  p.country = parts["country"] ?? ""
  p.isoCountryCode = parts["isoCountryCode"] ?? ""
  return p
}
func address(_ p: CNPostalAddress) -> Object {
  [
    "street": p.street, "city": p.city, "state": p.state, "postalCode": p.postalCode,
    "country": p.country, "isoCountryCode": p.isoCountryCode, "subLocality": p.subLocality,
    "subAdministrativeArea": p.subAdministrativeArea,
  ]
}
func social(_ input: Any?) throws -> CNSocialProfile {
  let row = try object(input, allowed: ["urlString", "service", "username", "userIdentifier"])
  guard let parts = row as? [String: String], parts.values.contains(where: { !$0.isEmpty }) else {
    throw invalid()
  }
  return CNSocialProfile(
    urlString: parts["urlString"], username: parts["username"],
    userIdentifier: parts["userIdentifier"], service: parts["service"])
}
func instant(_ input: Any?) throws -> CNInstantMessageAddress {
  let row = try object(input, allowed: ["service", "username"])
  return try CNInstantMessageAddress(
    username: string(row["username"]), service: string(row["service"]))
}
