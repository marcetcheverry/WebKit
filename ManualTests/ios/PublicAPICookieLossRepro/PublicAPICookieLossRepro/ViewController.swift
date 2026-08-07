import UIKit
import WebKit

final class ViewController: UIViewController, WKNavigationDelegate {
    private enum StoreMode: Int {
        case persistent
        case nonPersistent
    }

    private struct LaunchOptions {
        var storeMode = StoreMode.persistent
        var autoFetchAfterNavigation = false

        init(arguments: [String]) {
            for argument in arguments.dropFirst() {
                switch argument {
                case "--persistent":
                    storeMode = .persistent
                case "--nonpersistent":
                    storeMode = .nonPersistent
                case "--auto-fetch":
                    autoFetchAfterNavigation = true
                default:
                    break
                }
            }
        }
    }

    private let server = LocalHTTPServer()
    private let cookieName = "at"
    private let cookieValue = "AccessTokenValue"
    private let launchOptions = LaunchOptions(arguments: ProcessInfo.processInfo.arguments)

    private var webView: WKWebView?
    private let webViewContainer = UIView()
    private let logView = UITextView()
    private let verdictLabel = UILabel()
    private let statusLabel = UILabel()
    private let httpServerTitleLabel = UILabel()
    private let storeControl = UISegmentedControl(items: ["Default", "Nonpersistent"])
    private let autoReloadSwitch = UISwitch()
    private let forceFlushSwitch = UISwitch()
    private let cookiePolicyFlushHackSwitch = UISwitch()
    private let removeDataFlushHackSwitch = UISwitch()

    private var baseURL: URL?
    private var lastTopLevelRequestSeen = false
    private var lastTopLevelRequestHadCookie = false
    private var lastTopLevelCookieHeader = ""
    private var lastFetchRequestSeen = false
    private var lastFetchRequestHadCookie = false
    private var lastFetchCookieHeader = ""
    private var requestSerialNumber = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = "Public API Cookie Repro"
        configureControls()
        configureLayout()
        configureServer()
        recreateWebView()

        NotificationCenter.default.addObserver(self, selector: #selector(applicationWillEnterForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        server.stop()
    }

