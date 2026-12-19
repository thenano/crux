import Foundation

enum AIFixture {
    static let programJSON = #"""
        {"goal":"Tennis elbow","exercises":[{"id":"wrist-ext","name":"Eccentric wrist extension","regions":["elbows"],
        "demand":"rehab","mode":"reps","sided":true,"contraindications":[],"cues":["Lower over 3 s"],
        "media_url":"https://example.com/v","variants":[{"equipment":["Dumbbell"],"load":"weight"},
        {"equipment":["Resistance band"],"load":"band"}]},{"id":"hang","name":"Hang","regions":["fingers"],
        "demand":"strength","mode":"timed","sided":false,"contraindications":["fingers"],"cues":[],"media_url":"javascript:x",
        "variants":[{"equipment":["hangboard"],"load":"edge"}]}],
        "phases":[{"name":"Loading","type":"rehab","weeks":6,"sessions_per_week":7,"exit_criteria":"Pain ≤ 2/10","deload":false,
        "items":[{"exercise_id":"wrist-ext","sets":3,"dose_kind":"reps","dose":15,"load_kind":"weight","load_kg":2,
        "edge_mm":null,"rest_seconds":60,"target_rpe":6},
        {"exercise_id":"hang","sets":2,"dose_kind":"seconds","dose":10,"load_kind":"edge","load_kg":null,"edge_mm":null,
        "rest_seconds":120,"target_rpe":7}]}],
        "claims":[{"statement":"Eccentric loading reduces pain","exercise_ids":["wrist-ext"],"source_ids":["cullinane-2014"]}],
        "sources":[{"id":"cullinane-2014","title":"Eccentric exercise for lateral elbow tendinopathy","authors":["Cullinane FL"],
        "year":2014,"kind":"systematicReview","doi":"10.1186/x","url":null,"peer_reviewed":true}]}
        """#

    static let reviewJSON = #"""
        {"sources":[{"source_id":"cullinane-2014","kind":"systematicReview","peer_reviewed":true,"sample_size":null,
        "conflicts_of_interest":false,"credible":true,"note":"ok"}],"claim_grades":["moderate","bogus"]}
        """#

    /// Messages API response whose final text is `text`.
    static func response(_ text: String, stop: String = "end_turn", container: String? = nil) -> String {
        let escaped = String(decoding: try! JSONEncoder().encode(text), as: UTF8.self)
        let c = container.map { #","container":{"id":"\#($0)"}"# } ?? ""
        return
            #"{"stop_reason":"\#(stop)"\#(c),"content":[{"type":"text","text":"Searching"},{"type":"web_search_tool_result","content":[]},{"type":"text","text":\#(escaped)}]}"#
    }
}
