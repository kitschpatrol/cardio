import CardioCore
import Contacts
import Fixtures
import Foundation
import Testing

@testable import CardioCLI

private let png =
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
// cspell:disable-next-line
private let gif = "R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"

struct DirectoryTests {
  let memory = MemoryStore()
  var directory: Directory { Directory(memory) }
  func fails<T>(
    _ code: Failure.Code, _ work: @autoclosure () throws -> T,
    sourceLocation: SourceLocation = #_sourceLocation
  ) {
    do {
      _ = try work()
      Issue.record("Expected failure", sourceLocation: sourceLocation)
    } catch { #expect((error as? Failure)?.code == code, sourceLocation: sourceLocation) }
  }
  @Test func testAccessAndProjections() throws {
    for state: Access in [.denied, .restricted, .undetermined, .unknown] {
      memory.access = state
      fails(.access, try directory.search())
      fails(.access, try directory.get("hildaur"))
      fails(.access, try directory.me())
      fails(.access, try directory.write(["givenName": "X"]))
    }
    memory.access = .limited
    // A search returns whole cards. A picture comes only when asked for.
    let everyone = try directory.search()
    #expect(everyone.count == 1)
    #expect(Set(everyone[0].keys) == Set(detail + ["identifier", "kind"]))
    #expect(everyone[0]["displayName"] as? String == "Hildaur Neilsen")
    #expect(try directory.search(images: true)[0]["imageData"] is NSNull)
    for names in [["emailAddresses"], detail, ["emailAddresses"]] {
      let row = try directory.get("hildaur", fields: names)
      #expect(Set(row.keys) == Set(names + ["identifier", "kind"]))
    }
    // One card comes back whole by default, and the display name leads the detail order.
    #expect(Set(try directory.get("hildaur").keys) == Set(detail + ["identifier", "kind"]))
    #expect(detail.first == "displayName")
    fails(.unavailable, try directory.get("hildaur", fields: ["note"]))
    fails(.unsupportedField, try directory.get("hildaur", fields: ["favoriteColor"]))
    #expect(try directory.image("hildaur") == nil)
    #expect(try directory.me() == nil)
    memory.me = "hildaur"
    let me = try #require(try directory.me())
    #expect(me["identifier"] as? String == "hildaur")
    #expect(me["kind"] as? String == "unified")
    #expect(Set(me.keys) == Set(detail + ["identifier", "kind"]))
    #expect(try directory.me(images: true)?["imageData"] is NSNull)
    memory.cards.removeAll()
    #expect(try directory.search().isEmpty)
    fails(.missing, try directory.get("missing"))
  }
  @Test func testEditAndMembership() throws {
    let entry: Object = ["label": ["custom": "Home"], "value": "desk@example.org"]
    let card = try directory.write([
      "givenName": "Hildaur", "familyName": "Neilsen",
      "emailAddresses": [entry, ["label": "home", "value": "desk@example.org"], entry],
      "birthday": ["month": 2, "day": 29],
      "dates": [["value": ["month": 12, "day": 31], "label": ["custom": "Closing"]]],
    ])
    let id = try #require(card["identifier"] as? String)
    let entries = try #require(card["emailAddresses"] as? [Object])
    #expect(entries[0]["label"] as? String == "Home")
    #expect(entries[1]["label"] as? String == CNLabelHome)
    let ids = entries.compactMap { $0["identifier"] as? String }
    let edit: Object = [
      "identifier": ids[1], "label": ["custom": "Desk: 🥁"], "value": "new@example.org",
    ]
    _ = try directory.write(["emailAddresses": ["update": [edit]]], id: id)
    let fresh = try directory.get(id)
    let changed = try #require(fresh["emailAddresses"] as? [Object])
    #expect(changed.compactMap { $0["identifier"] as? String } == ids)
    #expect(changed[0] as NSDictionary == entries[0] as NSDictionary)
    #expect(changed[2] as NSDictionary == entries[2] as NSDictionary)
    #expect(changed[1]["label"] as? String == "Desk: 🥁")
    #expect(fresh["birthday"] as? [String: Int] == ["month": 2, "day": 29])
    #expect((fresh["dates"] as? [Object])?.count == 1)
    #expect(try directory.search(Query(name: "Neilsen")).count == 2)
    // Every filter given must match.
    let both = try directory.search(Query(name: "Neilsen", email: "new@example.org"))
    #expect(both.compactMap { $0["identifier"] as? String } == [id])
    #expect(try directory.search(Query(name: "Neilsen", email: "nobody@example.org")).isEmpty)
    #expect(try directory.search(Query(name: "Neilsen", ids: ["hildaur"])).count == 1)
    fails(.invalidInput, try directory.search(Query(name: "")))
    fails(.invalidInput, try directory.search(Query(" \n")))
    fails(.invalidInput, try directory.search(Query(ids: [""])))
    fails(.invalidInput, try directory.search(limit: 0))
    let patch: Object = [
      "emailAddresses": ["remove": [ids[0]], "add": [["value": "one@example.org"]]] as Object,
      "birthday": ["operation": "clear"],
    ]
    let updated = try directory.write(patch, id: id)
    #expect(updated["birthday"] is NSNull)
    #expect((updated["emailAddresses"] as? [Object])?.first?["identifier"] as? String == ids[1])
    fails(.conflict, try directory.write(patch, id: id))
    fails(.conflict, try directory.write(patch, id: "hildaur"))
    let group = try #require(directory.createGroup("Club")["identifier"] as? String)
    _ = try directory.rename(group, to: "New")
    for (add, changed) in [(true, true), (true, false), (false, true), (false, false)] {
      #expect(try directory.membership(group, contact: id, add: add)["changed"] as? Bool == changed)
      // A group holds source cards, so its members come back as such.
      let members = try directory.search(Query(group: group))
      #expect(members.count == (add ? 1 : 0))
      #expect(members.allSatisfy { $0["kind"] as? String == "source" })
    }
    _ = try directory.membership(group, contact: id, add: true)
    _ = try directory.deleteGroup(group)
    _ = try directory.delete(id)
    fails(.missing, try directory.get(id))
    fails(.missing, try directory.search(Query(group: group)))
  }
  @Test func testInvalidBeforeSave() throws {
    for patch: Object in [
      [:], ["givenName": NSNull()], ["givenName": "Bob", "gvenName": "X"], ["middleName": 3],
      ["birthday": ["month": 2, "day": 29, "year": 1900]], ["birthday": ["month": true, "day": 2]],
      ["imageData": "eA=="], ["emailAddresses": []],
      ["emailAddresses": ["replace": [], "remove": ["x"]]],
      ["emailAddresses": ["update": [["identifier": "x", "typo": "Y"]]]],
    ] {
      #expect(throws: (any Error).self) { try directory.write(patch, id: "hildaur") }
    }
    fails(.missing, try directory.write(["nickname": "Kim"], container: "bad"))
    _ = try directory.write(["nickname": "Kim"], id: "hildaur", dryRun: true)
    _ = try directory.delete("hildaur", dryRun: true)
    #expect(memory.saves == 0)
  }
  @Test func testLinksAndFailures() throws {
    let result = try directory.write(
      ["organizationName": "Échos 李 🎺", "contactType": "organization"], container: "remote")
    let id = try #require(result["identifier"] as? String)
    #expect(
      try directory.search(Query(organization: "echos"), limit: 1).first?["identifier"] as? String
        == id)
    // Identifiers are a filter. The result is sorted, and an unknown one is simply absent.
    #expect(
      try directory.search(Query(ids: [id, "missing", "hildaur", id])).compactMap {
        $0["identifier"] as? String
      } == ["hildaur", id])
    #expect(try directory.search(Query(ids: [])).isEmpty)
    memory.linked = ["hildaur": ["hildaur", id]]
    let sources = try directory.search(Query(sourcesOf: "hildaur"))
    #expect(sources.compactMap { $0["identifier"] as? String } == ["hildaur", id])
    #expect(sources.allSatisfy { $0["kind"] as? String == "source" })
    // Narrowing a contact's sources by container leaves the one card to write to.
    let remote = try directory.search(Query(container: "remote", sourcesOf: "hildaur"))
    #expect(remote.compactMap { $0["identifier"] as? String } == [id])
    #expect(remote.first?["containerIdentifier"] as? String == "remote")
    fails(.missing, try directory.search(Query(sourcesOf: "missing")))
    fails(.missing, try directory.search(Query(container: "missing")))
    // In the unified view a source identifier of a linked contact selects that contact.
    #expect(
      try directory.search(Query(ids: [id])).compactMap { $0["identifier"] as? String } == [
        "hildaur"
      ])
    // Other filters narrow a contact's sources like any list.
    #expect(
      try directory.search(Query(ids: [id], sourcesOf: "hildaur")).compactMap {
        $0["identifier"] as? String
      } == [id])
    #expect(
      try directory.search(Query(name: "Neilsen", sourcesOf: "hildaur")).compactMap {
        $0["identifier"] as? String
      } == ["hildaur"])
    // An unknown holder fails even when no identifier could match.
    fails(.missing, try directory.search(Query(ids: [], container: "missing")))
    fails(.missing, try directory.search(Query(ids: [], group: "missing")))
    fails(.missing, try directory.search(Query(ids: [], sourcesOf: "missing")))
    fails(.ambiguous, try directory.delete("hildaur"))
    fails(.conflict, try directory.membership("team", contact: id, add: true, source: true))
    #expect(try directory.search(Query(container: "remote")).count == 1)
    _ = try directory.membership("team", contact: "hildaur", add: true, source: true)
    #expect(
      try directory.search(Query(group: "team", container: "local")).compactMap {
        $0["identifier"] as? String
      } == ["hildaur"])
    #expect(try directory.search(Query(group: "team", container: "remote")).isEmpty)
    memory.ignore = true
    fails(
      .verificationFailed,
      try directory.membership("team", contact: "hildaur", add: false, source: true))
    fails(
      .verificationFailed,
      try directory.write(["givenName": "Different"], id: "hildaur", source: true)
    )
    memory.ignore = false
    memory.afterSave = NSError(domain: NSCocoaErrorDomain, code: 134092)
    fails(.uncertain, try directory.write(["nickname": "Changed"], id: "hildaur", source: true))
    #expect(memory.cards["hildaur"]?.contact.nickname == "Changed")
  }
  @Test func testProviderDropsLabel() throws {
    memory.normalize = { store, id in
      guard let copy = store.cards[id]?.contact.mutableCopy() as? CNMutableContact else { return }
      copy.emailAddresses = copy.emailAddresses.map { $0.settingLabel(nil) }
      store.cards[id] = Card(copy, id: id)
    }
    do {
      _ = try directory.write([
        "emailAddresses": [["label": ["custom": "Desk"], "value": "hildaur@example.org"] as Object]
      ])
      Issue.record("Acknowledged an incomplete write")
    } catch let error as Failure {
      #expect(error.code == .verificationFailed)
      #expect(error.paths == ["emailAddresses"])
      #expect(error.createdIdentifier == "new-1")
      #expect(memory.saves == 1)
    }
  }
  @Test func testSafeNativeContext() throws {
    let inner = NSError(
      domain: CNErrorDomain, code: 301,
      userInfo: [
        CNErrorUserInfoKeyPathsKey: ["birthday", "private"], NSLocalizedDescriptionKey: "private",
      ])
    memory.afterSave = NSError(
      domain: NSCocoaErrorDomain, code: 134040,
      userInfo: [CNErrorUserInfoValidationErrorsKey: [inner]])
    do {
      _ = try directory.write(["givenName": "private"], id: "hildaur")
      Issue.record("Missing error")
    } catch let error as Failure {
      #expect(error.code == .uncertain)
      #expect(error.nativeCode == 134040)
      #expect(error.domain == NSCocoaErrorDomain)
      #expect(error.paths == ["birthday"])
      #expect(try !String(decoding: JSONEncoder().encode(error), as: UTF8.self).contains("private"))
    }
  }
  @Test func testRichFields() throws {
    let urls = ["webcal:one", "mailto:two", "matrix:三"]
    let result = try directory.write([
      "phoneNumbers": [["value": "+1 202-555-0101 ext. 22"]],
      "urlAddresses": urls.map { ["value": $0] },
      "postalAddresses": [["value": ["city": "台北", "street": "2 Main"]]],
      "socialProfiles": [
        ["value": ["username": "Hildaur", "service": "Custom", "userIdentifier": "u1"]]
      ], "instantMessageAddresses": [["value": ["username": "XYZ", "service": "Other"]]],
      "contactRelations": [["value": "Cousin"]],
    ])
    #expect((result["urlAddresses"] as? [Object])?.compactMap { $0["value"] as? String } == urls)
    #expect(
      (result["phoneNumbers"] as? [Object])?.first?["value"] as? String == "+1 202-555-0101 ext. 22"
    )
    #expect(
      (result["socialProfiles"] as? [Object])?.first?["value"] as? [String: String] == [
        "username": "Hildaur", "service": "Custom", "userIdentifier": "u1", "urlString": "",
      ])
  }
  @Test func testFormattedAddresses() throws {
    let result = try directory.write([
      "postalAddresses": [
        [
          "value": [
            "street": "2 Main\nApt 4B", "city": "New York", "state": "NY", "postalCode": "10002",
            "country": "United States", "isoCountryCode": "us",
          ]
        ],
        [
          "value": [
            "street": "Ring 1", "city": "Wien", "postalCode": "1090",
            "isoCountryCode": "at",
          ]
        ],
      ]
    ])
    // Each country keeps its own layout.
    let entries = try #require(result["postalAddresses"] as? [Object])
    #expect(
      entries.map { $0["formatted"] as? String } == [
        "2 Main\nApt 4B\nNew York NY 10002\nUnited States", "Ring 1\n1090 Wien",
      ])
    // The formatted text is read-only.
    let id = try #require(result["identifier"] as? String)
    fails(
      .unsupportedField,
      try directory.write(
        ["postalAddresses": ["add": [["value": ["city": "Wien"], "formatted": "Wien"]]]], id: id,
        source: true))
  }
  @Test func testTimestamps() throws {
    let created = "2009-10-15T23:12:48Z"
    let changed = "2024-08-29T13:53:51Z"
    // Dates come only when asked for.
    #expect(try directory.get("hildaur")["creationDate"] == nil)
    let plain = try directory.get("hildaur", timestamps: true)
    #expect(plain["creationDate"] as? String == created)
    #expect(plain["modificationDate"] as? String == changed)
    // A card AddressBook does not know has none.
    let result = try directory.write(["givenName": "Linked"], container: "remote")
    let id = try #require(result["identifier"] as? String)
    #expect(try directory.get(id, source: true, timestamps: true)["creationDate"] is NSNull)
    // A contact spans its linked cards: the first creation and the last change.
    memory.stamps?[id] = Timestamps(
      creation: Date(timeIntervalSince1970: 1_000_000_000),
      modification: Date(timeIntervalSince1970: 1_800_000_000))
    memory.linked = ["hildaur": ["hildaur", id]]
    let unified = try directory.search(Query(ids: ["hildaur"]), timestamps: true)
    #expect(unified.first?["creationDate"] as? String == "2001-09-09T01:46:40Z")
    #expect(unified.first?["modificationDate"] as? String == "2027-01-15T08:00:00Z")
    // A source card keeps its own.
    let source = try directory.get("hildaur", source: true, timestamps: true)
    #expect(source["creationDate"] as? String == created)
    memory.me = "hildaur"
    #expect(
      try directory.me(timestamps: true)?["modificationDate"] as? String == "2027-01-15T08:00:00Z")
    memory.stamps = nil
    fails(.unavailable, try directory.search(timestamps: true))
    #expect(try directory.search(Query(ids: ["hildaur"])).count == 1)
  }
  @Test func testRejectedSaveIsDefinite() throws {
    for (code, expected): (Int, Failure.Code) in [
      (100, .access), (207, .unavailable), (500, .unavailable), (200, .missing), (201, .conflict),
      (301, .invalidInput),
    ] {
      memory.beforeSave = NSError(
        domain: CNErrorDomain, code: code, userInfo: [CNErrorUserInfoKeyPathsKey: ["nickname"]])
      do {
        _ = try directory.write(["nickname": "Kim"], id: "hildaur", source: true)
        Issue.record("Missing error")
      } catch let error as Failure {
        #expect(error.code == expected)
        #expect(error.nativeCode == code)
        #expect(error.paths == ["nickname"])
      }
    }
    // A communication failure names no outcome, so it stays uncertain.
    memory.beforeSave = NSError(domain: CNErrorDomain, code: 1)
    fails(.uncertain, try directory.write(["nickname": "Kim"], id: "hildaur", source: true))
    #expect(memory.saves == 0)
    #expect(memory.cards["hildaur"]?.contact.nickname == "")
  }
  @Test func testImageVerification() throws {
    _ = try directory.write(["imageData": png], id: "hildaur", source: true)
    #expect(try directory.image("hildaur", source: true) == Data(base64Encoded: png))
    // An account that stores a different complete encoding still took the new picture.
    memory.normalize = { store, id in
      guard let copy = store.cards[id]?.contact.mutableCopy() as? CNMutableContact,
        copy.imageData != nil
      else { return }
      copy.imageData = Data(base64Encoded: gif)
      store.cards[id] = Card(copy, id: id)
    }
    _ = try directory.write(["imageData": png], id: "hildaur", source: true)
    #expect(try directory.image("hildaur", source: true) == Data(base64Encoded: gif))
    // The same bytes as before mean nothing changed, and junk is not a picture.
    memory.normalize = nil
    memory.ignore = true
    fails(.verificationFailed, try directory.write(["imageData": png], id: "hildaur", source: true))
    memory.ignore = false
    memory.normalize = { store, id in
      guard let copy = store.cards[id]?.contact.mutableCopy() as? CNMutableContact else { return }
      copy.imageData = Data("junk".utf8)
      store.cards[id] = Card(copy, id: id)
    }
    fails(.verificationFailed, try directory.write(["imageData": png], id: "hildaur", source: true))
    memory.normalize = nil
    _ = try directory.write(["imageData": ["operation": "clear"]], id: "hildaur", source: true)
    #expect(try directory.image("hildaur", source: true) == nil)
  }
  @Test func testDirectLookupsAndLimits() throws {
    for name in ["B", "C", "D"] { _ = try directory.write(["givenName": name]) }
    memory.scans = 0
    #expect(try directory.search(Query(ids: [])).isEmpty)
    #expect(try directory.get("hildaur", source: true)["containerIdentifier"] as? String == "local")
    _ = try directory.write(["nickname": "Lex"], id: "hildaur", source: true)
    _ = try directory.delete("new-3", source: true)
    fails(.missing, try directory.get("new-3", source: true))
    // Exact source targets never enumerate a container.
    #expect(memory.scans == 0)
    let limited = try directory.search(source: true, limit: 2)
    #expect(limited.compactMap { $0["identifier"] as? String } == ["hildaur", "new-1"])
    #expect(limited.allSatisfy { $0["containerIdentifier"] as? String == "local" })
    #expect(try directory.search(Query(name: "B"), limit: 5).count == 1)
    #expect(try directory.search(source: true).count == 3)
    // A unified target has to compare against every visible source ID.
    _ = try directory.write(["nickname": "Al"], id: "hildaur")
    #expect(memory.scans > 0)
    // A store that cannot answer directly falls back to that same pass.
    memory.locations["hildaur"] = nil
    fails(.missing, try directory.write(["nickname": "Al"], id: "hildaur", source: true))
  }
  @Test func testMatching() throws {
    let card = try directory.write([
      "givenName": "Zoë", "familyName": "Baker", "organizationName": "Studio North",
      "jobTitle": "Director", "emailAddresses": [["label": "work", "value": "zoe@example.org"]],
      "phoneNumbers": [["value": "+1 (202) 555-0101"]],
      "postalAddresses": [["value": ["city": "Portland", "street": "2 Main"]]],
      "urlAddresses": [["value": "https://example.org/zoe"]],
    ])
    let id = try #require(card["identifier"] as? String)
    func found(_ query: Query) throws -> [String] {
      try directory.search(query).compactMap { $0["identifier"] as? String }
    }
    // Text may sit anywhere on a card. Case and accents are ignored and every word must appear.
    for text in ["zoe", "BAKER", "studio", "direct", "portland", "example.org/zoe", "north zoë"] {
      #expect(try found(Query(text)) == [id], "\(text)")
    }
    #expect(try found(Query("hildaur neilsen")) == ["hildaur"])
    #expect(try found(Query("zoe neilsen")).isEmpty)
    #expect(try found(Query("example.org")) == ["hildaur", id])
    // A phone number matches on its digits, however either side is punctuated.
    for text in ["2025550101", "202.555.0101", "(202) 555 0101", "555-0101", "+1 202 555 0101"] {
      #expect(try found(Query(text)) == [id], "\(text)")
    }
    #expect(try found(Query("555-0199")).isEmpty)
    // Labels and kinds are not text to find.
    for text in ["work", "person", "Project desk"] { #expect(try found(Query(text)).isEmpty) }
    // A whole identifier finds its card, as get would. Part of one does not, and
    // nor does the identifier of a value on the card.
    #expect(try found(Query(id)) == [id])
    #expect(try found(Query(" \(id) ")) == [id])
    #expect(try found(Query(String(id.dropLast()))).isEmpty)
    #expect(try found(Query(id, name: "hildaur")).isEmpty)
    let entry = try #require((card["emailAddresses"] as? [Object])?.first?["identifier"] as? String)
    #expect(try found(Query(entry)).isEmpty)
    // A name is looked up from the start of a word, whatever its case or accents.
    for name in ["baker", "BAK", "zoe", "Zoë B"] { #expect(try found(Query(name: name)) == [id]) }
    #expect(try found(Query(name: "hildaur neilsen")) == ["hildaur"])
    for name in ["ake", "studio", "zoe neilsen"] { #expect(try found(Query(name: name)).isEmpty) }
    // An email address and a phone number are looked up whole, in any case or format.
    #expect(try found(Query(email: "ZOE@EXAMPLE.ORG")) == [id])
    for partial in ["zoe", "example.org", "ZOE@"] {
      #expect(try found(Query(email: partial)).isEmpty)
    }
    for number in ["+1 (202) 555-0101", "12025550101", "202.555.0101"] {
      #expect(try found(Query(phone: number)) == [id], "\(number)")
    }
    for partial in ["0101", "555", "202"] { #expect(try found(Query(phone: partial)).isEmpty) }
    // The organization has no such lookup, so its text may sit anywhere.
    #expect(try found(Query(organization: "studio")) == [id])
    #expect(try found(Query(organization: "NORTH")) == [id])
    #expect(try found(Query("portland", name: "zoe", organization: "north")) == [id])
    #expect(try found(Query("portland", name: "hildaur")).isEmpty)
    // A picture comes back as base64 when asked for.
    _ = try directory.write(["imageData": png], id: id, source: true)
    #expect(try directory.search(Query(ids: [id]), images: true)[0]["imageData"] as? String == png)
    #expect(try directory.search(Query(ids: [id]))[0]["imageData"] == nil)
  }
  @Test func testSharedInput() throws {
    // Each dash takes one line in order, and the list takes the lines that remain.
    let (texts, ids) = try assign(
      "Neilsen\r\nhildaur@example.org\nA\n\nB\n", to: ["-", "-", nil, "north"],
      list: ["first", "-"])
    #expect(texts == ["Neilsen", "hildaur@example.org", nil, "north"])
    #expect(ids == ["first", "A", "B"])
    #expect(try assign("", to: [nil], list: ["-"]).1.isEmpty)
    #expect(try assign("", to: ["-"], list: []).0 == [""])
    #expect(try assign("only", to: ["-"], list: []).0 == ["only"])
    #expect(throws: Failure.self) { try assign("one", to: ["-", "-"], list: []) }
    #expect(throws: Failure.self) { try assign("one\ntwo\n", to: ["-"], list: []) }
    #expect(throws: Failure.self) { try assign("a\n", to: [], list: ["-", "-"]) }
  }
  @Test func testTerminalText() {
    #expect(safe("a\tb\u{1B}[31m\u{9B}c\u{7F}\u{2028}d\r\n") == "a b [31m c  d  ")
    // cspell:disable-next-line
    for kept in ["می\u{200C}خواهم", "👨\u{200D}👩\u{200D}👧", "🏴\u{E0067}\u{E0062}\u{E007F}", "Zoë"] {
      #expect(safe(kept) == kept)
    }
    setlocale(LC_CTYPE, "UTF-8")
    #expect(columns("Zoë") == 3)
    #expect(columns("李小龍") == 6)
    #expect(columns("👨\u{200D}👩\u{200D}👧") == 2)
    #expect(columns("e\u{301}") == 1)
  }
  @Test func testVCard() throws {
    for version in ["3.0", "4.0"] {
      let photo = png
      let lines = [
        "BEGIN:VCARD", "VERSION:" + version, "N:Neilsen;Hildaur;;;", "FN:Hildaur Neilsen",
        "item1.EMAIL:hildaur@example.org", "item1.X-ABLabel:Desk\\, 🎶", "X-CARDIO-TEST:unrelated",
        "ORG:Stü", " dio\\; North",
        version == "3.0" ? "BDAY;X-APPLE-OMIT-YEAR=1604:1604-02-29" : "BDAY:--0229",
        version == "3.0"
          ? "PHOTO;ENCODING=b;TYPE=PNG:" + photo : "PHOTO:data:image/png;base64," + photo,
        "END:VCARD", "",
      ]
      let original = try #require(
        CNContactVCardSerialization.contacts(with: Data(lines.joined(separator: "\r\n").utf8)).first
      )
      let data = try CNContactVCardSerialization.data(with: [original])
      let output = String(decoding: data, as: UTF8.self)
      let saved = try #require(CNContactVCardSerialization.contacts(with: data).first)
      #expect(saved.emailAddresses.first?.value == "hildaur@example.org")
      #expect(saved.emailAddresses.first?.label == original.emailAddresses.first?.label)
      #expect(saved.organizationName == original.organizationName)
      #expect(saved.birthday?.year == nil)
      #expect(saved.birthday?.day == 29)
      #expect(saved.birthday?.month == 2)
      #expect(output.contains("VERSION:"))
      if version == "3.0" {
        #expect(original.imageData != nil)
        #expect(saved.emailAddresses.first?.label == "Desk, 🎶")
        #expect(saved.organizationName == "Stüdio; North")
      }
      print(
        "vCard", version, output.split(whereSeparator: \.isNewline).prefix(2), "photo before/after",
        original.imageData != nil, saved.imageData != nil, "extension",
        output.contains("X-CARDIO-TEST"))
    }
  }
}
