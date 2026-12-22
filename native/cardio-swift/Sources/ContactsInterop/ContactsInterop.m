#import "ContactsInterop.h"

CNContact *CardioFetchMe(CNContactStore *store, NSArray<id<CNKeyDescriptor>> *keys,
                         NSError **error) {
    return [store unifiedMeContactWithKeysToFetch:keys error:error];
}
