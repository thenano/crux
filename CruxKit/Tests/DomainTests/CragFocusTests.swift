import Testing

@testable import Domain

struct CragFocusTests {
    @Test(arguments: [
        ("Base: finger strength and aerobic capacity", CragFocus.mileage),
        ("Aerobic base", .mileage), ("Foundation: low-resistance repeaters", .mileage), ("Maintenance", .mileage),
        ("Block 1: Max finger strength and limit bouldering", .limit), ("Power: campus + limit bouldering", .limit),
        ("Intensify", .limit),
        ("Block 2: Strength-endurance with repeaters and interval bouldering", .burns),
        ("Power-endurance build", .burns), ("Peak: shortened-rest intervals", .burns),
        ("Block 3: Performance, with route-specific work", .send), ("Taper and send", .send),
        ("Taper before performance climbing", .send),
        ("Deload 1", .easy), ("Deload and retest", .easy),
    ])
    func followsTheBlock(name: String, focus: CragFocus) {
        #expect(CragFocus(block: name, deload: false, rehab: false) == focus)
    }

    @Test func deloadsAndRehabStayEasyOrBelow() {
        #expect(CragFocus(block: "Max strength", deload: true, rehab: false) == .easy)
        #expect(CragFocus(block: "Taper and send", deload: false, rehab: true) == .mileage)
        #expect(CragFocus(block: "Deload", deload: false, rehab: true) == .easy)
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
