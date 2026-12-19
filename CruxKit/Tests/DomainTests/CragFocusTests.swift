import Testing

@testable import Domain

struct CragFocusTests {
    @Test(arguments: [
        (PhaseType.base, CragFocus.mileage), (.rehab, .mileage), (.strength, .limit), (.power, .limit),
        (.powerEndurance, .burns), (.performance, .send), (.deload, .easy),
    ])
    func followsTheBlock(type: PhaseType, focus: CragFocus) {
        #expect(CragFocus(type: type, rehab: false) == focus)
    }

    @Test func aLimitKeepsItToMileageAndDeloadsStayEasy() {
        #expect(CragFocus(type: .performance, rehab: true) == .mileage)
        #expect(CragFocus(type: .deload, rehab: true) == .easy)
        #expect(PhaseType.powerEndurance.title == "power endurance" && PhaseType.base.title == "base")
    }

    @Test func eachFocusSaysWhatToClimbForRoutesOrBoulders() {
        for focus in CragFocus.allCases {
            for bouldering in [false, true] {
                let (title, detail) = focus.describe(bouldering: bouldering)
                #expect(!title.isEmpty && !detail.isEmpty)
            }
        }
        #expect(CragFocus.send.describe(bouldering: false).detail.contains("20–45 min"))
        #expect(CragFocus.limit.describe(bouldering: true).title == "Limit bouldering")
    }
}
