import Foundation
import Testing
@testable import BarTouch

@MainActor
struct MeetingURLTests {
    @Test(arguments: [
        "https://zoom.us/j/123",
        "https://us02web.zoom.us/j/123?pwd=abc",
        "https://meet.google.com/abc-defg-hij",
        "https://teams.microsoft.com/l/meetup-join/x",
        "https://teams.live.com/meet/1",
        "https://acme.webex.com/meet/ali",
        "https://facetime.apple.com/join#v=1",
    ])
    func acceptsRealMeetingLinks(link: String) {
        #expect(CalendarService.meetingURL(in: ["Join: \(link)"])?.absoluteString == link)
    }

    @Test(arguments: [
        "https://kotu-site.com/?r=zoom.us",
        "https://zoom.us.kotu-site.com/j/1",
        "https://notzoom.us/j/1",
        "https://kotu-site.com/meet.google.com",
        "https://zoom.us@kotu-site.com/j/1",
        "http://zoom.us/j/123",
    ])
    func rejectsLookalikeLinks(link: String) {
        #expect(CalendarService.meetingURL(in: [link]) == nil)
    }

    @Test func skipsFakeLinkAndFindsRealOneAfterIt() {
        let text = "https://kotu.com/zoom.us then https://zoom.us/j/9"
        #expect(CalendarService.meetingURL(in: [text])?.host == "zoom.us")
    }
}
