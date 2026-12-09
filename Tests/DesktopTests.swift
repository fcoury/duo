import Foundation

func testDesktop() throws {
    let native = Resolution(width:6144, height:2560, pixelsWide:6144, pixelsHigh:2560, milliHz:120000)
    let retina = Resolution(width:3072, height:1280, pixelsWide:6144, pixelsHigh:2560, milliHz:120000)
    let half = Resolution(width:3072, height:2560, pixelsWide:3072, pixelsHigh:2560, milliHz:120000)
    let low = Resolution(width:3072, height:1280, pixelsWide:3072, pixelsHigh:1280, milliHz:120000)
    let slow = Resolution(width:6144, height:2560, pixelsWide:6144, pixelsHigh:2560, milliHz:60000)
    assert(!retina.matches(low) && !native.matches(retina) && !native.matches(slow))
    func screen(_ mode: Resolution, _ x: Int32 = 0, _ y: Int32 = 0) -> ScreenLayout {
        ScreenLayout(mode: mode, x: x, y: y, rotation: 0)
    }
    let full = Geometry(kind:.full, screens:["D":screen(native), "B":screen(low,2141,-1280)])
    let reset = Geometry(kind:.full, screens:["B":screen(low), "D":screen(retina,-3072)])
    let split = Geometry(kind:.split, screens:["D":screen(half), "B":screen(low,0,-1280)])
    let lidClosed = Geometry(kind:.full, screens:["D":screen(native)])
    assert(full.key == reset.key && !full.matches(reset))
    assert(full.key != split.key && lidClosed.key != full.key)
    var watch = LayoutWatch()
    assert(watch.observe(full,now:0,saved:false) == .wait)
    assert(watch.observe(full,now:4,saved:false) == .learn)
    watch.leaving()
    assert(!watch.canCapture(full))
    assert(watch.observe(nil,now:7,saved:false) == .wait)
    assert(watch.observe(split,now:8,saved:false) == .wait)
    assert(watch.observe(split,now:12,saved:false) == .learn)
    // Passive return: changing bounds and missing displays restart the settling timer.
    assert(watch.observe(lidClosed,now:14,saved:false) == .wait)
    assert(watch.observe(reset,now:16,saved:true) == .wait)
    assert(!watch.canCapture(reset))
    assert(watch.observe(reset,now:18,saved:true) == .wait)
    assert(watch.observe(reset,now:20,saved:true) == .restore)
    watch.settled(reset,now:21,protect:true)
    assert(watch.observe(reset,now:40,saved:true) == .wait && !watch.canCapture(reset))
    watch.settled(full,now:41,protect:false)
    assert(watch.observe(full,now:45,saved:true) == .learn)
    // A user arranging screens within the current mode should not trigger a restore.
    assert(watch.observe(reset,now:46,saved:true) == .wait)
    assert(watch.observe(reset,now:50,saved:true) == .learn)
    assert(watch.observe(nil,now:51,saved:false) == .wait)
    assert(watch.observe(reset,now:53,saved:true) == .wait)
    assert(watch.observe(reset,now:58,saved:true) == .restore)

    let id = WindowKey(pid:15,launched:Date(),number:42)
    let reused = WindowKey(pid:id.pid,launched:id.launched.addingTimeInterval(10),number:id.number)
    let pos = CGRect(x:3200,y:-600,width:500,height:400)
    let moved = CGRect(x:10,y:80,width:320,height:200)
    let original = Layout(geometry:full,windows:[id:pos])
    assert(original.targets(in:[id:moved]) == [id:pos])
    assert(original.targets(in:[id:pos]).isEmpty)
    assert(original.targets(in:[reused:moved]).isEmpty)
    assert(Layout(geometry:split,windows:[id:pos]).targets(in:[id:moved]).isEmpty)
    var store = Layouts()
    assert(store.save(original,running:{ _ in true }))
    assert(!store.save(Layout(geometry:full,windows:[:]),running:{ _ in true }))
    assert(store.save(Layout(geometry:split,windows:[id:moved]),running:{ _ in true }))
    let data = try PropertyListEncoder().encode(store)
    let copy = try PropertyListDecoder().decode(Layouts.self,from:data)
    assert(copy.profiles[full.key] == original)
    assert(copy.profiles[split.key]?.windows[id] == moved)
    assert(store.save(Layout(geometry:full,windows:[:]),running:{ _ in false }))
    assert(store.profiles[full.key]?.windows.isEmpty == true)

    let display = Fake()
    var captures = [State]()
    let originalState = display.state
    for (action, live) in [(Action.split,false),(.left,true),(.split,true),(.toggle,true)] {
        _ = try perform(action,pair:Pair(left:.thunderbolt,right:.dp1),on:display,live:live,
                        wait:{ _ in },beforeVideo:{ s in
            assert(display.commands.isEmpty)
            captures.append(s)
        })
    }
    assert(captures == [originalState])
    print("PASS · desktop capture order, external transitions, scale, arrangements, protected profiles and window identities")
}
