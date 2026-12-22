#import "ContactsInterop.h"
#import <AddressBook/AddressBook.h>

CNContact *CardioFetchMe(CNContactStore *store, NSArray<id<CNKeyDescriptor>> *keys,
                         NSError **error) {
    return [store unifiedMeContactWithKeysToFetch:keys error:error];
}

// AddressBook is deprecated, but it alone records when a card was created and last changed.
#pragma clang diagnostic push
// cspell:disable-next-line
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
NSDictionary<NSString *, NSDictionary<NSString *, NSDate *> *> *CardioTimestamps(
    NSArray<NSString *> *identifiers, BOOL unified) {
    ABAddressBook *book = [ABAddressBook sharedAddressBook];
    if (book == nil) {
        return nil;
    }
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    for (NSString *identifier in identifiers) {
        ABRecord *record = [book recordForUniqueId:identifier];
        if (![record isKindOfClass:[ABPerson class]]) {
            continue;
        }
        NSMutableSet<ABPerson *> *people = [NSMutableSet setWithObject:(ABPerson *)record];
        if (unified) {
            [people addObjectsFromArray:[(ABPerson *)record linkedPeople]];
        }
        // The earliest creation and the latest change across the linked cards.
        NSDate *creation = nil;
        NSDate *modification = nil;
        for (ABPerson *person in people) {
            id created = [person valueForProperty:kABCreationDateProperty];
            id modified = [person valueForProperty:kABModificationDateProperty];
            if ([created isKindOfClass:[NSDate class]]) {
                creation = creation == nil ? created : [creation earlierDate:created];
            }
            if ([modified isKindOfClass:[NSDate class]]) {
                modification = modification == nil ? modified : [modification laterDate:modified];
            }
        }
        NSMutableDictionary *dates = [NSMutableDictionary dictionary];
        dates[@"creation"] = creation;
        dates[@"modification"] = modification;
        result[identifier] = dates;
    }
    return result;
}
#pragma clang diagnostic pop
