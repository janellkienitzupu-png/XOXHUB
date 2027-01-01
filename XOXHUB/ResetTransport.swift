import Foundation

// Only parsed data and validators survive each poll. A new, private session
// avoids reconnect delays on sockets closed during the idle minute. In particular,
// oEmbed's long max-age must never prevent a live check of the original post.
final class ResetTransport {
    static let shared=ResetTransport()
    let timelines=PublicTimelines()
    let sites=ValidatedPages<OfficialPage.Report>()
    let indexes=ValidatedPages<NoticeLinks.IndexPage>()
    let summary=ValidatedPages<ResetIndex.Summary>()

    func makeSession()->URLSession {
        let config=URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies=false
        config.httpCookieStorage=nil
        config.urlCredentialStorage=nil
        config.urlCache=nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest=9
        config.timeoutIntervalForResource=15
        return URLSession(configuration:config)
    }

    static func fetch(_ request:URLRequest,using session:URLSession) async throws ->(Data,HTTPURLResponse) {
        let (data,response)=try await session.data(for:request)
        guard let http=response as? HTTPURLResponse,let url=request.url,url.scheme=="https",
              http.url==url,http.statusCode==200 || http.statusCode==304 else{throw Issue("无法获取重置预告")}
        #if TESTING
        if CommandLine.arguments.contains("--resets-qa") {
            print("Fetch",url.host ?? "",url.path,http.statusCode,data.count)
        }
        #endif
        return (data,http)
    }
}

// Keep just validators and a small parsed result for each fixed source. A
// cache hit requires a response from that exact URL on this polling cycle.
// Parse outside the actor so the slowest page never blocks another origin.
actor ValidatedPages<Value> {
    struct Entry {
        let value:Value
        let etag:String?
        let modified:String?
        let expires:Date
        func request(_ url:URL)->URLRequest {
            var request=URLRequest(url:url)
            request.setValue(etag,forHTTPHeaderField:"If-None-Match")
            request.setValue(modified,forHTTPHeaderField:"If-Modified-Since")
            return request
        }
    }
    private var pages=[URL:Entry]()
    private func previous(_ url:URL)->Entry? {
        guard let old=pages[url],old.expires>Date() else{pages[url]=nil;return nil}
        return old
    }
    private func store(_ entry:Entry?,at url:URL){pages[url]=entry}

    nonisolated func read(_ url:URL,using session:URLSession,
                          parse:(Data)throws->Value,expires:(Value)->Date={_ in .distantFuture}) async throws ->Value {
        let old=await previous(url)
        let request=old?.request(url) ?? URLRequest(url:url)
        let (data,response)=try await ResetTransport.fetch(request,using:session)
        if response.statusCode==304 {
            guard let old else{throw Issue("缺少已核实的公告")}
            if old.expires>Date() {return old.value}
            // A deadline may have passed while a conditional request was in flight.
            await store(nil,at:url)
            return try await read(url,using:session,parse:parse,expires:expires)
        }
        // Even a malformed 200 supersedes the old validators. Never attach
        // a new ETag to old data, and respect a source that forbids storage.
        if old != nil {await store(nil,at:url)}
        let value=try parse(data)
        let etag=response.value(forHTTPHeaderField:"ETag")
        let modified=response.value(forHTTPHeaderField:"Last-Modified")
        let cacheControl=response.value(forHTTPHeaderField:"Cache-Control") ?? ""
        if (etag != nil || modified != nil) && !cacheControl.lowercased().contains("no-store") {
            await store(Entry(value:value,etag:etag,modified:modified,expires:expires(value)),at:url)
        }
        return value
    }
}
