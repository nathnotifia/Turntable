import WebKit

enum SearchResponse {
    case results([MusicMatch], loadingMore:Bool)
    case empty
    case unavailable
}

// Read the real search URL in a temporary, nonplaying WebKit view. Keep
// the overview and supplement it with any Songs and Videos pages it links.
final class CatalogSearch: NSObject, WKNavigationDelegate {
    private struct Page: Decodable {
        let items:[MusicMatch]
        let pages:[String]
        let empty:Bool
    }

    private var active = [UUID:WKWebView]()
    private var generation = 0
    private var rows = [MusicMatch]()
    private var empty = false
    private var timeout: DispatchWorkItem?
    private var completion: ((SearchResponse)->Void)?
    private lazy var store = WKWebsiteDataStore.nonPersistent()

    func cancel() {
        generation += 1
        timeout?.cancel()
        timeout = nil
        completion = nil
        active.values.forEach { $0.navigationDelegate = nil; $0.stopLoading() }
        active.removeAll()
        rows = []
        empty = false
    }

    static func address(_ query:String) -> URL? {
        var parts = URLComponents(string:"https://music.youtube.com/search")
        parts?.queryItems = [URLQueryItem(name:"q",value:query)]
        let encoded = parts?.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        parts?.percentEncodedQuery = encoded
        return parts?.url
    }

    static func filterURL(_ value:String, query:String) -> URL? {
        guard let url = URL(string:value), url.host == "music.youtube.com", url.scheme == "https",
              url.path == "/search", url.port == nil, url.user == nil, url.password == nil,
              let items = URLComponents(string:value.replacingOccurrences(of:"+",with:"%20"))?.queryItems,
              items.filter({$0.name == "q"}).map({$0.value}) == [query],
              items.contains(where:{$0.name == "sp" && $0.value?.isEmpty == false}) else { return nil }
        return url
    }

    func search(_ query:String, completion:@escaping (SearchResponse)->Void) {
        cancel()
        guard let url = Self.address(query),
              let resource = Bundle.main.url(forResource:"catalog",withExtension:"js"),
              let source = try? String(contentsOf:resource,encoding:.utf8),
              let argument = try? JSONEncoder().encode(query) else { completion(.unavailable); return }
        let script = source.replacingOccurrences(of:"__QUERY__",with:String(decoding:argument,as:UTF8.self))
        self.completion = completion
        let version = generation
        let deadline = DispatchWorkItem { [weak self] in
            guard let self, self.generation == version else { return }
            self.finish()
        }
        timeout = deadline
        DispatchQueue.main.asyncAfter(deadline:.now()+9,execute:deadline)
        load(url,query:query,script:script,overview:true)
    }

    private func load(_ url:URL,query:String,script:String,overview:Bool) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.preferences.inactiveSchedulingPolicy = .none
        let web = WKWebView(frame:NSRect(x:0,y:0,width:1150,height:1600),configuration:config)
        let id = UUID()
        active[id] = web
        web.navigationDelegate = self
        web.load(URLRequest(url:url,timeoutInterval:8))
        poll(id,query:query,script:script,overview:overview,previous:nil)
    }

    private func failed(_ web:WKWebView) {
        guard let id = active.first(where:{ $0.value === web })?.key else { return }
        active.removeValue(forKey:id)
        web.navigationDelegate = nil
        if active.isEmpty { finish() }
    }

    func webView(_ webView:WKWebView, didFailProvisionalNavigation navigation:WKNavigation!, withError error:Error) {
        failed(webView)
    }

    func webView(_ webView:WKWebView, didFail navigation:WKNavigation!, withError error:Error) {
        failed(webView)
    }

    func webView(_ webView:WKWebView, didFinish navigation:WKNavigation!) {
        if webView.url?.host != "music.youtube.com" { failed(webView) }
    }

    func webViewWebContentProcessDidTerminate(_ webView:WKWebView) {
        failed(webView)
    }

    private func poll(_ id:UUID,query:String,script:String,overview:Bool,previous:String?) {
        DispatchQueue.main.asyncAfter(deadline:.now()+0.25) { [weak self] in
            guard let self, let web = self.active[id] else { return }
            web.evaluateJavaScript(script,in:nil,in:.defaultClient) { [weak self] result in
                guard let self, self.active[id] != nil else { return }
                let raw = (try? result.get()) as? String
                // Allow late shelves to render before taking a snapshot.
                guard let json = raw, !json.isEmpty, json == previous,
                      let page = try? JSONDecoder().decode(Page.self,from:Data(json.utf8)) else {
                    self.poll(id,query:query,script:script,overview:overview,previous:raw)
                    return
                }
                self.active.removeValue(forKey:id)?.navigationDelegate = nil
                self.rows += page.items
                if overview {
                    self.empty = page.empty
                    for value in Set(page.pages.prefix(2)) {
                        guard let next = Self.filterURL(value,query:query), next != Self.address(query) else { continue }
                        self.load(next,query:query,script:script,overview:false)
                    }
                }
                if self.active.isEmpty { self.finish() }
                else if !self.rows.isEmpty { self.completion?(.results(self.rows,loadingMore:true)) }
            }
        }
    }

    private func finish() {
        let response:SearchResponse = rows.isEmpty ? (empty ? .empty : .unavailable) : .results(rows,loadingMore:false)
        let callback = completion
        cancel()
        callback?(response)
    }
}

extension MusicMatch {
    static func ranked(_ rows:[MusicMatch], query:String) -> [MusicMatch] {
        func words(_ value:String) -> [String] {
            value.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:.current)
                .split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }
        let terms = words(query)
        func score(_ hit:MusicMatch) -> Int {
            let title = words(hit.name), artist = words(hit.artist)
            if terms == title { return 10000 }
            if terms == artist + title || terms == title + artist { return 9000 }
            let all = title + artist
            let matched = terms.filter { term in all.contains(where:{ $0.hasPrefix(term) }) }.count
            let extra = ["remix","vip","live","karaoke","cover","sped","slowed"].contains {
                title.contains($0) && !terms.contains($0)
            }
            let edit = title.contains("edit") && !terms.contains("edit") && !terms.contains("radio")
            let original = title.contains("original") && !extra && !edit
            return matched*30 + (original ? 2 : 0) - (extra ? 5 : 0) - (edit ? 3 : 0)
        }
        var seen = Set<String>()
        return rows.filter { seen.insert($0.id).inserted }.map { ($0,score($0)) }
            .sorted { $0.1 > $1.1 }.map { $0.0 }
    }
}
