import Contacts
import Foundation

public typealias Object = [String: Any]

public struct Failure: Error, Codable {
  public enum Code: String, Codable, Sendable {
    case invalidInput, unsupportedField, access, unavailable, missing, ambiguous, conflict,
      verificationFailed, uncertain, unexpected, noImage
  }
  public internal(set) var createdIdentifier: String?
  public let code: Code
  public let message: String
  public let domain: String?
  public let nativeCode: Int?
  public let paths: [String]
  public init(_ code: Code, _ message: String, cause: Error? = nil, paths: [String] = []) {
    self.code = code
    self.message = message
    if let failure = cause as? Failure {
      domain = failure.domain
      nativeCode = failure.nativeCode
      self.paths = paths + failure.paths
      return
    }
    let error = cause as NSError?
    domain = error?.domain
    nativeCode = error?.code
    let details = (error?.userInfo[CNErrorUserInfoValidationErrorsKey] as? [NSError]) ?? []
    self.paths =
      paths
      + ([error].compactMap { $0 } + details).flatMap {
        ($0.userInfo[CNErrorUserInfoKeyPathsKey] as? [String] ?? []).filter { fields[$0] != nil }
      }
  }
  public static func translate(_ error: Error) -> Failure {
    if let failure = error as? Failure { return failure }
    let e = error as NSError
    if e.domain == CNErrorDomain {
      switch e.code {
      case 100, 103:
        return Failure(
          .access, "Check Contacts in System Settings > Privacy & Security.", cause: error)
      case 102:
        return Failure(
          .unavailable, "Contacts refused a requested key. Try a narrower selection.", cause: error)
      case 200, 205: return Failure(.missing, "Check the identifier in this store.", cause: error)
      default: break
      }
    }
    return Failure(.unexpected, "Operation failed. Check permissions and input.", cause: error)
  }
  /// A save the framework refused by name, so nothing was written. Any other
  /// thrown save may have reached the store and stays uncertain.
  public static func rejection(_ error: Error) -> Failure? {
    let e = error as NSError
    guard e.domain == CNErrorDomain else { return nil }
    switch e.code {
    case 100, 103:
      return Failure(
        .access, "Check Contacts in System Settings > Privacy & Security.", cause: error)
    case 101, 102, 104, 206, 207, 500:
      return Failure(
        .unavailable, "This account or record does not accept the change.", cause: error)
    case 200, 204, 205:
      return Failure(.missing, "The record no longer exists. Refetch.", cause: error)
    case 201, 202, 203:
      return Failure(.conflict, "The store refused the change. Refetch.", cause: error)
    case 300, 301, 302:
      return Failure(.invalidInput, "Contacts rejected a value. Check the input.", cause: error)
    default: return nil
    }
  }
}

public enum Access: String { case authorized, denied, restricted, undetermined, limited, unknown }
public struct Account {
  public let id, name, type: String
  public let isDefault: Bool
  public init(_ id: String, _ name: String, _ type: String, _ isDefault: Bool) {
    self.id = id
    self.name = name
    self.type = type
    self.isDefault = isDefault
  }
  public var json: Object {
    ["identifier": id, "name": name, "type": type, "isDefault": isDefault]
  }
}
public struct Group {
  public let id, name, container: String
  public init(_ id: String, _ name: String, _ container: String) {
    self.id = id
    self.name = name
    self.container = container
  }
  public var json: Object { ["identifier": id, "name": name, "containerIdentifier": container] }
}
public struct Card {
  public let id: String
  public let contact: CNContact
  public let links: [String]
  public init(_ contact: CNContact, id: String? = nil, links: [String] = []) {
    self.contact = contact
    self.id = id ?? contact.identifier
    self.links = links
  }
  public func matches(_ identifier: String) -> Bool {
    id == identifier || links.contains(identifier)
      || contact.isUnifiedWithContact(withIdentifier: identifier)
  }
}
/// When a card was created and last changed. Either may be unknown.
public struct Timestamps {
  public let creation, modification: Date?
  public init(creation: Date?, modification: Date?) {
    self.creation = creation
    self.modification = modification
  }
}
public enum Filter {
  case all
  case ids([String])
  /// Apple's own lookups. A name matches from the start of a word, and an email
  /// address or a phone number matches whole.
  case name(String)
  case email(String)
  case phone(String)
  case container(String)
  case group(String)
  case me
}
public enum Change {
  case add(CNMutableContact, String)
  case update(String, CNMutableContact)
  case delete(String, CNMutableContact)
  case createGroup(String, String)
  case rename(Group, String)
  case deleteGroup(Group)
  case membership(Group, Card, Bool)
}
public protocol Store: AnyObject {
  var access: Access { get }
  /// Ask for access. The answer is read from `access` afterwards.
  func request()
  func accounts() throws -> [Account]
  func groups() throws -> [Group]
  func fetch(_ filter: Filter, source: Bool, keys: [CNKeyDescriptor]) throws -> [Card]
  /// Creation and modification dates by identifier. A unified contact spans its
  /// linked cards. An identifier the store does not know is absent.
  func timestamps(of ids: [String], unified: Bool) throws -> [String: Timestamps]
  /// The container holding one source card, or nil if the store cannot say.
  func container(of id: String) throws -> String?
  /// Failures thrown before dispatch are a `Failure`. Anything else is a thrown save.
  @discardableResult func save(_ change: Change) throws -> String
}
