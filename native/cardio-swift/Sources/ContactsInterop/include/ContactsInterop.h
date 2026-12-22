#import <Contacts/Contacts.h>

NS_ASSUME_NONNULL_BEGIN

/// Keep the framework's nil-without-error result distinct from a failed fetch.
CNContact * _Nullable CardioFetchMe(CNContactStore *store,
                                    NSArray<id<CNKeyDescriptor>> *keys,
                                    NSError **error);

NS_ASSUME_NONNULL_END
