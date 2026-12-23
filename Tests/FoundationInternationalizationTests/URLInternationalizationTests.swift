//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2024 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

import Testing

#if FOUNDATION_FRAMEWORK
@testable import Foundation
#else
@testable import FoundationEssentials
@testable import FoundationInternationalization
#endif // FOUNDATION_FRAMEWORK

#if ICU

@Suite("URL (Internationalization)")
private struct URLInternationalizationTests {
    @Test func idnaEncodingHost() throws {
        let emojiURL = try #require(URL(string: "https://i❤️tacos.ws/🏳️‍🌈/冰淇淋"))
        let emojiURLEncoded = "https://xn--itacos-i50d.ws/%F0%9F%8F%B3%EF%B8%8F%E2%80%8D%F0%9F%8C%88/%E5%86%B0%E6%B7%87%E6%B7%8B"
        #expect(emojiURL.absoluteString == emojiURLEncoded)
        #expect(emojiURL.host(percentEncoded: false) == "xn--itacos-i50d.ws")

        let chineseURL = try #require(URL(string: "http://見.香港/热狗/🌭"))
        let chineseURLEncoded = "http://xn--nw2a.xn--j6w193g/%E7%83%AD%E7%8B%97/%F0%9F%8C%AD"
        #expect(chineseURL.absoluteString == chineseURLEncoded)
        #expect(chineseURL.host(percentEncoded: false) == "xn--nw2a.xn--j6w193g")
    }

    @Test func idnaShrinkCanceledByPercentEncoding() throws {
        // IDNA removes U+00AD (-2 UTF-8 bytes), which cancels out " " becoming "%20" (+2). Ranges should still be correct.
        var url = try #require(URL(string: "https://u ser@te\u{AD}st.com/p"))
        #expect(url.user() == "u%20ser")
        #expect(url.host() == "test.com")
        #expect(url.path() == "/p")

        url = try #require(URL(string: "https://te\u{AD}st.com/pa th"))
        #expect(url.host() == "test.com")
        #expect(url.path() == "/pa%20th")

        url = try #require(URL(string: "https://te\u{AD}st.com/p?q u"))
        #expect(url.path() == "/p")
        #expect(url.query() == "q%20u")

        url = try #require(URL(string: "https://te\u{AD}st.com/p#f r"))
        #expect(url.path() == "/p")
        #expect(url.fragment() == "f%20r")
    }

    @Test func idnaMappingToInvalidHostCharacters() throws {
        // UTS #46 maps these to ASCII characters that aren't allowed in a host, such as "/" or "%"
        let strings = [
            "https://a.example\u{FF0F}.b.example/",
            "https://a.example\u{FF20}b.example/",
            "https://a\u{FF03}b.example/",
            "https://a\u{FF1F}b.example/",
            "https://a\u{FF1A}80/",
            "https://\u{FF3B}\u{FF1A}\u{FF1A}1\u{FF3D}/",
            "https://a\u{FF3C}b.example/",
            "https://a\u{00A0}b.example/",
            "https://a.example\u{2100}.b.example/",
            "https://a.example\u{FF05}2F.b.example/",
        ]
        for string in strings {
            #expect(URL(string: string) == nil, "\(string)")
        }

        let url = try #require(URL(string: "https://\u{FF41}\u{FF01}b.example/"))
        #expect(url.absoluteString == "https://a!b.example/")
        #expect(url.host() == "a!b.example")
    }

    @Test func idnaEncodingAllowedErrors() throws {
        // Test an empty domain label to ensure we allow UIDNA_ERROR_EMPTY_LABEL
        let emptyLabelURL = try #require(URL(string: "https://🧐..example.com/"))
        #expect(emptyLabelURL.absoluteString == "https://xn--9u9h..example.com/")

        // Test over 63 bytes in a domain label to ensure we allow UIDNA_ERROR_LABEL_TOO_LONG
        let bigLabelURL = try #require(URL(string: "https://🧐aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.example.com/"))
        #expect(bigLabelURL.absoluteString == "https://xn--aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-98779d.example.com/")

        // Test over 255 bytes in a domain name to ensure we allow UIDNA_ERROR_DOMAIN_NAME_TOO_LONG
        let bigDomainURL = try #require(URL(string: "https://🧐aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.example.com/"))
        #expect(bigDomainURL.absoluteString == "https://xn--aaaaaaaaaaaaaaaa-9g90p.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaa.example.com/")

        // Test leading and trailing hyphens in a domain label to ensure we allow UIDNA_ERROR_LEADING_HYPHEN and UIDNA_ERROR_TRAILING_HYPHEN
        let hyphenURL = try #require(URL(string: "https://-🧐-.example.com/"))
        #expect(hyphenURL.absoluteString == "https://xn-----b203a.example.com/")

        // Test a domain label with hyphens in positions 3 and 4 to ensure we allow UIDNA_ERROR_HYPHEN_3_4
        let hyphen34URL = try #require(URL(string: "https://aa--a🧐.example.com/"))
        #expect(hyphen34URL.absoluteString == "https://xn--aa--a-fv74d.example.com/")

        var comp = URLComponents()
        comp.scheme = "https"
        comp.host = "-🧐-..example.com"
        #expect(comp.string == "https://xn-----b203a..example.com")
        #expect(comp.host == "-🧐-..example.com")

        // Empty labels are allowed, but an empty result isn't
        #expect(URL(string: "https://\u{AD}/") == nil)
        comp.host = "\u{AD}"
        #expect(comp.string == nil)
    }

