/*
 * Copyright (C) 2011, 2013 Apple Inc. All rights reserved.
 *
 * Redistribution and use in source and binary forms, with or without
 * modification, are permitted provided that the following conditions
 * are met:
 * 1. Redistributions of source code must retain the above copyright
 *    notice, this list of conditions and the following disclaimer.
 * 2. Redistributions in binary form must reproduce the above copyright
 *    notice, this list of conditions and the following disclaimer in the
 *    documentation and/or other materials provided with the distribution.
 *
 * THIS SOFTWARE IS PROVIDED BY APPLE INC. AND ITS CONTRIBUTORS ``AS IS''
 * AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO,
 * THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR
 * PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL APPLE INC. OR ITS CONTRIBUTORS
 * BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
 * CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
 * SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
 * INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
 * CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
 * ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF
 * THE POSSIBILITY OF SUCH DAMAGE.
 */

#include "config.h"
#include "WebCookieManager.h"

#include "Logging.h"
#include "MessageSenderInlines.h"
#include "NetworkProcess.h"
#include "NetworkProcessProxyMessages.h"
#include "WebCookieManagerMessages.h"
#include <WebCore/Cookie.h>
#include <WebCore/CookieStorage.h>
#include <WebCore/HTTPCookieAcceptPolicy.h>
#include <WebCore/NetworkStorageSession.h>
#include <wtf/MainThread.h>
#include <wtf/TZoneMallocInlines.h>
#include <wtf/URL.h>
#include <wtf/text/StringHash.h>
#include <wtf/text/WTFString.h>

