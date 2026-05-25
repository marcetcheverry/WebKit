import UIKit
import WebKit

final class ViewController: UIViewController, WKNavigationDelegate {
    private enum CookieMode: Int {
        case noExpires
        case maxAge
    }

    private enum StoreMode: Int {
        case persistent
        case nonPersistent
    }

    private struct LaunchOptions {
        var storeMode = StoreMode.persistent
        var cookieMode = CookieMode.noExpires
        var autoFetchAfterNavigation = false

        init(arguments: [String]) {
            for argument in arguments.dropFirst() {
                switch argument {
                case "--persistent":
                    storeMode = .persistent
                case "--nonpersistent":
                    storeMode = .nonPersistent
                case "--no-expires":
                    cookieMode = .noExpires
                case "--max-age":
                    cookieMode = .maxAge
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
    private let statusLabel = UILabel()
    private let storeControl = UISegmentedControl(items: ["Default", "Nonpersistent"])
    private let cookieModeControl = UISegmentedControl(items: ["No Expires", "Max-Age"])
    private let autoReloadSwitch = UISwitch()

    private var baseURL: URL?
    private var lastTopLevelRequestHadCookie = false
    private var lastTopLevelCookieHeader = ""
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
        cookieModeControl.selectedSegmentIndex = launchOptions.cookieMode.rawValue
        autoReloadSwitch.isOn = true

        statusLabel.numberOfLines = 0
        statusLabel.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        statusLabel.textColor = .secondaryLabel

        logView.isEditable = false
        logView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        logView.backgroundColor = .secondarySystemBackground
        logView.layer.cornerRadius = 8
        logView.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
    }

    private func configureLayout() {
        let topStack = UIStackView(arrangedSubviews: [
            labeledControl("Store", storeControl),
            labeledControl("Cookie", cookieModeControl),
            labeledSwitch("Auto reload on foreground", autoReloadSwitch),
            buttonRow([
                makeButton("Recreate", action: #selector(recreateWebView)),
                makeButton("Set + Load", action: #selector(setCookieAndLoad)),
                makeButton("Reload", action: #selector(reloadProbe)),
            ]),
            buttonRow([
                makeButton("Fetch", action: #selector(runFetchProbe)),
                makeButton("Delete Cookie", action: #selector(deleteCookie)),
                makeButton("Clear Log", action: #selector(clearLog)),
            ]),
            statusLabel,
        ])
        topStack.axis = .vertical
        topStack.spacing = 8
        topStack.translatesAutoresizingMaskIntoConstraints = false

        webViewContainer.translatesAutoresizingMaskIntoConstraints = false
        webViewContainer.layer.borderColor = UIColor.separator.cgColor
        webViewContainer.layer.borderWidth = 1

        logView.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(topStack)
        view.addSubview(webViewContainer)
        view.addSubview(logView)

        NSLayoutConstraint.activate([
            topStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            topStack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            topStack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),

            webViewContainer.topAnchor.constraint(equalTo: topStack.bottomAnchor, constant: 12),
            webViewContainer.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            webViewContainer.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            webViewContainer.heightAnchor.constraint(equalTo: view.heightAnchor, multiplier: 0.32),

            logView.topAnchor.constraint(equalTo: webViewContainer.bottomAnchor, constant: 12),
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

        activeCookieStore.setCookie(cookie) { [weak self] in
            DispatchQueue.main.async {
                self?.appendLog("set API cookie: \(cookie.name)=\(cookie.value), mode=\(self?.selectedCookieMode == .maxAge ? "Max-Age" : "No Expires")")
                self?.reloadProbe()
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

    @objc private func deleteCookie() {
        guard let cookie = makeCookie() else {
            appendLog("could not create HTTPCookie for deletion")
            return
        }

        activeCookieStore.delete(cookie) { [weak self] in
            DispatchQueue.main.async {
                self?.appendLog("deleted API cookie: \(cookie.name)")
                self?.reloadProbe()
            }
        }
    }

    @objc private func clearLog() {
        logView.text = ""
        lastTopLevelCookieHeader = ""
        lastTopLevelRequestHadCookie = false
        lastFetchCookieHeader = ""
        lastFetchRequestHadCookie = false
        updateStatus()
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
            lastTopLevelCookieHeader = record.cookieHeader
            lastTopLevelRequestHadCookie = requestHasExpectedCookie
        }
        if record.path.hasPrefix("/fetch") {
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
        let serverText = baseURL?.absoluteString ?? "(server starting)"
        let cookieHeader = lastTopLevelCookieHeader.isEmpty ? "(none)" : lastTopLevelCookieHeader
        let fetchCookieHeader = lastFetchCookieHeader.isEmpty ? "(none)" : lastFetchCookieHeader
        let topLevelVerdict = lastTopLevelRequestHadCookie ? "PASS: top-level request included \(expectedCookie)" : "WAIT/FAIL: last top-level request did not include \(expectedCookie)"
        let fetchVerdict = lastFetchRequestHadCookie ? "PASS: fetch included \(expectedCookie)" : "WAIT/FAIL: last fetch did not include \(expectedCookie)"
        statusLabel.text = """
        server: \(serverText)
        store: \(selectedStoreMode == .persistent ? "default persistent" : "nonpersistent")
        expected: \(expectedCookie)
        last top-level Cookie: \(cookieHeader)
        last fetch Cookie: \(fetchCookieHeader)
        \(topLevelVerdict)
        \(fetchVerdict)
        """
    }

    private func appendLog(_ message: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        let line = "\(formatter.string(from: Date()))  \(message)\n"
        logView.text.append(line)
        let bottom = NSRange(location: max(logView.text.count - 1, 0), length: 1)
        logView.scrollRangeToVisible(bottom)
    }

    private var selectedStoreMode: StoreMode {
        StoreMode(rawValue: storeControl.selectedSegmentIndex) ?? .persistent
    }

    private var selectedCookieMode: CookieMode {
        CookieMode(rawValue: cookieModeControl.selectedSegmentIndex) ?? .noExpires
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
        ]

        if selectedCookieMode == .maxAge {
            properties[.maximumAge] = "86400"
        }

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