    private func configureControls() {
        storeControl.selectedSegmentIndex = launchOptions.storeMode.rawValue
        autoReloadSwitch.isOn = true
        forceFlushSwitch.isOn = false
        cookiePolicyFlushHackSwitch.isOn = false
        removeDataFlushHackSwitch.isOn = false
        forceFlushSwitch.addTarget(self, action: #selector(updateStatusFromControl), for: .valueChanged)
        cookiePolicyFlushHackSwitch.addTarget(self, action: #selector(updateStatusFromControl), for: .valueChanged)
        removeDataFlushHackSwitch.addTarget(self, action: #selector(updateStatusFromControl), for: .valueChanged)

        verdictLabel.numberOfLines = 1
        verdictLabel.textAlignment = .center
        verdictLabel.font = .systemFont(ofSize: 44, weight: .black)
        verdictLabel.layer.cornerRadius = 12
        verdictLabel.layer.masksToBounds = true

        statusLabel.numberOfLines = 0
        statusLabel.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        statusLabel.textColor = .secondaryLabel

        httpServerTitleLabel.text = "HTTP Server"
        httpServerTitleLabel.font = .preferredFont(forTextStyle: .headline)
        httpServerTitleLabel.textColor = .label

        logView.isEditable = false
        logView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        logView.backgroundColor = .secondarySystemBackground
        logView.layer.cornerRadius = 8
        logView.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
    }

    private func configureLayout() {
        let topStack = UIStackView(arrangedSubviews: [
            labeledControl("Store", storeControl),
            labeledSwitch("Auto reload on foreground", autoReloadSwitch),
            labeledSwitch("Force Flush (SPI)", forceFlushSwitch),
            labeledSwitch("Flush Hack (cookie policy)", cookiePolicyFlushHackSwitch),
            labeledSwitch("Flush Hack (removeData)", removeDataFlushHackSwitch),
            buttonRow([
                makeButton("Recreate", action: #selector(recreateWebView)),
                makeButton("Set + Load", action: #selector(setCookieAndLoad)),
                makeButton("Reload", action: #selector(reloadProbe)),
            ]),
            buttonRow([
                makeButton("Fetch", action: #selector(runFetchProbe)),
                makeButton("Delete Cookies", action: #selector(deleteCookies)),
                makeButton("Clear Log", action: #selector(clearLog)),
            ]),
            buttonRow([
                makeButton("Show Cookies", action: #selector(showCookies)),
            ]),
            verdictLabel,
            statusLabel,
        ])
        topStack.axis = .vertical
        topStack.spacing = 8
        topStack.translatesAutoresizingMaskIntoConstraints = false

        webViewContainer.translatesAutoresizingMaskIntoConstraints = false
        webViewContainer.layer.borderColor = UIColor.separator.cgColor
        webViewContainer.layer.borderWidth = 1

        logView.translatesAutoresizingMaskIntoConstraints = false
        httpServerTitleLabel.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(topStack)
        view.addSubview(webViewContainer)
        view.addSubview(httpServerTitleLabel)
        view.addSubview(logView)

        NSLayoutConstraint.activate([
            topStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            topStack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            topStack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),

            webViewContainer.topAnchor.constraint(equalTo: topStack.bottomAnchor, constant: 12),
            webViewContainer.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            webViewContainer.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            webViewContainer.heightAnchor.constraint(equalTo: view.heightAnchor, multiplier: 0.32),

            httpServerTitleLabel.topAnchor.constraint(equalTo: webViewContainer.bottomAnchor, constant: 12),
            httpServerTitleLabel.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            httpServerTitleLabel.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),

            logView.topAnchor.constraint(equalTo: httpServerTitleLabel.bottomAnchor, constant: 6),
            logView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            logView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            logView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
        ])
    }

    private func labeledControl(_ label: String, _ control: UIControl) -> UIView {
        let labelView = UILabel()
        labelView.text = label
        labelView.font = .preferredFont(forTextStyle: .subheadline)
        labelView.setContentHuggingPriority(.required, for: .horizontal)

        let stack = UIStackView(arrangedSubviews: [labelView, control])
        stack.axis = .horizontal
        stack.spacing = 10
        stack.alignment = .center
        return stack
    }

    private func labeledSwitch(_ label: String, _ control: UISwitch) -> UIView {
        let labelView = UILabel()
        labelView.text = label
        labelView.font = .preferredFont(forTextStyle: .subheadline)

        let stack = UIStackView(arrangedSubviews: [labelView, control])
        stack.axis = .horizontal
        stack.spacing = 10
        stack.alignment = .center
        return stack
    }

    private func buttonRow(_ buttons: [UIButton]) -> UIStackView {
        let stack = UIStackView(arrangedSubviews: buttons)
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 8
        return stack
    }

    private func makeButton(_ title: String, action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        var configuration = UIButton.Configuration.gray()
        configuration.title = title
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 8, bottom: 9, trailing: 8)
        button.configuration = configuration
        button.titleLabel?.font = .preferredFont(forTextStyle: .subheadline)
        button.addTarget(self, action: action, for: .touchUpInside)
        button.layer.cornerRadius = 8
        return button
    }

    private func configureServer() {
        server.onRequest = { [weak self] record in
            self?.recordRequest(record)
        }

        server.start { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success(let url):
                    self.baseURL = url
                    self.appendLog("server ready: \(url.absoluteString)")
                    self.updateStatus()
                    self.setCookieAndLoad()
                case .failure(let error):
                    self.appendLog("server failed: \(error)")
                    self.updateStatus()
                }
            }
        }
    }

    @objc private func recreateWebView() {
        webView?.removeFromSuperview()

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = selectedStoreMode == .persistent ? .default() : .nonPersistent()

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.translatesAutoresizingMaskIntoConstraints = false
        webViewContainer.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: webViewContainer.topAnchor),
            webView.leadingAnchor.constraint(equalTo: webViewContainer.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: webViewContainer.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: webViewContainer.bottomAnchor),
        ])
        self.webView = webView

        appendLog("web view recreated with \(selectedStoreMode == .persistent ? "default" : "nonpersistent") data store")
        updateStatus()
    }

    @objc private func setCookieAndLoad() {
        guard let cookie = makeCookie() else {
            appendLog("could not create HTTPCookie")
            return
        }

        let dataStore = activeDataStore
        let cookieStore = dataStore.httpCookieStore
        cookieStore.setCookie(cookie) { [weak self] in
            DispatchQueue.main.async {
                self?.flushCookiesIfNeeded(dataStore: dataStore, cookieStore: cookieStore, operation: "set") {
                    self?.appendLog("set API cookie: \(cookie.name)=\(cookie.value), Max-Age=86400")
                    self?.reloadProbe()
                }
            }
        }
    }

    @objc private func reloadProbe() {
        guard let webView, let url = url(path: "/probe") else {
            appendLog("web view or server is not ready")
            return
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        webView.load(request)
        appendLog("loading \(url.absoluteString)")
    }

    @objc private func runFetchProbe() {
        guard let webView, let fetchURL = url(path: "/fetch") else {
            appendLog("web view or server is not ready")
            return
        }

        let script = """
        fetch('\(fetchURL.absoluteString)', { cache: 'no-store' })
            .then(response => response.text())
            .then(text => { document.getElementById('fetchCookie').textContent = text; })
            .catch(error => { document.getElementById('fetchCookie').textContent = 'fetch failed: ' + error; });
        true
        """
        webView.evaluateJavaScript(script) { [weak self] result, error in
            DispatchQueue.main.async {
                if let error {
                    self?.appendLog("fetch probe failed: \(error.localizedDescription)")
                    return
                }
                self?.appendLog("fetch probe scheduled: \(String(describing: result))")
            }
        }
    }

    @objc private func deleteCookies() {
        let dataStore = activeDataStore
        let cookieStore = dataStore.httpCookieStore
        cookieStore.getAllCookies { [weak self] cookies in
            guard !cookies.isEmpty else {
                DispatchQueue.main.async {
                    self?.appendLog("no API cookies to delete")
                }
                return
            }

            let group = DispatchGroup()
            for cookie in cookies {
                group.enter()
                cookieStore.delete(cookie) {
                    group.leave()
                }
            }

            group.notify(queue: .main) { [weak self] in
                self?.flushCookiesIfNeeded(dataStore: dataStore, cookieStore: cookieStore, operation: "delete") {
                    self?.appendLog("deleted \(cookies.count) API cookies")
                }
            }
        }
    }

    @objc private func clearLog() {
        logView.text = ""
        lastTopLevelRequestSeen = false
        lastTopLevelCookieHeader = ""
        lastTopLevelRequestHadCookie = false
        lastFetchRequestSeen = false
        lastFetchCookieHeader = ""
        lastFetchRequestHadCookie = false
        updateStatus()
    }

    @objc private func updateStatusFromControl() {
        updateStatus()
    }

    @objc private func showCookies() {
        let viewController = CookieListViewController(cookieStore: activeCookieStore, filterHost: baseURL?.host)
        let navigationController = UINavigationController(rootViewController: viewController)
        present(navigationController, animated: true)
    }

    @objc private func applicationWillEnterForeground() {
        appendLog("will enter foreground")
        if autoReloadSwitch.isOn {
            reloadProbe()
        }
    }

    private func recordRequest(_ record: HTTPRequestRecord) {
        let expectedCookie = "\(cookieName)=\(cookieValue)"
        let requestHasExpectedCookie = record.cookieHeader.contains(expectedCookie)

        if record.path.hasPrefix("/probe") {
            lastTopLevelRequestSeen = true
            lastTopLevelCookieHeader = record.cookieHeader
            lastTopLevelRequestHadCookie = requestHasExpectedCookie
        }
        if record.path.hasPrefix("/fetch") {
            lastFetchRequestSeen = true
            lastFetchCookieHeader = record.cookieHeader
            lastFetchRequestHadCookie = requestHasExpectedCookie
        }

        let cookieText = record.cookieHeader.isEmpty ? "(none)" : record.cookieHeader
        appendLog("[\(requestSerialNumber)] \(record.method) \(record.path) Cookie: \(cookieText)")
        requestSerialNumber += 1
        updateStatus()
    }

    private func updateStatus() {
        let expectedCookie = "\(cookieName)=\(cookieValue)"

        if (lastTopLevelRequestSeen && !lastTopLevelRequestHadCookie) || (lastFetchRequestSeen && !lastFetchRequestHadCookie) {
            verdictLabel.text = "FAIL"
            verdictLabel.textColor = .white
            verdictLabel.backgroundColor = .systemRed
        } else {
            verdictLabel.text = ""
            verdictLabel.textColor = .clear
            verdictLabel.backgroundColor = .clear
        }

        statusLabel.text = """
        store: \(selectedStoreMode == .persistent ? "default persistent" : "nonpersistent")
        force flush SPI: \(forceFlushSwitch.isOn ? "enabled" : "disabled")
        cookie policy flush hack: \(cookiePolicyFlushHackSwitch.isOn ? "enabled" : "disabled")
        removeData flush hack: \(removeDataFlushHackSwitch.isOn ? "enabled" : "disabled")
        expected: \(expectedCookie)
        """
    }

    private func flushCookiesIfNeeded(dataStore: WKWebsiteDataStore, cookieStore: WKHTTPCookieStore, operation: String, completion: @escaping () -> Void) {
        let runCookiePolicyHackIfNeeded = { [weak self] in
            guard let self else {
                completion()
                return
            }
            self.flushCookiesWithCookiePolicyHackIfNeeded(cookieStore: cookieStore, operation: operation) {
                self.flushCookiesWithRemoveDataHackIfNeeded(dataStore: dataStore, operation: operation, completion: completion)
            }
        }
        guard forceFlushSwitch.isOn else {
            runCookiePolicyHackIfNeeded()
            return
        }

        let selector = NSSelectorFromString("_flushCookiesToDiskWithCompletionHandler:")
        guard cookieStore.responds(to: selector), let method = cookieStore.method(for: selector) else {
            appendLog("FORCE FLUSH SPI unavailable after \(operation)")
            runCookiePolicyHackIfNeeded()
            return
        }

        appendLog("FORCE FLUSH SPI started after \(operation)")
        typealias FlushCompletion = @convention(block) () -> Void
        typealias FlushCookiesFunction = @convention(c) (AnyObject, Selector, FlushCompletion) -> Void
        let flushCookies = unsafeBitCast(method, to: FlushCookiesFunction.self)
        let flushCompletion: FlushCompletion = { [weak self] in
            DispatchQueue.main.async {
                self?.appendLog("FORCE FLUSH SPI completed after \(operation)")
                runCookiePolicyHackIfNeeded()
            }
        }
        flushCookies(cookieStore, selector, flushCompletion)
    }

    private func flushCookiesWithCookiePolicyHackIfNeeded(cookieStore: WKHTTPCookieStore, operation: String, completion: @escaping () -> Void) {
        guard cookiePolicyFlushHackSwitch.isOn else {
            completion()
            return
        }

        guard #available(iOS 17.0, *) else {
            appendLog("COOKIE POLICY FLUSH HACK unavailable after \(operation): requires iOS 17")
            completion()
            return
        }

        appendLog("COOKIE POLICY FLUSH HACK started after \(operation)")
        cookieStore.getCookiePolicy { policy in
            cookieStore.setCookiePolicy(policy) { [weak self] in
                DispatchQueue.main.async {
                    self?.appendLog("COOKIE POLICY FLUSH HACK completed after \(operation)")
                    completion()
                }
            }
        }
    }

    private func flushCookiesWithRemoveDataHackIfNeeded(dataStore: WKWebsiteDataStore, operation: String, completion: @escaping () -> Void) {
        guard removeDataFlushHackSwitch.isOn else {
            completion()
            return
        }

        let futureDate = Date(timeIntervalSinceNow: 60 * 60 * 24 * 365 * 10)
        appendLog("PUBLIC FLUSH HACK started after \(operation)")
        dataStore.removeData(ofTypes: [WKWebsiteDataTypeCookies], modifiedSince: futureDate) { [weak self] in
            DispatchQueue.main.async {
                self?.appendLog("PUBLIC FLUSH HACK completed after \(operation)")
                completion()
            }
        }
    }

    private func appendLog(_ message: String) {
        let line = "\(formattedTimestamp())  \(message)\n"
        logView.text.append(line)
        let bottom = NSRange(location: max(logView.text.count - 1, 0), length: 1)
        logView.scrollRangeToVisible(bottom)
    }

    private func formattedTimestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter.string(from: Date())
    }

    private var selectedStoreMode: StoreMode {
        StoreMode(rawValue: storeControl.selectedSegmentIndex) ?? .persistent
    }

    private var activeDataStore: WKWebsiteDataStore {
        webView?.configuration.websiteDataStore ?? .default()
    }

    private var activeCookieStore: WKHTTPCookieStore {
        activeDataStore.httpCookieStore
    }

    private func makeCookie() -> HTTPCookie? {
        var properties: [HTTPCookiePropertyKey: Any] = [
            .domain: "127.0.0.1",
            .path: "/",
            .name: cookieName,
            .value: cookieValue,
            .originURL: "http://127.0.0.1/",
            .maximumAge: "86400",
        ]

        return HTTPCookie(properties: properties)
    }

    private func url(path: String) -> URL? {
        guard let baseURL else {
            return nil
        }
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        components?.path = path
        components?.queryItems = [
            URLQueryItem(name: "serial", value: String(requestSerialNumber)),
            URLQueryItem(name: "time", value: String(Int(Date().timeIntervalSince1970 * 1000))),
        ]
        return components?.url
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        appendLog("navigation finished")
        if launchOptions.autoFetchAfterNavigation {
            runFetchProbe()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        appendLog("navigation failed: \(error.localizedDescription)")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        appendLog("provisional navigation failed: \(error.localizedDescription)")
    }
}

final class CookieListViewController: UIViewController {
    private let cookieStore: WKHTTPCookieStore
    private let filterHost: String?
    private let textView = UITextView()

    init(cookieStore: WKHTTPCookieStore, filterHost: String?) {
        self.cookieStore = cookieStore
        self.filterHost = filterHost
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        title = filterHost.map { "Cookies: \($0)" } ?? "Cookies"
        view.backgroundColor = .systemBackground

        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(close))
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .refresh, target: self, action: #selector(reloadCookies))

        textView.isEditable = false
        textView.alwaysBounceVertical = true
        textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.backgroundColor = .secondarySystemBackground
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        textView.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(textView)
        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            textView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            textView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])

