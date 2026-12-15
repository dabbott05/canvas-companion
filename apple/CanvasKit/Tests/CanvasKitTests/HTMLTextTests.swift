import Testing
@testable import CanvasKit

@Suite("HTML to text")
struct HTMLTextTests {
    @Test("Decodes named and numeric entities")
    func entities() {
        #expect(stripHTML("<p>We&rsquo;ll meet 6&ndash;8pm; I&#39;ll bring last year&apos;s exam &amp; notes&hellip;</p>")
            == "We’ll meet 6–8pm; I'll bring last year's exam & notes…")
        #expect(stripHTML("&#8217; &#x2019; &#X2019; &LT;b&GT;") == "’ ’ ’ <b>")
        // Unknown names and impossible code points stay as written.
        #expect(stripHTML("&bogus; &#xFFFFFFFF;") == "&bogus; &#xFFFFFFFF;")
    }

    @Test("Drops scripts, styles and tags, and keeps words apart")
    func tags() {
        #expect(stripHTML("<p>One</p><p>Two<br/>Three</p><ul><li>Four</li><li>Five</li></ul>") == "One Two Three Four Five")
        #expect(stripHTML("<SCRIPT type=\"x\">alert('hi')</SCRIPT>Safe<style>p { color: red }</style> text") == "Safe text")
        #expect(stripHTML("<h2>Week 1</h2><div>Read <b>chapter</b> 1</div>") == "Week 1 Read chapter 1")
    }

    @Test("Collapses whitespace and trims")
    func whitespace() {
        #expect(stripHTML("  <p>\n\tSpaced&nbsp;&nbsp;out\r\n</p>  ") == "Spaced out")
        #expect(stripHTML(nil) == "")
        #expect(stripHTML("") == "")
        #expect(stripHTML("<p></p>") == "")
    }

    @Test("Shortens long text, breaking at a space near the end")
    func shortening() {
        #expect(truncate("Short", to: 10) == "Short")
        #expect(truncate("Exactly10!", to: 10) == "Exactly10!")
        #expect(truncate("The quick brown fox jumps", to: 12) == "The quick…")
        // No space past 60% of the limit: cut mid-word.
        #expect(truncate("abc defghijklmnop", to: 10) == "abc defghi…")
        #expect(truncate("abcdefghijklmnop", to: 8) == "abcdefgh…")
        #expect(truncate("Ends in a space here", to: 10) == "Ends in a…")
    }
}
