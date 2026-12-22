import Contacts
import ContactsInterop
import Foundation

public final class LiveStore: Store {
  private lazy var store = CNContactStore()
  public init() {
    #if DEBUG
      precondition(
        ProcessInfo.processInfo.environment["CARDIO_FORBID_LIVE"] == nil,
        "Offline test attempted to initialize the live adapter.")
    #endif
  }
  public var access: Access {
    switch CNContactStore.authorizationStatus(for: .contacts) {
    case .notDetermined: .undetermined
    case .authorized: .authorized
    case .restricted: .restricted
    case .denied: .denied
    case .limited: .limited
    @unknown default: .unknown
    }
  }
  /// macOS only shows its prompt while access is undetermined. Once decided,
  /// the request returns at once. A prompt that never appears leaves the state
  /// undetermined when the wait runs out.
  public func request() {
    let done = DispatchSemaphore(value: 0)
    store.requestAccess(for: .contacts) { _, _ in done.signal() }
    let deadline = Date(timeIntervalSinceNow: 120)
    while done.wait(timeout: .now()) == .timedOut && Date() < deadline {
      RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
    }
  }
  public func accounts() throws -> [Account] {
    let defaultID = store.defaultContainerIdentifier()
    return try store.containers(matching: nil).map {
      let type =
        switch $0.type {
        case .local: "local"
        case .exchange: "exchange"
        case .cardDAV: "cardDAV"
        case .unassigned: "unassigned"
        @unknown default: "unknown"
        }
      return Account($0.identifier, $0.name, type, $0.identifier == defaultID)
    }
  }
  public func groups() throws -> [Group] {
    try accounts().flatMap { account in
      try store.groups(matching: CNGroup.predicateForGroupsInContainer(withIdentifier: account.id))
        .map {
          Group($0.identifier, $0.name, account.id)
        }
    }
  }
  public func fetch(_ filter: Filter, source: Bool, keys: [CNKeyDescriptor]) throws -> [Card] {
    let request = CNContactFetchRequest(keysToFetch: keys)
    request.unifyResults = !source
    switch filter {
    case .all: break
    case .ids(let ids): request.predicate = CNContact.predicateForContacts(withIdentifiers: ids)
    case .container(let id):
      request.predicate = CNContact.predicateForContactsInContainer(withIdentifier: id)
    case .group(let id):
      request.predicate = CNContact.predicateForContactsInGroup(withIdentifier: id)
    case .name(let text): request.predicate = CNContact.predicateForContacts(matchingName: text)
    case .email(let text):
      request.predicate = CNContact.predicateForContacts(matchingEmailAddress: text)
    case .phone(let text):
      request.predicate = CNContact.predicateForContacts(matching: CNPhoneNumber(stringValue: text))
    case .me:
      var failure: NSError?
      if let me = CardioFetchMe(store, keys, &failure) { return [Card(me)] }
      if let failure, failure.domain != CNErrorDomain || failure.code != 200 { throw failure }
      return []
    }
    var results = [Card]()
    do {
      try store.enumerateContacts(with: request) { contact, _ in results.append(Card(contact)) }
    } catch let error as NSError where error.domain == CNErrorDomain && error.code == 102 {
      let requested = fields.compactMap { name, field in
        guard let fieldKey = field.key as? String,
          keys.contains(where: { ($0 as? String) == fieldKey })
        else { return nil as String? }
        return name
      }
      throw Failure(
        .unavailable, "Contacts refused access to requested keys. Try a narrower selection.",
        cause: error, paths: requested.sorted())
    }
    return results
  }
  public func container(of id: String) throws -> String? {
    do {
      return try store.containers(
        matching: CNContainer.predicateForContainerOfContact(withIdentifier: id)
      ).first?.identifier
    } catch let error as NSError where error.domain == CNErrorDomain && error.code == 200 {
      return nil
    }
  }
  public func timestamps(of ids: [String], unified: Bool) throws -> [String: Timestamps] {
    guard let found = CardioTimestamps(ids, unified) else {
      throw Failure(
        .unavailable, "AddressBook did not open, so creation and modification dates are unknown.")
    }
    return found.mapValues {
      Timestamps(creation: $0["creation"], modification: $0["modification"])
    }
  }
  public func save(_ change: Change) throws -> String {
    let request = CNSaveRequest()
    func mutable(_ group: Group) throws -> CNMutableGroup {
      let matches: [CNGroup]
      do {
        matches = try store.groups(
          matching: CNGroup.predicateForGroups(withIdentifiers: [group.id]))
      } catch { throw Failure.translate(error) }
      guard let existing = matches.first,
        existing.identifier == group.id, existing.name == group.name,
        let result = existing.mutableCopy() as? CNMutableGroup
      else { throw Failure(.conflict, "Refetch the group.") }
      return result
    }
    let id: () -> String
    switch change {
    case .add(let contact, let destination):
      request.add(contact, toContainerWithIdentifier: destination)
      id = { contact.identifier }
    case .update(let key, let contact):
      request.update(contact)
      id = { key }
    case .delete(let key, let contact):
      request.delete(contact)
      id = { key }
    case .createGroup(let name, let destination):
      let group = CNMutableGroup()
      group.name = name
      request.add(group, toContainerWithIdentifier: destination)
      id = { group.identifier }
    case .rename(let group, let name):
      let copy = try mutable(group)
      copy.name = name
      request.update(copy)
      id = { group.id }
    case .deleteGroup(let group):
      request.delete(try mutable(group))
      id = { group.id }
    case .membership(let group, let card, let add):
      let target = try mutable(group)
      if add {
        request.addMember(card.contact, to: target)
      } else {
        request.removeMember(card.contact, from: target)
      }
      id = { group.id }
    }
    try store.execute(request)
    store = CNContactStore()
    return id()
  }
}
