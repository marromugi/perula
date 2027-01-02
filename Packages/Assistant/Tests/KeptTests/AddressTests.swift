import Foundation
import Kept
import Testing

struct AddressTests {
  private let onMap = KeptItem.Shop(
    name: "あおば食堂", address: "架空県青葉市本町1-2-3", station: "架空駅から約300m", latitude: 35,
    longitude: 135, isSure: true)
  private func item(_ place: String?, _ source: Fact.Source, _ shops: [KeptItem.Shop])
    -> KeptItem
  {
    var filed = Filed(project: UUID())
    filed.set(Filed.place, place, source)
    return KeptItem(shops: shops, filed: filed)
  }

  @Test(arguments: [
    "架空県青葉市本町1-2-3", "青葉市本町１丁目２番３号", "〒000-0000 架空県青葉市本町1−2 青葉ビル 3階", "架空県青葉市大字岬 333",
    "架空県青葉郡岬村333", "青葉市青葉駅1丁目2",
  ])
  func tellsAnAddress(_ words: String) { #expect(Address.isWritten(in: words)) }

  @Test(arguments: [
    "架空駅", "架空駅から徒歩 12 分", "青葉市 徒歩5分", "青葉市の駅から徒歩5分", "町田駅出口3", "青葉市本町", "山の中", "市内で3か所",
  ])
  func tellsWhatIsNone(_ words: String) { #expect(!Address.isWritten(in: words)) }

  @Test(arguments: [
    ("〒000-0000, 架空県青葉市, 本町7-20", "架空県青葉市本町7-20"), ("架空県青葉市, 本町", "架空県青葉市本町"),
    ("〒000-0000, 北海道青葉市, 本町1丁目1-27 青葉会館", "北海道青葉市本町1丁目1-27 青葉会館"),
    ("架空県青葉市本町1-2-3", "架空県青葉市本町1-2-3"),
    ("1 Made Up Street, Springfield", "1 Made Up Street, Springfield"),
  ])
  func writesWhatTheMapHasAsInJapan(_ onMap: String, _ shown: String) {
    #expect(Address.plain(onMap) == shown)
  }

  @Test func putsTheAddressOnTheMapBeforeTheWayFromAStation() {
    let address = item("架空駅から徒歩5分", .written, [onMap]).address
    #expect(address?.text == onMap.address && address?.spot == onMap)
    #expect(address?.remark == nil && address?.isGuessed == false)
  }
  @Test func putsWhatAPersonWroteBeforeTheMap() {
    let address = item("架空県青葉市港町4-5", .said, [onMap]).address
    #expect(address?.text == "架空県青葉市港町4-5" && address?.spot.name == "架空県青葉市港町4-5")
    #expect(address?.spot.latitude == nil)
  }
  @Test func keepsWhatAPersonWroteBesideTheAddress() {
    let address = item("裏口から入る", .said, [onMap]).address
    #expect(address?.text == onMap.address && address?.remark == "裏口から入る")
  }
  @Test func takesAnAddressFromThePageWithoutTheMap() {
    #expect(item("架空県青葉市港町4-5", .written, []).address?.text == "架空県青葉市港町4-5")
    #expect(item("架空県青葉市港町4-5", .guessed, []).address?.isGuessed == true)
  }
  @Test func saysWhenTheMapMayHaveAnotherShop() {
    var other = onMap
    other.isSure = false
    #expect(item(nil, .written, [other]).address?.isGuessed == true)
  }
  @Test func hasNoneWithoutOneOrWithSeveral() {
    #expect(item("架空駅", .written, []).address == nil && KeptItem().address == nil)
    #expect(item(nil, .written, [onMap, onMap]).address == nil)
  }
}
