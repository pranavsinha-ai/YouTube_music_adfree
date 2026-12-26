import Foundation
import WebKit

public enum ScriptletProvider {
    public static func makeAllScripts() -> [WKUserScript] {
        [
            WKUserScript(
                source: adPruneAndAntiAdblockScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true,
                in: .page
            ),
            WKUserScript(
                source: cosmeticCleanupScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true,
                in: .page
            ),
            WKUserScript(
                source: mediaSessionBridgeScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true,
                in: .page
            ),
            WKUserScript(
                source: backgroundAudioAndNavigationScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true,
                in: .page
            ),
        ]
    }

    public static let adPruneAndAntiAdblockScript: String = #"""
    (function () {
      'use strict';
      if (window.__ytmShieldInjected) return;
      window.__ytmShieldInjected = true;

      var AD_KEYS = [
        'adPlacements',
        'playerAds',
        'adSlots',
        'adBreakHeartbeatParams',
        'adBreaks'
      ];

      function pruneObject(obj) {
        if (!obj || typeof obj !== 'object') return obj;
        for (var i = 0; i < AD_KEYS.length; i++) {
          var key = AD_KEYS[i];
          if (key in obj) {
            try { delete obj[key]; } catch (_) { obj[key] = undefined; }
          }
        }
        if (obj.playerResponse && typeof obj.playerResponse === 'object') {
          pruneObject(obj.playerResponse);
        }
        return obj;
      }

      // 1. json-prune on JSON.parse
      var origParse = JSON.parse;
      JSON.parse = function () {
        var result = origParse.apply(this, arguments);
        if (result && typeof result === 'object') {
          if (result.adPlacements || result.playerAds || result.adSlots || result.playerResponse) {
            pruneObject(result);
          }
        }
        return result;
      };

      // 2. json-prune on Response.prototype.json for /youtubei/v1/player
      if (window.Response && Response.prototype.json) {
        var origJson = Response.prototype.json;
        Response.prototype.json = function () {
          var url = (this && this.url) ? this.url : '';
          var p = origJson.apply(this, arguments);
          if (url.indexOf('/youtubei/v1/player') !== -1) {
            return p.then(function (data) { return pruneObject(data); });
          }
          return p;
        };
      }

      // 3. set-constant / trap for window.ytInitialPlayerResponse
      var _initialPlayerResponse = undefined;
      try {
        Object.defineProperty(window, 'ytInitialPlayerResponse', {
          configurable: true,
          get: function () { return _initialPlayerResponse; },
          set: function (val) { _initialPlayerResponse = pruneObject(val); }
        });
      } catch (_) {}

      // 4. Minimal set-constant guard against basic adblock flag checks
      try {
        Object.defineProperty(window, 'google_ad_status', {
          configurable: true,
          get: function () { return 1; },
          set: function () {}
        });
      } catch (_) {}

      // 5. abort-on-property-read helper for bait property probes
      try {
        var originalFetch = window.fetch;
        if (typeof originalFetch === 'function') {
          window.fetch = function (input, init) {
            var url = typeof input === 'string' ? input : (input && input.url ? input.url : '');
            if (url.indexOf('/youtubei/v1/player/ad_break') !== -1 ||
                url.indexOf('/pagead/') !== -1 ||
                url.indexOf('/api/stats/ads') !== -1) {
              return Promise.resolve(new Response('{}', {
                status: 200,
                headers: { 'Content-Type': 'application/json' }
              }));
            }
            return originalFetch.apply(this, arguments);
          };
        }
      } catch (_) {}

      // 6. Auto-skip any residual ad video element if one ever slips through
      setInterval(function () {
        var skipBtn = document.querySelector('.ytp-skip-ad-button, .ytp-ad-skip-button, .ytp-ad-skip-button-modern');
        if (skipBtn && typeof skipBtn.click === 'function') {
          skipBtn.click();
        }
      }, 600);
    })();
    """#

    public static let cosmeticCleanupScript: String = #"""
    (function () {
      'use strict';
      if (window.__ytmShieldCosmeticInjected) return;
      window.__ytmShieldCosmeticInjected = true;

      var CSS = [
        'ytmusic-mealbar-promo-renderer,',
        'yt-mealbar-promo-renderer,',
        'tp-yt-paper-dialog:has(ytmusic-mealbar-promo-renderer),',
        'tp-yt-paper-dialog:has(yt-mealbar-promo-renderer),',
        'ytd-enforcement-message-view-model,',
        'tp-yt-paper-dialog:has(ytd-enforcement-message-view-model),',
        'ytm-mealbar-promo-renderer,',
        'ytm-promoted-sparkles-web-renderer,',
        'ytm-companion-ad-renderer,',
        'ytd-ad-slot-renderer,',
        'ytd-banner-promo-renderer,',
        'ytmusic-statement-banner-renderer,',
        '.ytp-ad-module,',
        '.ytp-ad-overlay-container {',
        '  display: none !important;',
        '}',
        '/* Hide web bottom pivot bar so the floating glass pill matches Image 2 */',
        '#guide-button, ytmusic-pivot-bar-renderer {',
        '  display: none !important;',
        '}',
        '/* Hide entire empty top nav bar so content scrolls cleanly behind the Dynamic Island */',
        'ytmusic-nav-bar,',
        'ytmusic-nav-bar .left-content,',
        'ytmusic-nav-bar #left-content,',
        'ytmusic-nav-bar a.ytmusic-logo,',
        'ytmusic-nav-bar #logo,',
        'ytmusic-nav-bar .logo,',
        'ytmusic-nav-bar .right-content,',
        'ytmusic-nav-bar #right-content,',
        'ytmusic-nav-bar ytmusic-search-box,',
        'ytmusic-nav-bar a.sign-in-link,',
        'ytmusic-nav-bar .sign-in-link,',
        'ytmusic-nav-bar ytmusic-settings-button,',
        'ytmusic-nav-bar .ytmusic-settings-button {',
        '  display: none !important;',
        '}',
        '/* Hide web full-screen player page permanently (replaced by native Liquid Glass NowPlayingOverlayView) */',
        '/* Audio element & side-panel DOM stay alive so playback, Up next, Lyrics, Comments & Related keep working */',
        'ytmusic-player-page {',
        '  display: none !important;',
        '  opacity: 0 !important;',
        '  pointer-events: none !important;',
        '}',
        '/* Hide duplicate web mini-player so our floating glass mini-player pill sits cleanly above the bottom bar */',
        'ytmusic-player-bar,',
        'ytmusic-player-bar[slot="player-bar"],',
        'ytmusic-app-layout ytmusic-player-bar,',
        'ytmusic-app-layout #player-bar-background,',
        '#player-bar-background {',
        '  display: none !important;',
        '  visibility: hidden !important;',
        '  opacity: 0 !important;',
        '  pointer-events: none !important;',
        '  height: 0 !important;',
        '  min-height: 0 !important;',
        '  max-height: 0 !important;',
        '  overflow: hidden !important;',
        '  transform: translateY(200%) !important;',
        '}',
        '/* Hide ALL duplicate Up next / Lyrics / Comments / Related tab bars inside player & side panel */',
        'ytmusic-player-page #tabs,',
        'ytmusic-player-page #tabsContent,',
        'ytmusic-player-page tp-yt-paper-tabs,',
        'ytmusic-player-page .tab-header-container,',
        'ytmusic-player-page #tab-renderer-tabs,',
        '#side-panel tp-yt-paper-tabs,',
        '.side-panel tp-yt-paper-tabs,',
        '#side-panel #tabs {',
        '  display: none !important;',
        '}',
        '/* Hide YouTube Music default song popup menu (replaced by native translucent glass Add-to-Library sheet) */',
        'tp-yt-iron-dropdown:has(ytmusic-menu-popup-renderer),',
        'ytmusic-menu-popup-renderer {',
        '  display: none !important;',
        '}',
        '/* Hide #side-panel by default on the Now Playing screen so it never sits behind the song */',
        'ytmusic-player-page[player-page-open_] #side-panel,',
        'ytmusic-player-page[player-page-open_] .side-panel {',
        '  display: none !important;',
        '}',
        '/* When user taps Up next / Lyrics / Comments / Related, float it as a translucent glass sheet over the song */',
        'html[data-ytm-panel-open="1"] ytmusic-player-page[player-page-open_] #side-panel,',
        'html[data-ytm-panel-open="1"] ytmusic-player-page[player-page-open_] .side-panel {',
        '  display: block !important;',
        '  position: fixed !important;',
        '  left: 12px !important;',
        '  right: 12px !important;',
        '  bottom: 92px !important;',
        '  height: 54vh !important;',
        '  max-height: 54vh !important;',
        '  overflow-y: auto !important;',
        '  -webkit-overflow-scrolling: touch !important;',
        '  border-radius: 26px !important;',
        '  background: rgba(16, 16, 20, 0.80) !important;',
        '  -webkit-backdrop-filter: blur(28px) saturate(160%) !important;',
        '  backdrop-filter: blur(28px) saturate(160%) !important;',
        '  border: 1px solid rgba(255, 255, 255, 0.18) !important;',
        '  box-shadow: 0 18px 48px rgba(0, 0, 0, 0.65) !important;',
        '  padding: 12px 10px 24px 10px !important;',
        '  z-index: 9998 !important;',
        '}',
        'html, body, ytmusic-app {',
        '  background-color: #030303 !important;',
        '}',
        '/* Hide desktop/iPadOS left sidebar guide (Home, Explore, Library, Sign in) & reclaim full width */',
        'ytmusic-guide-renderer,',
        '#guide-wrapper,',
        '#guide,',
        '#guide-spacer,',
        '#mini-guide-background,',
        '#mini-guide,',
        'tp-yt-app-drawer {',
        '  display: none !important;',
        '  width: 0 !important;',
        '  min-width: 0 !important;',
        '}',
        'ytmusic-app-layout {',
        '  --ytmusic-nav-bar-height: 0px !important;',
        '  --ytmusic-guide-width: 0px !important;',
        '  --ytmusic-mini-guide-width: 0px !important;',
        '  --ytmusic-content-width: 100vw !important;',
        '  --ytmusic-content-padding: 16px !important;',
        '  padding-top: env(safe-area-inset-top) !important;',
        '  padding-bottom: 164px !important;',
        '}',
        'ytmusic-app-layout > #content {',
        '  margin-left: 0 !important;',
        '  margin-right: 0 !important;',
        '  padding-left: 0 !important;',
        '  width: 100% !important;',
        '  height: auto !important;',
        '  min-height: 100vh !important;',
        '}',
        'ytmusic-fullbleed-header-renderer,',
        'ytmusic-browse-response #background,',
        '#background.ytmusic-browse-response,',
        '.background-gradient {',
        '  left: 0 !important;',
        '  right: 0 !important;',
        '  width: 100vw !important;',
        '}',
        '@media (min-width: 768px) {',
        '  ytmusic-section-list-renderer,',
        '  ytmusic-chip-cloud-renderer {',
        '    padding-left: 24px !important;',
        '    box-sizing: border-box !important;',
        '  }',
        '}',
        'html, body {',
        '  overflow-x: hidden !important;',
        '  overflow-y: auto !important;',
        '  height: 100% !important;',
        '  width: 100% !important;',
        '}'
      ].join('\n');

      function injectStyle() {
        var root = document.head || document.documentElement;
        if (!root) return false;
        if (document.getElementById('ytm-shield-cosmetic')) return true;
        var style = document.createElement('style');
        style.id = 'ytm-shield-cosmetic';
        style.textContent = CSS;
        root.appendChild(style);
        return true;
      }

      function stripSmartBanner() {
        var metas = document.querySelectorAll('meta[name="apple-itunes-app"]');
        for (var i = 0; i < metas.length; i++) {
          metas[i].parentNode && metas[i].parentNode.removeChild(metas[i]);
        }
        // Force-hide YouTube Music's own bottom player bar & background via inline !important
        // (immune to Polymer/specificity overrides on macOS/iPadOS/iOS).
        var bars = document.querySelectorAll('ytmusic-player-bar, #player-bar-background, [slot="player-bar"]');
        for (var b = 0; b < bars.length; b++) {
          var s = bars[b].style;
          s.setProperty('display', 'none', 'important');
          s.setProperty('visibility', 'hidden', 'important');
          s.setProperty('opacity', '0', 'important');
          s.setProperty('height', '0px', 'important');
          s.setProperty('max-height', '0px', 'important');
          s.setProperty('pointer-events', 'none', 'important');
          s.setProperty('transform', 'translateY(200%)', 'important');
        }
        // Ensure edge-to-edge rendering including Dynamic Island
        var vp = document.querySelector('meta[name="viewport"]');
        if (vp && (vp.getAttribute('content') || '').indexOf('viewport-fit=cover') === -1) {
          vp.setAttribute('content', 'width=device-width, initial-scale=1.0, maximum-scale=1.0, viewport-fit=cover');
        }
      }

      setInterval(stripSmartBanner, 500);

      if (!injectStyle()) {
        document.addEventListener('DOMContentLoaded', function () {
          injectStyle();
          stripSmartBanner();
        }, { once: true });
      } else {
        stripSmartBanner();
      }

      var observer = new MutationObserver(function () {
        injectStyle();
        stripSmartBanner();
      });
      observer.observe(document.documentElement, { childList: true, subtree: true });
    })();
    """#

    public static let mediaSessionBridgeScript: String = #"""
    (function () {
      'use strict';
      if (window.__ytmMediaBridgeInjected) return;
      window.__ytmMediaBridgeInjected = true;

      function post(payload) {
        try {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.mediaSessionBridge) {
            window.webkit.messageHandlers.mediaSessionBridge.postMessage(payload);
          }
        } catch (_) {}
      }

      var actionHandlers = {};
      window.__ytmInvokeAction = function (action, details) {
        var fn = actionHandlers[action];
        if (typeof fn === 'function') {
          try { fn(details || {}); return true; } catch (_) {}
        }
        // Fallback to direct media element control for play/pause/seek
        var media = document.querySelector('video, audio');
        if (media) {
          if (action === 'play') { media.play().catch(function () {}); return true; }
          if (action === 'pause') { media.pause(); return true; }
          if (action === 'seekto' && details && typeof details.seekTime === 'number') {
            media.currentTime = details.seekTime;
            return true;
          }
        }
        return false;
      };

      if (navigator.mediaSession) {
        var ms = navigator.mediaSession;
        var origSetAction = ms.setActionHandler ? ms.setActionHandler.bind(ms) : null;
        if (origSetAction) {
          ms.setActionHandler = function (action, handler) {
            actionHandlers[action] = handler;
            try { return origSetAction(action, handler); } catch (_) {}
          };
        }

        var origSetPosition = ms.setPositionState ? ms.setPositionState.bind(ms) : null;
        if (origSetPosition) {
          ms.setPositionState = function (state) {
            if (state && typeof state === 'object') {
              post({
                type: 'positionState',
                duration: state.duration || 0,
                position: state.position || 0,
                playbackRate: state.playbackRate || 1
              });
            }
            try { return origSetPosition(state); } catch (_) {}
          };
        }

        var lastMetaKey = '';
        var lastState = '';
        var lastPosSent = 0;

        setInterval(function () {
          var meta = ms.metadata;
          if (meta) {
            var art = '';
            if (meta.artwork && meta.artwork.length > 0) {
              var best = meta.artwork[meta.artwork.length - 1];
              art = (best && best.src) ? best.src : '';
            }
            var key = [meta.title || '', meta.artist || '', meta.album || '', art].join('|');
            if (key !== lastMetaKey) {
              lastMetaKey = key;
              post({
                type: 'metadata',
                title: meta.title || '',
                artist: meta.artist || '',
                album: meta.album || '',
                artworkURL: art
              });
            }
          }

          var media = document.querySelector('video, audio');
          var state = ms.playbackState || 'none';
          if (media && state === 'none') {
            state = media.paused ? 'paused' : 'playing';
          }
          if (state !== lastState) {
            lastState = state;
            post({
              type: 'playbackState',
              playbackState: state
            });
          }

          var now = Date.now();
          if (media && isFinite(media.duration) && media.duration > 0 && now - lastPosSent > 2000) {
            lastPosSent = now;
            post({
              type: 'positionState',
              duration: media.duration,
              position: media.currentTime || 0,
              playbackRate: media.paused ? 0 : (media.playbackRate || 1)
            });
          }
        }, 500);
      }
    })();
    """#

    public static let backgroundAudioAndNavigationScript: String = #"""
    (function () {
      'use strict';
      if (window.__ytmBgNavInjected) return;
      window.__ytmBgNavInjected = true;

      // --- 1. Background Audio Persistence (Visibility API Spoof) ---
      try {
        Object.defineProperty(document, 'hidden', { get: function () { return false; }, configurable: true });
        Object.defineProperty(document, 'webkitHidden', { get: function () { return false; }, configurable: true });
        Object.defineProperty(document, 'visibilityState', { get: function () { return 'visible'; }, configurable: true });
        Object.defineProperty(document, 'webkitVisibilityState', { get: function () { return 'visible'; }, configurable: true });
      } catch (_) {}

      var BLOCKED_EVENTS = ['visibilitychange', 'webkitvisibilitychange', 'pagehide', 'freeze'];
      var origAddListener = EventTarget.prototype.addEventListener;
      EventTarget.prototype.addEventListener = function (type, listener, options) {
        if (BLOCKED_EVENTS.indexOf(type) !== -1) {
          return;
        }
        return origAddListener.call(this, type, listener, options);
      };

      // Also swallow inline event handlers and block pause caused solely by lock/background
      for (var i = 0; i < BLOCKED_EVENTS.length; i++) {
        (function (evName) {
          window.addEventListener(evName, function (e) {
            e.stopImmediatePropagation();
          }, true);
        })(BLOCKED_EVENTS[i]);
      }

      // --- 2. Search Back Button -> Home Screen (SPA, never reloads/stops audio) ---
      function goHome() {
        var homeTab = document.querySelector(
          'ytmusic-pivot-bar-item-renderer a[href="/"], ytmusic-pivot-bar-item-renderer:first-child'
        );
        if (homeTab && typeof homeTab.click === 'function') {
          homeTab.click();
          return;
        }
        try {
          window.history.pushState({}, '', '/');
          window.dispatchEvent(new PopStateEvent('popstate'));
        } catch (_) {}
      }

      document.addEventListener('click', function (e) {
        var target = e.target;
        if (!target || !target.closest) return;

        // Check if user tapped the "Downloads" replacement tab
        var dlTab = target.closest('[data-ytm-downloads-tab="1"]');
        if (dlTab) {
          e.preventDefault();
          e.stopPropagation();
          e.stopImmediatePropagation();
          try {
            if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.downloadsBridge) {
              window.webkit.messageHandlers.downloadsBridge.postMessage({ type: 'openDownloads' });
            }
          } catch (_) {}
          return;
        }

        // Check if user tapped the back button on search
        var inSearch = window.location.pathname.indexOf('/search') === 0 ||
          !!document.querySelector('ytmusic-search-box[opened], ytmusic-search-box[has-query]');
        if (!inSearch) return;

        var backBtn = target.closest(
          'ytmusic-search-box #back-button, ' +
          'ytmusic-search-box tp-yt-paper-icon-button[aria-label*="Back" i], ' +
          'ytmusic-search-box button[aria-label*="Back" i], ' +
          'ytmusic-search-box .back-button, ' +
          'ytmusic-nav-bar tp-yt-paper-icon-button[aria-label*="Back" i], ' +
          'ytmusic-nav-bar button[aria-label*="Back" i]'
        );
        if (backBtn) {
          e.preventDefault();
          e.stopPropagation();
          e.stopImmediatePropagation();
          goHome();
        }
      }, true);

      // --- 3. Replace "Upgrade" Pivot Tab with "Downloads" ---
      function buildDownloadSVG() {
        var ns = 'http://www.w3.org/2000/svg';
        var svg = document.createElementNS(ns, 'svg');
        svg.setAttribute('viewBox', '0 0 24 24');
        svg.setAttribute('width', '24');
        svg.setAttribute('height', '24');
        svg.setAttribute('fill', 'currentColor');
        var path = document.createElementNS(ns, 'path');
        path.setAttribute('d', 'M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm0 14.5l-4.5-4.5 1.41-1.41L11 12.67V7h2v5.67l2.09-2.08L16.5 12 12 16.5z');
        svg.appendChild(path);
        return svg;
      }

      function transformUpgradeTab() {
        var items = document.querySelectorAll('ytmusic-pivot-bar-item-renderer');
        for (var i = 0; i < items.length; i++) {
          var item = items[i];
          if (item.getAttribute('data-ytm-downloads-tab') === '1') continue;
          var label = (item.textContent || '').trim().toLowerCase();
          var link = item.querySelector('a[href*="music_premium"], a[href*="premium"]');
          if (label === 'upgrade' || label === 'premium' || link) {
            item.setAttribute('data-ytm-downloads-tab', '1');
            item.setAttribute('aria-label', 'Downloads');
            // Replace label text while preserving exact YouTube Music styling
            var titleEl = item.querySelector('.tab-title, yt-formatted-string');
            if (titleEl) {
              titleEl.textContent = 'Downloads';
            }
            // Replace icon SVG cleanly (Trusted Types safe: DOM nodes only)
            var iconContainer = item.querySelector('tp-yt-iron-icon, yt-icon, .tab-icon');
            if (iconContainer) {
              while (iconContainer.firstChild) {
                iconContainer.removeChild(iconContainer.firstChild);
              }
              iconContainer.appendChild(buildDownloadSVG());
            }
            if (link) {
              link.removeAttribute('href');
            }
          }
        }
      }

      function startObserver() {
        transformUpgradeTab();
        var obs = new MutationObserver(function () {
          transformUpgradeTab();
        });
        obs.observe(document.documentElement, { childList: true, subtree: true });
      }

      // --- 4. Track Now Playing Player Page state & expose open/close/tab switcher ---
      window.__ytmOpenPlayerPage = function () {
        var playerPage = document.querySelector('ytmusic-player-page');
        var toggle = document.querySelector('ytmusic-player-bar .toggle-player-page-button, ytmusic-player-bar .middle-controls');
        if (toggle && typeof toggle.click === 'function') {
          toggle.click();
        }
        if (playerPage) {
          playerPage.setAttribute('player-page-open_', '');
          playerPage.setAttribute('is-player-page-open', '');
          playerPage.removeAttribute('player-page-closed_');
        }
        document.documentElement.removeAttribute('data-ytm-panel-open');
        window.dispatchEvent(new Event('resize'));
        lastPlayerOpen = true;
        try {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.downloadsBridge) {
            window.webkit.messageHandlers.downloadsBridge.postMessage({
              type: 'playerPageState',
              isOpen: true
            });
            window.webkit.messageHandlers.downloadsBridge.postMessage({
              type: 'playerPanelState',
              isOpen: false
            });
          }
        } catch (_) {}
        return true;
      };

      // --- 6. Sync locally downloaded song IDs (green offline badge + intercept click to play local copy) ---
      var downloadedSet = {};

      function extractVideoID(href) {
        if (!href) return null;
        var m = href.match(/[?&]v=([a-zA-Z0-9_-]{6,})/);
        return m ? m[1] : null;
      }

      function applyOfflineBadges() {
        var rows = document.querySelectorAll('ytmusic-responsive-list-item-renderer, ytmusic-two-row-item-renderer, ytmusic-list-item-renderer');
        for (var i = 0; i < rows.length; i++) {
          var row = rows[i];
          var link = row.querySelector('a[href*="watch?v="]');
          var vid = link ? extractVideoID(link.getAttribute('href') || link.href) : null;
          var existing = row.querySelector('[data-ytm-offline-badge="1"]');
          if (vid && downloadedSet[vid]) {
            if (!existing) {
              var titleEl = row.querySelector('.title, yt-formatted-string.title');
              if (titleEl) {
                var badge = document.createElement('span');
                badge.setAttribute('data-ytm-offline-badge', '1');
                badge.textContent = '✓';
                badge.style.display = 'inline-flex';
                badge.style.alignItems = 'center';
                badge.style.justifyContent = 'center';
                badge.style.width = '15px';
                badge.style.height = '15px';
                badge.style.borderRadius = '50%';
                badge.style.backgroundColor = '#737378';
                badge.style.color = '#FFFFFF';
                badge.style.fontSize = '10px';
                badge.style.fontWeight = '700';
                badge.style.marginLeft = '6px';
                badge.style.verticalAlign = 'middle';
                titleEl.appendChild(badge);
              }
            }
          } else if (existing && existing.parentNode) {
            existing.parentNode.removeChild(existing);
          }
        }
      }

      window.__ytmSetDownloadedIDs = function (ids) {
        downloadedSet = {};
        if (Array.isArray(ids)) {
          for (var i = 0; i < ids.length; i++) {
            downloadedSet[ids[i]] = true;
          }
        }
        applyOfflineBadges();
      };

      document.addEventListener('click', function (e) {
        var target = e.target;
        if (!target || !target.closest) return;
        // Ignore clicks on triple-dot menu buttons
        if (target.closest('ytmusic-menu-renderer, [aria-label*="Action menu" i]')) return;
        var row = target.closest('ytmusic-responsive-list-item-renderer, ytmusic-two-row-item-renderer, ytmusic-list-item-renderer');
        if (!row) return;
        var link = row.querySelector('a[href*="watch?v="]');
        var vid = link ? extractVideoID(link.getAttribute('href') || link.href) : null;
        if (vid && downloadedSet[vid]) {
          e.preventDefault();
          e.stopPropagation();
          e.stopImmediatePropagation();
          try {
            if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.downloadsBridge) {
              window.webkit.messageHandlers.downloadsBridge.postMessage({
                type: 'playLocalSong',
                songID: vid
              });
            }
          } catch (_) {}
        }
      }, true);

      setInterval(applyOfflineBadges, 1500);

      // --- 5. Intercept triple-dot (⋮) menu on ANY song -> open native glass Add-to-Library menu ---
      document.addEventListener('click', function (e) {
        var target = e.target;
        if (!target || !target.closest) return;
        var menuBtn = target.closest(
          'ytmusic-menu-renderer tp-yt-paper-icon-button, ' +
          'ytmusic-menu-renderer button, ' +
          'tp-yt-paper-icon-button[aria-label*="Action menu" i], ' +
          'button[aria-label*="Action menu" i]'
        );
        if (!menuBtn) return;

        var row = target.closest(
          'ytmusic-responsive-list-item-renderer, ' +
          'ytmusic-two-row-item-renderer, ' +
          'ytmusic-list-item-renderer, ' +
          'ytmusic-player-queue-item, ' +
          'ytmusic-player-page'
        );
        var title = '';
        var artist = '';
        var url = window.location.href;
        var artworkURL = '';

        if (row) {
          var candidates = [
            row.querySelector('.title-column yt-formatted-string.title'),
            row.querySelector('.title-column a'),
            row.querySelector('.song-title'),
            row.querySelector('.title'),
            row.querySelector('yt-formatted-string.title'),
            row.querySelector('yt-formatted-string'),
            row.querySelector('a[href*="watch?v="]')
          ];
          for (var ci = 0; ci < candidates.length; ci++) {
            var el = candidates[ci];
            if (!el) continue;
            var cand = (el.innerText || el.textContent || el.getAttribute('title') || el.getAttribute('aria-label') || '').trim().split('\n')[0].trim();
            if (cand && cand.toLowerCase() !== 'unknown song' && !/^\d+:\d+$/.test(cand)) {
              title = cand;
              break;
            }
          }
          // Last-resort text scan of the row lines
          if (!title && row.innerText) {
            var lines = row.innerText.split('\n');
            for (var li = 0; li < lines.length; li++) {
              var ln = lines[li].trim();
              if (ln && ln.length > 1 && !/^\d+:\d+$/.test(ln) && ln !== '•' && ln !== '⋮') {
                title = ln;
                break;
              }
            }
          }
          if (!title) {
            var altImg = row.querySelector('img[alt]');
            if (altImg && altImg.getAttribute('alt')) {
              title = altImg.getAttribute('alt').trim();
            }
          }
          var subEl = row.querySelector(
            '.secondary-flex-columns yt-formatted-string, ' +
            '.secondary-flex-columns, ' +
            '.subtitle, ' +
            '.byline'
          );
          if (subEl) artist = (subEl.innerText || subEl.textContent || '').trim().split('\n')[0].trim();
          var linkEl = row.querySelector('a[href*="/watch?v="], a[href*="watch?v="]');
          if (linkEl && linkEl.href) url = linkEl.href;
          var imgEl = row.querySelector('img');
          if (imgEl && imgEl.src) artworkURL = imgEl.src;
        }
        // Fallback: use mediaSession metadata when tapped from player page or if row title was blank
        if ((!title || title.toLowerCase() === 'unknown song') && navigator.mediaSession && navigator.mediaSession.metadata) {
          title = navigator.mediaSession.metadata.title || title;
          artist = navigator.mediaSession.metadata.artist || artist;
          if (!artworkURL && navigator.mediaSession.metadata.artwork && navigator.mediaSession.metadata.artwork.length > 0) {
            artworkURL = navigator.mediaSession.metadata.artwork[navigator.mediaSession.metadata.artwork.length - 1].src || '';
          }
        }

        e.preventDefault();
        e.stopPropagation();
        e.stopImmediatePropagation();

        try {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.downloadsBridge) {
            window.webkit.messageHandlers.downloadsBridge.postMessage({
              type: 'openSongMenu',
              title: title || 'Unknown Song',
              artist: artist || 'Unknown Artist',
              url: url || 'https://music.youtube.com/',
              artworkURL: artworkURL
            });
          }
        } catch (_) {}
      }, true);

      window.__ytmSetPlayerPanelOpen = function (open) {
        if (open) {
          document.documentElement.setAttribute('data-ytm-panel-open', '1');
        } else {
          document.documentElement.removeAttribute('data-ytm-panel-open');
        }
        try {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.downloadsBridge) {
            window.webkit.messageHandlers.downloadsBridge.postMessage({
              type: 'playerPanelState',
              isOpen: !!open
            });
          }
        } catch (_) {}
      };

      window.__ytmClosePlayerPage = function () {
        document.documentElement.removeAttribute('data-ytm-panel-open');
        var closeBtn = document.querySelector(
          'ytmusic-player-page tp-yt-paper-icon-button[aria-label*="Close" i], ' +
          'ytmusic-player-page tp-yt-paper-icon-button[aria-label*="Collapse" i], ' +
          'ytmusic-player-page .collapse-button, ' +
          'ytmusic-player-bar .toggle-player-page-button, ' +
          'ytmusic-app-layout #player-page-close-button'
        );
        if (closeBtn && typeof closeBtn.click === 'function') {
          closeBtn.click();
        }
        var playerPage = document.querySelector('ytmusic-player-page');
        if (playerPage) {
          playerPage.removeAttribute('player-page-open_');
          playerPage.removeAttribute('is-player-page-open');
        }
        if (window.location.pathname.indexOf('/watch') === 0 && window.history.length > 1) {
          window.history.back();
        }
        lastPlayerOpen = false;
        try {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.downloadsBridge) {
            window.webkit.messageHandlers.downloadsBridge.postMessage({
              type: 'playerPageState',
              isOpen: false
            });
            window.webkit.messageHandlers.downloadsBridge.postMessage({
              type: 'playerPanelState',
              isOpen: false
            });
          }
        } catch (_) {}
        return true;
      };

      // Tapping on the song area above the floating glass panel closes the floating panel
      document.addEventListener('click', function (e) {
        if (document.documentElement.getAttribute('data-ytm-panel-open') !== '1') return;
        var target = e.target;
        if (!target || !target.closest) return;
        if (target.closest('#side-panel') || target.closest('.side-panel')) return;
        window.__ytmSetPlayerPanelOpen(false);
      }, true);

      // Top-to-bottom swipe gesture: first closes floating panel, otherwise minimizes Now Playing
      var touchStartY = null;
      var touchStartX = null;
      document.addEventListener('touchstart', function (e) {
        if (!e.touches || e.touches.length !== 1) return;
        touchStartY = e.touches[0].clientY;
        touchStartX = e.touches[0].clientX;
      }, { passive: true });
      document.addEventListener('touchend', function (e) {
        if (touchStartY === null || !e.changedTouches || e.changedTouches.length !== 1) return;
        var dy = e.changedTouches[0].clientY - touchStartY;
        var dx = Math.abs(e.changedTouches[0].clientX - touchStartX);
        touchStartY = null;
        touchStartX = null;
        if (dy > 65 && dy > dx * 1.2) {
          if (document.documentElement.getAttribute('data-ytm-panel-open') === '1') {
            window.__ytmSetPlayerPanelOpen(false);
          } else if (lastPlayerOpen === true) {
            window.__ytmClosePlayerPage();
          }
        }
      }, { passive: true });

      window.__ytmSelectPlayerTab = function (tabKey) {
        var wanted = {
          upNext: 'up next',
          lyrics: 'lyrics',
          comments: 'comments',
          related: 'related'
        }[tabKey] || '';
        var idxMap = { upNext: 0, lyrics: 1, comments: 2, related: 3 };
        var idx = (tabKey in idxMap) ? idxMap[tabKey] : 0;
        var tabs = document.querySelectorAll('ytmusic-player-page tp-yt-paper-tab, #side-panel tp-yt-paper-tab');
        if (tabs && tabs.length > 0) {
          var clicked = false;
          for (var i = 0; i < tabs.length; i++) {
            var txt = (tabs[i].textContent || '').trim().toLowerCase();
            if (wanted && txt.indexOf(wanted) !== -1) {
              tabs[i].click();
              clicked = true;
              break;
            }
          }
          if (!clicked && tabs[idx]) {
            tabs[idx].click();
          }
        }
        setTimeout(function () {
          window.__ytmEmitPanelContent(tabKey);
        }, 400);
        setTimeout(function () {
          window.__ytmEmitPanelContent(tabKey);
        }, 950);
        return true;
      };

      window.__ytmEmitPanelContent = function (tabKey) {
        var items = [];
        var text = '';
        var sideRoot = document.querySelector('ytmusic-player-page #side-panel') ||
          document.querySelector('#side-panel') ||
          document.querySelector('ytmusic-player-page');

        if (tabKey === 'upNext') {
          var qScope = sideRoot || document;
          var qItems = qScope.querySelectorAll('ytmusic-player-queue-item');
          for (var i = 0; i < Math.min(qItems.length, 40); i++) {
            var el = qItems[i];
            var t = el.querySelector('.song-title, .title');
            var b = el.querySelector('.byline');
            var d = el.querySelector('.duration');
            items.push({
              index: i,
              title: t ? (t.textContent || '').trim() : '',
              subtitle: b ? (b.textContent || '').trim() : '',
              duration: d ? (d.textContent || '').trim() : ''
            });
          }
        } else if (tabKey === 'lyrics') {
          // Scope strictly to the Lyrics shelf inside #side-panel / player page
          // (never fall back to page-wide ytmusic-section-list-renderer).
          var lyr = null;
          if (sideRoot) {
            lyr = sideRoot.querySelector('ytmusic-description-shelf-renderer yt-formatted-string.description') ||
              sideRoot.querySelector('ytmusic-description-shelf-renderer .description') ||
              sideRoot.querySelector('.non-expandable.description') ||
              sideRoot.querySelector('ytmusic-tab-renderer[page-type*="LYRICS"] .description');
          }
          if (!lyr) {
            lyr = document.querySelector('ytmusic-description-shelf-renderer yt-formatted-string.description') ||
              document.querySelector('ytmusic-description-shelf-renderer .description');
          }
          text = lyr ? (lyr.innerText || lyr.textContent || '').trim() : '';
        } else if (tabKey === 'comments') {
          var cScope = sideRoot || document;
          var cEls = cScope.querySelectorAll('ytd-comment-renderer, ytmusic-comment-renderer, ytd-comment-thread-renderer');
          for (var c = 0; c < Math.min(cEls.length, 25); c++) {
            var author = cEls[c].querySelector('#author-text, .author-text');
            var body = cEls[c].querySelector('#content-text, .comment-text');
            items.push({
              index: c,
              title: body ? (body.textContent || '').trim() : '',
              subtitle: author ? (author.textContent || '').trim() : '',
              duration: ''
            });
          }
        } else if (sideRoot) {
          var rEls = sideRoot.querySelectorAll('ytmusic-responsive-list-item-renderer, ytmusic-two-row-item-renderer');
          for (var r = 0; r < Math.min(rEls.length, 25); r++) {
            var rt = rEls[r].querySelector('.title');
            var rs = rEls[r].querySelector('.secondary-flex-columns, .subtitle');
            items.push({
              index: r,
              title: rt ? (rt.textContent || '').trim() : '',
              subtitle: rs ? (rs.textContent || '').trim().split('\n')[0].trim() : '',
              duration: ''
            });
          }
        }
        try {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.downloadsBridge) {
            window.webkit.messageHandlers.downloadsBridge.postMessage({
              type: 'panelContent',
              tab: tabKey,
              items: items,
              text: text
            });
          }
        } catch (_) {}
      };

      window.__ytmClickQueueItem = function (idx) {
        var qItems = document.querySelectorAll('ytmusic-player-queue-item');
        if (qItems[idx]) {
          var playBtn = qItems[idx].querySelector('ytmusic-play-button-renderer, .left-items, .song-title');
          if (playBtn && typeof playBtn.click === 'function') playBtn.click();
          else qItems[idx].click();
        }
      };

      window.__ytmToggleShuffle = function () {
        var btn = document.querySelector('ytmusic-player-bar .shuffle, button[aria-label*="Shuffle" i], tp-yt-paper-icon-button[aria-label*="Shuffle" i]');
        if (btn && typeof btn.click === 'function') btn.click();
      };

      window.__ytmToggleRepeat = function () {
        var btn = document.querySelector('ytmusic-player-bar .repeat, button[aria-label*="Repeat" i], tp-yt-paper-icon-button[aria-label*="Repeat" i]');
        if (btn && typeof btn.click === 'function') btn.click();
      };

      var lastPlayerOpen = null;
      function emitPlayerPageState() {
        var playerPage = document.querySelector('ytmusic-player-page');
        var isOpen = !!(playerPage && (
          playerPage.hasAttribute('player-page-open_') ||
          playerPage.hasAttribute('is-player-page-open') ||
          window.location.pathname.indexOf('/watch') === 0
        ));
        if (isOpen !== lastPlayerOpen) {
          lastPlayerOpen = isOpen;
          try {
            if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.downloadsBridge) {
              window.webkit.messageHandlers.downloadsBridge.postMessage({
                type: 'playerPageState',
                isOpen: isOpen
              });
            }
          } catch (_) {}
        }
      }

      setInterval(emitPlayerPageState, 350);

      if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', startObserver, { once: true });
      } else {
        startObserver();
      }
    })();
    """#
}
