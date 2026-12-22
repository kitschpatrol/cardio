import Contacts
import Foundation

extension Directory {
  public func image(_ id: String, source: Bool = false, thumbnail: Bool = false) throws -> Data? {
    try check()
    let key = thumbnail ? CNContactThumbnailImageDataKey : CNContactImageDataKey
    let card = try ordered(
      [id], source: source,
      keys: [CNContactIdentifierKey as CNKeyDescriptor, key as CNKeyDescriptor])[0]
    guard card.contact.isKeyAvailable(key) else {
      throw Failure(.unavailable, "Image key unavailable.")
    }
    return thumbnail ? card.contact.thumbnailImageData : card.contact.imageData
  }
  public func export(_ ids: [String], source: Bool = false) throws -> Data {
    try check()
    let descriptor = CNContactVCardSerialization.descriptorForRequiredKeys()
    let cards = try ordered(
      ids, source: source, keys: [CNContactIdentifierKey as CNKeyDescriptor, descriptor])
    guard cards.allSatisfy({ $0.contact.areKeysAvailable([descriptor]) }) else {
      throw Failure(.unavailable, "vCard properties unavailable.")
    }
    return try CNContactVCardSerialization.data(with: cards.map(\.contact))
  }
}