    @Test func idnaEncodingLongHost() throws {
        // Each "㍿" label encodes to 17 bytes, more than 3x its UTF-8 length
        let host = String(repeating: "㍿.", count: 100) + "example"
        var comp = URLComponents()
        comp.scheme = "http"
        comp.host = host
        let encodedHost = try #require(comp.encodedHost)

        let url = try #require(URL(string: "http://\(host)/"))
        #expect(url.host(percentEncoded: false) == encodedHost)

        let longPathURL = try #require(URL(string: "http://\(host)/" + String(repeating: "a", count: 2000)))
        #expect(longPathURL.host(percentEncoded: false) == encodedHost)

        #if FOUNDATION_FRAMEWORK
        let nsURL = try #require(NSURL(string: "http://\(host)/"))
        #expect(nsURL.host == encodedHost)
        #endif
    }

    @Test func idnaDecodingLongHost() throws {
        // Decodes to 608 UTF-16 code units
        let host = String(repeating: "🧐", count: 300) + ".example"
        var comp = URLComponents()
        comp.scheme = "https"
        comp.host = host
        #expect(comp.encodedHost?.hasPrefix("xn--") == true)
        #expect(comp.host == host)
    }

    @Test func idnaDecodingHost() throws {
        // ASCII hosts without Punycode are returned unchanged, preserving case
        var comp = try #require(URLComponents(string: "https://WWW.Example.com/"))
        #expect(comp.host == "WWW.Example.com")
        #expect(comp.percentEncodedHost == "WWW.Example.com")

        comp = try #require(URLComponents(string: "https://-Leading.Trailing-..Example.com./"))
        #expect(comp.host == "-Leading.Trailing-..Example.com.")

        // Hyphens in positions 3 and 4 aren't Punycode without "xn", but still preserve case
        comp = try #require(URLComponents(string: "https://AB--C.Example.com/"))
        #expect(comp.host == "AB--C.Example.com")

        // Punycode labels are decoded, and the "xn--" prefix is case-insensitive
        comp = try #require(URLComponents(string: "https://xn--bcher-kva.example/"))
        #expect(comp.host == "bücher.example")
        comp = try #require(URLComponents(string: "https://XN--BCHER-KVA.Example/"))
        #expect(comp.host == "bücher.example")

        // Punycode in a later label is still decoded
        comp = try #require(URLComponents(string: "https://Www.xn--bcher-kva.example/"))
        #expect(comp.host == "www.bücher.example")
        #expect(comp.percentEncodedHost == "www.b%C3%BCcher.example")
    }

    @Test func componentsUnixDomainSocketOverWebSocketScheme() {
        var comp = URLComponents()
        comp.scheme = "ws+unix"
        comp.host = "/path/to/socket"
        comp.path = "/info"
        #expect(comp.string == "ws+unix://%2Fpath%2Fto%2Fsocket/info")
        
        comp.scheme = "wss+unix"
        #expect(comp.string == "wss+unix://%2Fpath%2Fto%2Fsocket/info")
        
        comp.encodedHost = "%2Fpath%2Fto%2Fsocket"
        #expect(comp.string == "wss+unix://%2Fpath%2Fto%2Fsocket/info")
        #expect(comp.encodedHost == "%2Fpath%2Fto%2Fsocket")
        #expect(comp.host == "/path/to/socket")
        #expect(comp.path == "/info")
        
        // "/path/to/socket" is not a valid host for schemes
        // that IDNA-encode hosts instead of percent-encoding
        comp.scheme = "ws"
        #expect(comp.string == nil)
        
        comp.scheme = "wss"
        #expect(comp.string == nil)
        
        comp.scheme = "wss+unix"
        #expect(comp.string == "wss+unix://%2Fpath%2Fto%2Fsocket/info")
        
        // Check that we can parse a percent-encoded ws+unix URL string
        comp = URLComponents(string: "ws+unix://%2Fpath%2Fto%2Fsocket/info")!
        #expect(comp.encodedHost == "%2Fpath%2Fto%2Fsocket")
        #expect(comp.host == "/path/to/socket")
        #expect(comp.path == "/info")
    }
    
