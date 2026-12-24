// Порядок эмодзи родного меню: печатает системный список macOS по разделам. Нужен только при сборке ресурса Resources/emoji.txt.
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
static NSString *methods(Class c) { unsigned n = 0; Method *l = class_copyMethodList(c, &n); NSMutableArray *a = [NSMutableArray new]; for (unsigned i = 0; i < n; i++) [a addObject:NSStringFromSelector(method_getName(l[i]))]; return [a componentsJoinedByString:@" "]; }
static id call(id o, NSString *s, id x) { SEL q = NSSelectorFromString(s); if (![o respondsToSelector:q]) return nil; return x ? [o performSelector:q withObject:x] : [o performSelector:q]; }
int main(void) { @autoreleasepool {
    dlopen("/System/Library/PrivateFrameworks/EmojiFoundation.framework/EmojiFoundation", RTLD_NOW);
    Class cat = NSClassFromString(@"EMFEmojiCategory"), loc = NSClassFromString(@"EMFEmojiLocaleData");
    printf("EMOJI-CLASS %s\nEMOJI-INST %s\nEMOJI-LOCALE %s\n", methods(object_getClass(cat)).UTF8String, methods(cat).UTF8String, methods(object_getClass(loc)).UTF8String);
    id l = call(loc, @"emojiLocaleDataWithLocaleIdentifier:", @"ru_RU");
    for (NSString *n in @[@"People", @"Nature", @"FoodAndDrink", @"Celebration", @"Activity", @"TravelAndPlaces", @"Objects", @"Symbols", @"Flags"]) {
        id a = call(cat, [n stringByAppendingString:@"Emoji"], nil);
        if ([a isKindOfClass:NSArray.class] && [[a firstObject] isKindOfClass:NSString.class]) printf("EMOJI-LIST %sEmoji %lu %s\n", n.UTF8String, (unsigned long)[a count], [a componentsJoinedByString:@" "].UTF8String);
    }
    for (NSString *i in call(cat, @"categoryIdentifierList", nil)) {
        id c = call(cat, @"categoryWithIdentifier:", i); NSArray *t = l ? call(c, @"emojiTokensForLocaleData:", l) : nil; NSMutableArray *s = [NSMutableArray new];
        for (id k in t) { id x = call(k, @"string", nil); if (x) [s addObject:x]; }
        printf("EMOJI-RAW %s [%s] %lu %s\n", i.UTF8String, [[call(c, @"localizedName", nil) description] UTF8String], (unsigned long)s.count, [s componentsJoinedByString:@" "].UTF8String);
    }
} return 0; }
