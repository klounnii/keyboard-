// Порядок эмодзи родного меню: печатает системный список по разделам. Нужен только при сборке ресурса Resources/emoji.txt.
import Foundation
dlopen("/System/Library/PrivateFrameworks/EmojiFoundation.framework/EmojiFoundation", RTLD_NOW)
func methods(_ c: AnyClass) -> [String] { var n: UInt32 = 0; guard let l = class_copyMethodList(c, &n) else { return [] }; return (0..<Int(n)).map { NSStringFromSelector(method_getName(l[$0])) }.sorted() }
guard let cat = NSClassFromString("EMFEmojiCategory") as? NSObject.Type else { print("EMOJI нет EMFEmojiCategory"); exit(0) }
print("EMOJI-CLASS", methods(object_getClass(cat)!).joined(separator: " ")); print("EMOJI-INST", methods(cat).joined(separator: " "))
if let t = NSClassFromString("EMFEmojiToken") { print("EMOJI-TOKEN", methods(t).joined(separator: " ")) }
func call(_ o: NSObject, _ s: String, _ a: Any? = nil) -> Any? { let q = NSSelectorFromString(s); guard o.responds(to: q) else { return nil }; return (a == nil ? o.perform(q) : o.perform(q, with: a))?.takeUnretainedValue() }
var locale: Any?
if let l = NSClassFromString("EMFEmojiLocaleData") as? NSObject.Type { print("EMOJI-LOCALE", methods(object_getClass(l)!).joined(separator: " ")); locale = call(l, "emojiLocaleDataWithLocaleIdentifier:", "ru_RU") }
for id in (call(cat, "categoryIdentifierList") as? [String]) ?? [] {
    guard let c = call(cat, "categoryWithIdentifier:", id) as? NSObject else { print("EMOJI-RAW", id, "нет"); continue }
    let list = (locale.flatMap { call(c, "emojiTokensForLocaleData:", $0) } ?? call(c, "emoji")) as? [NSObject] ?? []
    print("EMOJI-RAW", id, call(c, "localizedName") ?? "-", list.count, list.map { t in ((call(t, "string") as? String) ?? "?") + ((call(t, "supportsSkinToneVariants") != nil) ? "" : "") }.joined(separator: " "))
}
for n in ["PeopleEmoji", "NatureEmoji", "FoodAndDrinkEmoji", "CelebrationEmoji", "ActivityEmoji", "TravelAndPlacesEmoji", "ObjectsEmoji", "SymbolsEmoji", "FlagsEmoji", "ProfessionEmoji", "PrepopulatedEmoji", "DingbatVariantsEmoji", "SkinToneEmoji", "GenderEmoji", "NoneVariantEmoji", "CoupleMultiSkinToneEmoji", "MultiPersonFamilySkinToneEmoji"] { if let a = call(cat, n) as? [String] { print("EMOJI-LIST", n, a.count, a.joined(separator: " ")) } }
