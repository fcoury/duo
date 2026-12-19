func testMacDisplayConnection() {
    typealias Screen = MacDisplayConnection.Screen
    let target = DellDisplayID(model: 0x439f, serial: 123)
    func dell(_ id: UInt32, _ identity: DellDisplayID = target, active: Bool = true) -> Screen {
        Screen(id: id, dell: identity, physical: false, active: active, online: active, mirrored: false)
    }
    let laptop = Screen(id: 1, dell: nil, physical: true, active: true, online: true, mirrored: false)
    let virtual = Screen(id: 2, dell: nil, physical: false, active: true, online: true, mirrored: false)
    var asleep = laptop
    asleep.active = false
    var mirrored = laptop
    mirrored.mirrored = true
    var inventory = [Screen]()
    var changes = [(UInt32, Bool)]()
    var mac = MacDisplayConnection(fullScreenDell: { ("Dell-123", 5) }, screens: { inventory },
                                  configure: { changes.append(($0, $1)) })
    for invalid in [[dell(5)], [dell(5), virtual], [dell(5), asleep], [dell(5), mirrored],
                    [dell(5, active: false), laptop], [dell(5), dell(8), laptop],
                    [dell(5, DellDisplayID(model: 0x439f, serial: 0)), laptop],
                    [dell(5, DellDisplayID(model: 0x439f, serial: 456)), laptop],
                    [dell(9), laptop]] {
        inventory = invalid
        assert((try? mac.disconnect()) == nil)
    }
    assert(changes.isEmpty)
    inventory = [dell(5), laptop]
    assert(mac.hasBackup())
    assert((try? mac.disconnect()) == target)
    assert(changes.count == 1 && changes[0] == (5, false))

    // The old display number can be reused. Reconnect only the same model
    // and serial, even if the DDC and NSScreen lookups are unavailable.
    mac.fullScreenDell = { fatalError("Reconnect must not require NSScreen") }
    inventory = [dell(5, DellDisplayID(model: target.model, serial: 456), active: false),
                 dell(6, DellDisplayID(model: 0x439e, serial: target.serial), active: false)]
    assert(!mac.hasBackup() && !mac.isActive(target))
    assert((try? mac.reconnect(target)) == false)
    inventory = [dell(8, active: false), dell(9, active: false)]
    assert((try? mac.reconnect(target)) == nil && changes.count == 1)
    inventory = [dell(8, active: false)]
    assert((try? mac.reconnect(target)) == false)
    assert(changes.count == 2 && changes[1] == (8, true))
    inventory[0].online = true
    assert((try? mac.reconnect(target)) == false)
    inventory[0].active = true
    assert(mac.isActive(target) && (try? mac.reconnect(target)) == true)
    assert(changes.count == 2)
    print("PASS · safe Dell disconnect, offline identity, display renumbering and reconnect confirmation")
}