        reloadCookies()
    }

    @objc private func close() {
        dismiss(animated: true)
    }

    @objc private func reloadCookies() {
        textView.text = "Loading cookies..."
        cookieStore.getAllCookies { [weak self] cookies in
            DispatchQueue.main.async {
                self?.show(cookies)
            }
        }
    }

    private func show(_ cookies: [HTTPCookie]) {
        let sortedCookies = cookies.sorted {
            ($0.domain, $0.path, $0.name) < ($1.domain, $1.path, $1.name)
        }
        let displayedCookies = filterHost.map { host in
            sortedCookies.filter { Self.cookie($0, matches: host) }
        } ?? sortedCookies
        let header = filterHost.map { host in
            "Showing cookies for \(host)\n\(displayedCookies.count) matching cookies, \(sortedCookies.count) total cookies in data store"
        } ?? "\(sortedCookies.count) cookies in data store"

        guard !displayedCookies.isEmpty else {
            textView.text = "\(header)\n\nNo matching cookies."
            return
        }

        textView.text = "\(header)\n\n" + displayedCookies.map(cookieDescription).joined(separator: "\n\n")
    }

    private static func cookie(_ cookie: HTTPCookie, matches host: String) -> Bool {
        let host = host.lowercased()
        let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return host == domain || host.hasSuffix(".\(domain)")
    }

    private func cookieDescription(_ cookie: HTTPCookie) -> String {
        let expires = cookie.expiresDate.map { Self.dateFormatter.string(from: $0) } ?? "session"
        return """
        name: \(cookie.name)
        value: \(cookie.value)
        domain: \(cookie.domain)
        path: \(cookie.path)
        expires: \(expires)
        secure: \(cookie.isSecure)
        HTTPOnly: \(cookie.isHTTPOnly)
        """
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss ZZZZ"
        return formatter
    }()
}
