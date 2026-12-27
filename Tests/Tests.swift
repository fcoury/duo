import Foundation
import Carbon

func testLoginLaunch() {
    func event(_ id: AEEventID) -> NSAppleEventDescriptor {
        NSAppleEventDescriptor(eventClass: kCoreEventClass, eventID: id, targetDescriptor: nil,
                               returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
    }
    let open = event(kAEOpenApplication)
    assert(!LoginItem.isLoginLaunch(nil))
    assert(!LoginItem.isLoginLaunch(open))
    let login = NSAppleEventDescriptor(enumCode: keyAELaunchedAsLogInItem)
    open.setParam(login, forKeyword: keyAEPropData)
    assert(LoginItem.isLoginLaunch(open))
    let reopen = event(kAEReopenApplication)
    reopen.setParam(login, forKeyword: keyAEPropData)
    assert(!LoginItem.isLoginLaunch(reopen))
    print("PASS · quiet login launch, normal manual launch and reopen")
}

final class Fake: DisplayLink {
    var state = State(input:0x1919, layout:0, panes:0x6733, usb:0x0140)
    var commands = [Command]()
    var droppedReads = 0
    var blocked = false
    var ignored = false
    var failedSend = false
    var recall: UInt16?
    var recalledMain: Port?
    func snapshot() throws -> State {
        if blocked { throw Problem("no unique target") }
        if droppedReads > 0 && !commands.isEmpty {
            droppedReads -= 1
            throw Problem("reconnecting")
        }
        return state
    }
    func send(_ command: Command) throws {
        commands.append(command)
        if failedSend { throw Problem("uncertain delivery") }
        if !ignored { state = command.applying(to: state) }
        if case .layout = command {
            if let recall { state.panes = recall }
            if let recalledMain { state.input = (state.input & 0xff00) | recalledMain.rawValue }
        }
    }
    @discardableResult
    func run(_ action: Action, _ live: Bool = true, _ pair: Pair = Pair(left:.thunderbolt,right:.dp1)) throws -> Outcome {
        try perform(action,pair:pair,on:self,live:live,wait:{_ in})
    }
}

func rejects(_ action: () throws -> Outcome) {
    do { _ = try action(); fatalError("Should have refused") } catch {}
}

@main struct Tests {
    static func main() throws {
        testLoginLaunch()
        try testInputShortcuts()
        try testPIP()
        dividerTests()
        arrivalTests()
        try dividerSwitchTests()
        try testDesktop()
        testMacDisplayConnection()
        testDisplayWatcher()
        try testEventHooks()
        let fixture = try String(contentsOfFile:"hardware/u5226kw-full.txt", encoding:.utf8)
        let packets = fixture.components(separatedBy:"\n").filter { $0.hasPrefix("6e ") }
        assert(packets.count == 4)
        let values: [UInt16] = [0x1919, 0, 0x6733, 0x0140]
        for (i,line) in packets.enumerated() {
            let b = line.split(separator:" ").map { UInt8($0,radix:16)! }
            let reg = Register.allCases[i]
            assert(Packet.decode(b,for:reg) == values[i])
            for n in b.indices {
                var corrupted = b
                corrupted[n] ^= 1
                assert(Packet.decode(corrupted,for:reg) == nil)
                assert(Packet.decode(Array(b.prefix(n)),for:reg) == nil)
            }
            assert(Packet.decode(b,for:Register.allCases[(i+1)%4]) == nil)
        }
        assert(Command.usb.frame == [0x84,3,0xe7,0xff,0,0xa0])
        assert(Command.layout(.split).frame == [0x84,3,0xe9,0,0x24,0x75])
        assert(Command.layout(.pipSmall).frame == [0x84,3,0xe9,0,0x21,0x70])
        assert(Command.layout(.pipLarge).frame == [0x84,3,0xe9,0,0x22,0x73])
        assert(Command.swap.frame == [0x84,3,0xe5,0xf0,0x10,0xbd])
        assert(Packet.get(.input) == [0x82,1,0x60,0xdc])
        print("PASS · real Dell replies, corruption, truncation, checksums and golden frames")

        var edid = [UInt8](repeating:0,count:128)
        func fix() { edid[127] = 0 &- edid.prefix(127).reduce(0, &+) }
        edid.replaceSubrange(0..<10,with:[0,255,255,255,255,255,255,0,0x10,0xac])
        edid[57] = 0xfc
        edid.replaceSubrange(59..<72,with:Array("DELL U5226KW\n".utf8))
        fix()
        assert(isTarget(edid) == 1)
        edid[10] ^= 1
        assert(isTarget(edid) == 0)
        edid[75] = 0xff; edid[77] = 65; fix()
        let id = identity(edid)
        edid[11] ^= 1; fix()
        assert(identity(edid) == id && isTarget(edid) == 1)
        edid[77] += 1; fix()
        assert(identity(edid) != id)
        edid[68] += 1; fix()
        assert(isTarget(edid) == 0)
        edid[68] -= 1; edid[9] = 0; fix()
        assert(isTarget(edid) == 0)
        print("PASS · EDID validation, model isolation and identity across mode changes")

        let observed = Fake()
        observed.state.usb = 0x2140
        try observed.run(.split)
        assert(observed.commands == [.layout(.split), .secondary(0x672f)])
        assert(observed.state == State(input:0x1919, layout:0x24, panes:0x672f, usb:0x2140))
        print("PASS · observed Thunderbolt and DP 1 split on U5226KW")

        var cases = 0
        for left in Port.allCases {
            for right in Port.allCases where right != left {
                let p = Pair(left:left,right:right)
                for active in [left,right] {
                    for host in [left,right] {
                        let d = Fake()
                        d.state.input = host.rawValue << 8 | active.rawValue
                        for action in [Action.pip,.toggle,.swap,.split,.toggle,.left,.right,.split,.pip,.right,.split,.left] {
                            let before = d.state, count = d.commands.count
                            try d.run(action,false,p)
                            assert(d.state == before && d.commands.count == count)
                            let result = try d.run(action,true,p)
                            let s = d.state
                            switch action {
                            case .left: assert(s.layout == 0 && s.main == left)
                            case .right: assert(s.layout == 0 && s.main == right)
                            case .split: assert(s.layout == 0x24 && s.main == left && s.sub == right)
                            case .pip: assert(s.mode == .pipSmall && s.main == before.main && s.sub == p.other(before.main!))
                            case .swap: assert(result.sent == [.swap] && s.main == before.sub && s.sub == before.main)
                            case .toggle: assert(result.sent == [.usb] && s == before)
                            case .input(let target): assert(s.layout == 0 && s.main == target)
                            }
                            if action != .toggle && action != .swap {
                                let again = try d.run(action,true,p)
                                assert(again.sent.isEmpty)
                            }
                            assert(s.usb == before.usb && (s.panes & ~31) == (before.panes & ~31))
                            cases += 1
                        }
                    }
                }
            }
        }
        print("PASS · \(cases) preview/live transitions across 20 pairs, both hosts and both starting inputs")

        let d = Fake()
        rejects { try d.run(.toggle) }
        rejects { try d.run(.split,true,Pair(left:.dp1,right:.dp1)) }
        d.state.input = 0x1119
        rejects { try d.run(.split) }
        d.state.input = 0x1919
        d.state.layout = 0x41
        rejects { try d.run(.left) }
        d.state.layout = 0
        d.blocked = true
        rejects { try d.run(.split) }
        assert(d.commands.isEmpty)
        d.blocked = false; d.ignored = true
        rejects { try d.run(.split) }
        assert(d.commands == [.layout(.split)])
        d.commands = []; d.ignored = false; d.droppedReads = 2; d.recall = 0x2ab3
        try d.run(.split)
        assert(d.commands == [.layout(.split),.secondary(0x2aaf)])
        d.commands = []; d.failedSend = true
        rejects { try d.run(.toggle) }
        assert(d.commands == [.usb])
        d.failedSend = false; d.commands = []; d.droppedReads = 10
        rejects { try d.run(.right) }
        assert(d.commands == [.swap])
        print("PASS · refused actions, recalled inputs, transient and permanent disconnects, no blind retries")
    }
}