    @Test func componentsUnixDomainSocketOverHTTPScheme() {
        var comp = URLComponents()
        comp.scheme = "http+unix"
        comp.host = "/path/to/socket"
        comp.path = "/info"
        #expect(comp.string == "http+unix://%2Fpath%2Fto%2Fsocket/info")
        
        comp.scheme = "https+unix"
        #expect(comp.string == "https+unix://%2Fpath%2Fto%2Fsocket/info")
        
        comp.encodedHost = "%2Fpath%2Fto%2Fsocket"
        #expect(comp.string == "https+unix://%2Fpath%2Fto%2Fsocket/info")
        #expect(comp.encodedHost == "%2Fpath%2Fto%2Fsocket")
        #expect(comp.host == "/path/to/socket")
        #expect(comp.path == "/info")
        
        // "/path/to/socket" is not a valid host for schemes
        // that IDNA-encode hosts instead of percent-encoding
        comp.scheme = "http"
        #expect(comp.string == nil)
        
        comp.scheme = "https"
        #expect(comp.string == nil)
        
        comp.scheme = "https+unix"
        #expect(comp.string == "https+unix://%2Fpath%2Fto%2Fsocket/info")
        
        // Check that we can parse a percent-encoded http+unix URL string
        comp = URLComponents(string: "http+unix://%2Fpath%2Fto%2Fsocket/info")!
        #expect(comp.encodedHost == "%2Fpath%2Fto%2Fsocket")
        #expect(comp.host == "/path/to/socket")
        #expect(comp.path == "/info")
    }
    
    @Test func encodedAbsoluteString() throws {
        let base = URL(string: "http://user name:pass word@😂😂😂.com/pa th/p?qu ery#frag ment")
        #expect(base?.absoluteString == "http://user%20name:pass%20word@xn--g28haa.com/pa%20th/p?qu%20ery#frag%20ment")
        var url = URL(string: "relative", relativeTo: base)
        #expect(url?.absoluteString == "http://user%20name:pass%20word@xn--g28haa.com/pa%20th/relative")
        url = URL(string: "rela tive", relativeTo: base)
        #expect(url?.absoluteString == "http://user%20name:pass%20word@xn--g28haa.com/pa%20th/rela%20tive")
        url = URL(string: "relative?qu", relativeTo: base)
        #expect(url?.absoluteString == "http://user%20name:pass%20word@xn--g28haa.com/pa%20th/relative?qu")
        url = URL(string: "rela tive?q u", relativeTo: base)
        #expect(url?.absoluteString == "http://user%20name:pass%20word@xn--g28haa.com/pa%20th/rela%20tive?q%20u")
        
        let fileBase = URL(filePath: "/Users/foo bar/more spaces/")
        #expect(fileBase.absoluteString == "file:///Users/foo%20bar/more%20spaces/")
        
        url = URL(string: "relative", relativeTo: fileBase)
        #expect(url?.absoluteString == "file:///Users/foo%20bar/more%20spaces/relative")
        #expect(url?.path == "/Users/foo bar/more spaces/relative")
        
        url = URL(string: "rela tive", relativeTo: fileBase)
        #expect(url?.absoluteString == "file:///Users/foo%20bar/more%20spaces/rela%20tive")
        #expect(url?.path == "/Users/foo bar/more spaces/rela tive")
        
        // URL(string:) should count ? as the query delimiter
        url = URL(string: "relative?query", relativeTo: fileBase)
        #expect(url?.absoluteString == "file:///Users/foo%20bar/more%20spaces/relative?query")
        #expect(url?.path == "/Users/foo bar/more spaces/relative")
        
        url = URL(string: "rela tive?qu ery", relativeTo: fileBase)
        #expect(url?.absoluteString == "file:///Users/foo%20bar/more%20spaces/rela%20tive?qu%20ery")
        #expect(url?.path == "/Users/foo bar/more spaces/rela tive")
        
        // URL(filePath:) should encode ? as part of the path
        url = URL(filePath: "relative?query", relativeTo: fileBase)
        #expect(url?.absoluteString == "file:///Users/foo%20bar/more%20spaces/relative%3Fquery")
        #expect(url?.path == "/Users/foo bar/more spaces/relative?query")
        
        url = URL(filePath: "rela tive?qu ery", relativeTo: fileBase)
        #expect(url?.absoluteString == "file:///Users/foo%20bar/more%20spaces/rela%20tive%3Fqu%20ery")
        #expect(url?.path == "/Users/foo bar/more spaces/rela tive?qu ery")
        
        // URL(filePath:) should encode %3F as part of the path
        url = URL(filePath: "relative%3Fquery", relativeTo: fileBase)
        #expect(url?.absoluteString == "file:///Users/foo%20bar/more%20spaces/relative%253Fquery")
        #expect(url?.path == "/Users/foo bar/more spaces/relative%3Fquery")
        
        url = URL(filePath: "rela tive%3Fqu ery", relativeTo: fileBase)
        #expect(url?.absoluteString == "file:///Users/foo%20bar/more%20spaces/rela%20tive%253Fqu%20ery")
        #expect(url?.path == "/Users/foo bar/more spaces/rela tive%3Fqu ery")
    }
}

#endif // ICU
