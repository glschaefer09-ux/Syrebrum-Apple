import Foundation

/// Bridge between the phone page (/phone/index.html) and the app.
///
/// The "Send to Muse" action is a button ON THE PHONE PAGE that calls a
/// NEW Syrebrum route, which posts ask_teammate to the CCDops queue.
///
/// TODO: that route does not exist yet on the hub. When it lands, the
/// phone page will call it directly with a fetch, exactly the way the
/// Android app's WebView will — the app itself must NOT invent its own
/// API call to the queue. This file exists so the TODO is visible in
/// the codebase and the message name is reserved in case the phone page
/// ever needs a native fallback.
///
/// Related TODO (hub phone-page work, not app work): the phone page also
/// needs a view that reads teammate_result, so results Muse completes
/// show up in the app.
public enum PhonePageBridge {
    /// localStorage key the phone page uses for the pairing code.
    /// Verified against the Android app (0.2.0 APK): the native side
    /// reads this key from the WebView to get the code for heartbeats.
    public static let pairingCodeStorageKey = "syrebrum.phone.code"

    /// localStorage key the phone page uses for its session.
    public static let sessionStorageKey = "syrebrum.phone.session"

    /// JavaScript that reads the pairing code back out of the phone
    /// page, exactly as the Android app does.
    public static let readPairingCodeScript =
        "(function(){try{return localStorage.getItem('syrebrum.phone.code')||''}catch(e){return ''}})()"

    /// JavaScript that signs the phone page out, exactly as the
    /// Android app does on the sign_out command: drop the code and the
    /// session from localStorage.
    public static let signOutScript =
        "try{localStorage.removeItem('syrebrum.phone.code');localStorage.removeItem('syrebrum.phone.session')}catch(e){}"

    /// Script-message name the phone page would post to if a native
    /// fallback is ever needed. Reserved, not wired up yet.
    public static let sendToMuseMessageName = "syrebrumSendToMuse"

    /// The "Talk to Ziggy" link target. The WebView opens https links
    /// in the matching app (see LinkPolicy); whether that opens the
    /// native Muse app or the web app depends on the phone, and the web
    /// app works either way.
    public static let talkToZiggyURL = URL(string: "https://muse.ai")!
}
