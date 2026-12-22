#import <Contacts/Contacts.h>

NS_ASSUME_NONNULL_BEGIN

/// Keep the framework's nil-without-error result distinct from a failed fetch.
CNContact * _Nullable CardioFetchMe(CNContactStore *store,
                                    NSArray<id<CNKeyDescriptor>> *keys,
                                    NSError **error);

/// Creation and modification dates by identifier, under the keys `creation`
/// and `modification`. Contacts has no public API for either, so they come from
/// AddressBook. A unified contact spans its linked cards. An identifier that
/// AddressBook does not know is absent. Nil means AddressBook would not open.
NSDictionary<NSString *, NSDictionary<NSString *, NSDate *> *> * _Nullable CardioTimestamps(
    NSArray<NSString *> *identifiers, BOOL unified);

NS_ASSUME_NONNULL_END