namespace WebKit {
using namespace WebCore;

WTF_MAKE_TZONE_ALLOCATED_IMPL(WebCookieManager);

static void logCookieForChewyDebug(ASCIILiteral operation, PAL::SessionID sessionID, const Cookie& cookie)
{
    RELEASE_LOG(Storage, "CHEWY_COOKIE_DEBUG: WebCookieManager::%" PUBLIC_LOG_STRING " session=%" PRIu64 " cookie name=%" PUBLIC_LOG_STRING " domain=%" PUBLIC_LOG_STRING " path=%" PUBLIC_LOG_STRING " sessionOnly=%d hasExpires=%d expires=%f httpOnly=%d secure=%d",
        operation.characters(), sessionID.toUInt64(), cookie.name.utf8().data(), cookie.domain.utf8().data(), cookie.path.utf8().data(), cookie.session, !!cookie.expires, cookie.expires.value_or(0), cookie.httpOnly, cookie.secure);
}

ASCIILiteral WebCookieManager::supplementName()
{
    return "WebCookieManager"_s;
}

WebCookieManager::WebCookieManager(NetworkProcess& process)
    : m_process(process)
{
    process.addMessageReceiver(Messages::WebCookieManager::messageReceiverName(), *this);
}

WebCookieManager::~WebCookieManager() = default;

void WebCookieManager::ref() const
{
    m_process->ref();
}

void WebCookieManager::deref() const
{
    m_process->deref();
}

void WebCookieManager::getHostnamesWithCookies(PAL::SessionID sessionID, CompletionHandler<void(Vector<String>&&)>&& completionHandler)
{
    HashSet<String> hostnames;
    if (CheckedPtr storageSession = m_process->storageSession(sessionID))
        storageSession->getHostnamesWithCookies(hostnames);
    completionHandler(copyToVector(hostnames));
}

void WebCookieManager::deleteCookiesForHostnames(PAL::SessionID sessionID, const Vector<String>& hostnames, CompletionHandler<void()>&& completionHandler)
{
    if (CheckedPtr storageSession = m_process->storageSession(sessionID))
        storageSession->deleteCookiesForHostnames(hostnames, WTF::move(completionHandler));
    else
        completionHandler();
}

void WebCookieManager::deleteAllCookies(PAL::SessionID sessionID, CompletionHandler<void()>&& completionHandler)
{
    RELEASE_LOG(Storage, "CHEWY_COOKIE_DEBUG: WebCookieManager::deleteAllCookies session=%" PRIu64, sessionID.toUInt64());
    if (CheckedPtr storageSession = m_process->storageSession(sessionID))
        storageSession->deleteAllCookies(WTF::move(completionHandler));
    else
        completionHandler();
}

void WebCookieManager::deleteCookie(PAL::SessionID sessionID, const Cookie& cookie, CompletionHandler<void()>&& completionHandler)
{
    logCookieForChewyDebug("deleteCookie"_s, sessionID, cookie);
    if (CheckedPtr storageSession = m_process->storageSession(sessionID))
        storageSession->deleteCookie(cookie, WTF::move(completionHandler));
    else
        completionHandler();
}

void WebCookieManager::deleteAllCookiesModifiedSince(PAL::SessionID sessionID, WallTime time, CompletionHandler<void()>&& completionHandler)
{
    if (CheckedPtr storageSession = m_process->storageSession(sessionID))
        storageSession->deleteAllCookiesModifiedSince(time, WTF::move(completionHandler));
    else
        completionHandler();
}

void WebCookieManager::getAllCookies(PAL::SessionID sessionID, CompletionHandler<void(Vector<WebCore::Cookie>&&)>&& completionHandler)
{
    Vector<Cookie> cookies;
    if (CheckedPtr storageSession = m_process->storageSession(sessionID))
        cookies = storageSession->getAllCookies();
    RELEASE_LOG(Storage, "CHEWY_COOKIE_DEBUG: WebCookieManager::getAllCookies session=%" PRIu64 " count=%zu hasAt=%d", sessionID.toUInt64(), static_cast<size_t>(cookies.size()), cookies.containsIf([](auto& cookie) { return cookie.name == "at"_s && !cookie.value.isEmpty(); }));
    completionHandler(WTF::move(cookies));
}

void WebCookieManager::getCookies(PAL::SessionID sessionID, const URL& url, CompletionHandler<void(Vector<WebCore::Cookie>&&)>&& completionHandler)
{
    Vector<Cookie> cookies;
    if (CheckedPtr storageSession = m_process->storageSession(sessionID))
        cookies = storageSession->getCookies(url);
    completionHandler(WTF::move(cookies));
}

void WebCookieManager::setCookie(PAL::SessionID sessionID, const Vector<Cookie>& cookies, uint64_t cookiesVersion, CompletionHandler<void()>&& completionHandler)
{
    RELEASE_LOG(Storage, "CHEWY_COOKIE_DEBUG: WebCookieManager::setCookie session=%" PRIu64 " count=%zu version=%" PRIu64, sessionID.toUInt64(), static_cast<size_t>(cookies.size()), cookiesVersion);
    if (CheckedPtr storageSession = m_process->storageSession(sessionID)) {
        for (auto& cookie : cookies) {
            logCookieForChewyDebug("setCookie"_s, sessionID, cookie);
            storageSession->setCookie(cookie);
        }
        storageSession->setCookiesVersion(cookiesVersion);
    } else
        RELEASE_LOG_ERROR(Storage, "%p - WebCookieManager::setCookie failed to set cookies and version (%" PRIu64 ") for session %" PRIu64, this, cookiesVersion, sessionID.toUInt64());
    completionHandler();
}

void WebCookieManager::setCookies(PAL::SessionID sessionID, const Vector<Cookie>& cookies, const URL& url, const URL& mainDocumentURL, CompletionHandler<void()>&& completionHandler)
{
    if (CheckedPtr storageSession = m_process->storageSession(sessionID))
        storageSession->setCookies(cookies, url, mainDocumentURL);
    completionHandler();
}

void WebCookieManager::notifyCookiesDidChange(PAL::SessionID sessionID)
{
    ASSERT(RunLoop::isMain());
    protect(m_process)->send(Messages::NetworkProcessProxy::CookiesDidChange(sessionID), 0);
}

void WebCookieManager::startObservingCookieChanges(PAL::SessionID sessionID)
{
    if (CheckedPtr storageSession = m_process->storageSession(sessionID)) {
        WebCore::startObservingCookieChanges(*storageSession, [weakThis = WeakPtr { *this }, sessionID] {
            if (RefPtr protectedThis = weakThis.get())
                protectedThis->notifyCookiesDidChange(sessionID);
        });
    }
}

void WebCookieManager::stopObservingCookieChanges(PAL::SessionID sessionID)
{
    if (CheckedPtr storageSession = m_process->storageSession(sessionID))
        WebCore::stopObservingCookieChanges(*storageSession);
}

void WebCookieManager::setHTTPCookieAcceptPolicy(PAL::SessionID sessionID, HTTPCookieAcceptPolicy policy, CompletionHandler<void()>&& completionHandler)
{
    RELEASE_LOG(Storage, "WebCookieManager::setHTTPCookieAcceptPolicy set policy %d for session %" PRIu64, static_cast<int>(policy), sessionID.toUInt64());
    platformSetHTTPCookieAcceptPolicy(sessionID, policy, [policy, process = protect(m_process), completionHandler = WTF::move(completionHandler)] () mutable {
        process->cookieAcceptPolicyChanged(policy);
        completionHandler();
    });
}

void WebCookieManager::getHTTPCookieAcceptPolicy(PAL::SessionID sessionID, CompletionHandler<void(HTTPCookieAcceptPolicy)>&& completionHandler)
{
    if (CheckedPtr storageSession = m_process->storageSession(sessionID))
        completionHandler(storageSession->cookieAcceptPolicy());
    else
        completionHandler(HTTPCookieAcceptPolicy::Never);
}

} // namespace WebKit
