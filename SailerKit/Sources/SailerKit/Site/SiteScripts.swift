import Foundation

/// The JavaScript that Sailer runs in the site's own pages: to read them, to sign
/// in and to hide what the app has its own version of. The same as in the
/// Android app, whose `sailerBridge` object `bridge` stands in for.
public enum SiteScripts {
    /// The name of the app's message handler.
    public static let handler = "sailer"

    /// Before anything else in the page: what the others post their results to.
    public static let bridge = "window.sailerBridge = { postMessage: function(text) { window.webkit.messageHandlers.\(handler).postMessage(text); } };"

    /// Keeps the site from taking Sailer for its own app. Its pages do as soon as
    /// there's any message handler (`window.webkit.messageHandlers`, which can't be
    /// hidden): they make a `UcursosMobile` that posts to handlers Sailer doesn't
    /// have, and the error stops the rest of the page's start, the form to sign in
    /// included. Without that object they behave as in a browser.
    public static let notTheirApp = #"""
        try {
            Object.defineProperty(window, 'UcursosMobile', { configurable: true, get: function() {}, set: function() {} });
        } catch (e) {}
        """#

    /// Reads `#menu` and posts it as JSON, for `SiteMenu`. Icon-font glyphs (a
    /// `::before` with the site's Font Awesome) are drawn onto a canvas by the
    /// page, which already has that font.
    public static let readMenu = #"""
        (function() {
            var menu = document.getElementById('menu');
            if (!menu || !window.sailerBridge) return;
            var jobs = [];
            // Not String.trim(): the site overrides it with one that keeps trailing spaces.
            function text(el) { return el ? el.textContent.replace(/\s+/g, ' ').replace(/^ | $/g, '') : ''; }
            function glyphOf(el) {
                var els = el ? [el].concat([].slice.call(el.querySelectorAll('*'))) : [];
                for (var i = 0; i < els.length; i++) {
                    var s = getComputedStyle(els[i], '::before');
                    var c = (s.content || '').replace(/^["']|["']$/g, '');
                    if (c && c !== 'none' && c !== 'normal') return { c: c, font: s.fontStyle + ' ' + s.fontWeight + ' 96px ' + s.fontFamily };
                }
                return null;
            }
            function render(g) {
                return document.fonts.load(g.font, g.c).catch(function() {}).then(function() {
                    var cv = document.createElement('canvas');
                    cv.width = cv.height = 128;
                    var ctx = cv.getContext('2d');
                    ctx.font = g.font;
                    ctx.fillStyle = '#fff';
                    var m = ctx.measureText(g.c);
                    ctx.fillText(g.c,
                        64 - (m.actualBoundingBoxRight - m.actualBoundingBoxLeft) / 2,
                        64 + (m.actualBoundingBoxAscent - m.actualBoundingBoxDescent) / 2);
                    return cv.toDataURL('image/png');
                });
            }
            function row(kind, label, href, glyphEl, img, extra) {
                var r = { kind: kind, label: label, href: href || null, icon: img ? img.src : null, glyph: false };
                for (var k in extra) r[k] = extra[k];
                var g = !r.icon && glyphOf(glyphEl);
                if (g) jobs.push(render(g).then(function(d) { r.icon = d; r.glyph = true; }));
                return r;
            }
            // Without the bubble some have inside.
            function name(el) {
                if (!el) return '';
                var copy = el.cloneNode(true);
                [].forEach.call(copy.querySelectorAll('.nuevo'), function(n) { n.remove(); });
                return text(copy);
            }
            // An <li>'s link, its bubble (a link of its own, or a span) and the lists hanging from it.
            function item(li) {
                var a = li.querySelector(':scope > a:not(.nuevo)');
                if (!a) return null;
                var h = a.querySelector('h1');
                // A favorite of a section that's gone links to "?source=favs", that is, to any page it's on.
                var dead = /^\?/.test(a.getAttribute('href') || '');
                var news = li.querySelector(':scope > ul.nuevos');
                return row('link', text(h && h.querySelector('span:not(.nuevo)')) || name(h) || name(a), dead ? null : a.href, null, h && h.querySelector('img'), {
                    sub: text(a.querySelector('h2')),
                    sel: li.classList.contains('sel'),
                    badge: text(li.querySelector(':scope > .nuevo') || a.querySelector('.nuevo')),
                    open: !!news && news.classList.contains('active'),
                    news: [].map.call(news ? news.querySelectorAll(':scope > li > a') : [], function(n) {
                        // Either "Foro (6)" or "Foro <span>6</span>".
                        var count = text(n.querySelector('.nuevo')), label = name(n);
                        var both = !count && /^(.*\S) ?\((\+?\d+)\)$/.exec(label);
                        return row('link', both ? both[1] : label, n.href, null, null, { badge: both ? both[2] : count });
                    }),
                    groups: items(li.querySelectorAll(':scope > .grupos > ul > li'))
                });
            }
            function items(lis) { return [].map.call(lis, item).filter(Boolean); }
            var out = { user: null, actions: [], sections: [], doodle: null };
            var dd = document.getElementById('doodle');
            var drawing = dd && /url\(["']?([^"')]+)/.exec(getComputedStyle(dd).backgroundImage);
            if (drawing) out.doodle = { image: drawing[1], title: dd.title, href: dd.href || null };
            var p = menu.querySelector('#widget_perfil a');
            if (p) {
                var av = p.querySelector('img');
                out.user = { name: text(p), href: p.href, avatar: av ? av.src : null };
            }
            [['li.contact a', 'link'], ['li.logout a', 'logout']].forEach(function(s) {
                var a = menu.querySelector(s[0]);
                if (a) out.actions.push(row(s[1], text(a), a.href, a));
            });
            // A list's div can hold several <h1>/<ul> pairs (#cursos has one per
            // semester, e.g. Verano 2026 then Primavera 2026): each <h1> starts a section.
            [].forEach.call(menu.querySelectorAll('#modulos > div'), function(d) {
                var section = null;
                [].forEach.call(d.children, function(c) {
                    if (c.tagName === 'H1') {
                        section = { id: d.id, title: name(c), rows: [] };
                        out.sections.push(section);
                    } else if (c.tagName === 'UL') {
                        if (!section) out.sections.push(section = { id: d.id, title: '', rows: [] });
                        section.rows = section.rows.concat(items(c.querySelectorAll(':scope > li')));
                    }
                });
            });
            out.sections = out.sections.filter(function(s) { return s.rows.length; });
            Promise.all(jobs).then(function() { sailerBridge.postMessage(JSON.stringify(out)); });
        })();
        """#

    /// What `refreshMenu` posts instead of a menu when it can't get one.
    public static let refreshFailed = "menu:failed"
    public static let refreshLoggedOut = "menu:loggedOut"

    /// Puts the menu and doodle of a freshly fetched page in the current one, then
    /// reads them as usual, without loading it all again.
    public static let refreshMenu = #"""
        fetch('/', { credentials: 'same-origin', cache: 'no-store', signal: AbortSignal.timeout(15000) }).then(function(r) {
            if (!r.ok) throw new Error(r.status);
            var charset = /charset=([^;]+)/i.exec(r.headers.get('content-type') || '');
            return r.arrayBuffer().then(function(b) {
                return new TextDecoder(charset ? charset[1].trim() : document.characterSet).decode(b);
            });
        }).then(function(html) {
            var fresh = new DOMParser().parseFromString(html, 'text/html');
            if (!fresh.querySelector('#menu li.logout')) {
                sailerBridge.postMessage('\#(refreshLoggedOut)');
                return;
            }
            ['menu', 'doodle'].forEach(function(id) {
                var old = document.getElementById(id), now = fresh.getElementById(id);
                if (now) now = document.adoptNode(now);
                if (old && now) old.replaceWith(now);
                else if (now) document.body.appendChild(now);
                else if (old) old.remove();
            });
            \#(readMenu)
        }).catch(function() { sailerBridge.postMessage('\#(refreshFailed)'); });
        """#

    /// Folds or unfolds a list's news on the site too, as its bubbles do, and reads the menu again.
    public static func toggleNews(_ id: String) -> String { "if (window.kernel) { kernel.badgeToggle(\(JSON.write(id))); \(readMenu) }" }

    /// Posts where the page is, for `SitePlace`.
    public static let readPlace = #"""
        (function() {
            if (!window.sailerBridge) return;
            function text(el) { return el ? el.textContent.replace(/\s+/g, ' ').replace(/^ | $/g, '') : ''; }
            var head = document.querySelector('#navigation-wrapper > .curso h1'), title = '';
            if (head) {
                head = head.cloneNode(true);
                [].forEach.call(head.querySelectorAll('ul, a.menu_curso'), function(e) { e.remove(); });
                title = text(head);
            }
            sailerBridge.postMessage(JSON.stringify({ place: {
                title: title || document.title.split(' :: ')[0],
                sections: [].map.call(document.querySelectorAll('ul.modulos > li > a'), function(a) {
                    var img = a.querySelector('img');
                    return { label: text(a), url: a.href, icon: img ? img.src : '', sel: a.parentNode.classList.contains('sel') };
                }),
                actions: [].map.call(document.querySelectorAll('#menu_curso a'), function(a) { return { label: text(a), url: a.href }; })
            } }));
        })();
        """#

    /// Gives the site a socket that does nothing for its count of who's online, and
    /// real ones for the rest (comments refresh with one). Blocking only the
    /// requests would have it retrying for as long as the page is open.
    public static let noPresence = #"""
        (function() {
            var io;
            try {
                Object.defineProperty(window, 'io', { configurable: true, get: function() { return io; }, set: function(value) {
                    io = value;
                    if (!value || !value.connect) return;
                    var connect = value.connect;
                    value.connect = function(url) {
                        if (String(url).indexOf('\#(Trackers.presence)') !== 0) return connect.apply(this, arguments);
                        var nothing = function() {};
                        return { on: nothing, emit: nothing, disconnect: nothing };
                    };
                } });
            } catch (e) {}
        })();
        """#

    /// The app has its own version of the site's top bar, side menu, footer, and
    /// the course's heading and sections.
    public static let hideChrome = #"""
        (function() {
            if (document.getElementById('sailer-style')) return;
            var s = document.createElement('style');
            s.id = 'sailer-style';
            s.textContent = '#header, #toggler, #menu, #footer, #doodle, #navigation::after, #navigation-wrapper > .curso, ul.modulos, #navbar, h1.modulo { display: none !important; }' +
                ' #navigation-wrapper > :first-child { margin-top: 0 !important; }';
            (document.head || document.documentElement).appendChild(s);
        })();
        """#

    /// The page as it is by now, for a bug report, without what's typed in a password field.
    public static let source = #"""
        (function() {
            var page = document.documentElement.cloneNode(true);
            page.querySelectorAll('input[type=password]').forEach(function(i) { i.removeAttribute('value'); });
            return page.outerHTML;
        })();
        """#

    /// Whether the page offers a way to log in and none to log out. An expired
    /// session doesn't always redirect to /login: the site's root just shows the
    /// public frontpage.
    public static let isLoggedOut = #"""
        (function() {
            var els = document.querySelectorAll('a[href], form[action]');
            var hasLogin = false, hasLogout = false;
            for (var i = 0; i < els.length; i++) {
                var t = (els[i].getAttribute('href') || els[i].getAttribute('action') || '').toLowerCase();
                if (t.indexOf('logout') >= 0 || t.indexOf('/salir') >= 0) hasLogout = true;
                // The logged-out frontpage's "Entrar con Cuenta Uchile"
                // button is a form posting to /b/auth/api.
                else if (t.indexOf('/login') >= 0 || t.indexOf('/auth/api') >= 0) hasLogin = true;
            }
            if (hasLogout) return false;
            return hasLogin || document.querySelector('input[type=password]') !== null;
        })();
        """#

    // --- Signing in ---

    public static let hasPasswordField = "(function() { return document.querySelector('input[type=password]') !== null; })();"

    /// Accepts the conditions of the page before the one with the password.
    public static let acceptAndContinue = #"""
        (function() {
            var checkboxes = document.querySelectorAll('input[type=checkbox]');
            for (var i = 0; i < checkboxes.length; i++) {
                if (!checkboxes[i].checked) checkboxes[i].click();
            }
            var btn = document.querySelector('button[type=submit], input[type=submit]');
            if (!btn) return false;
            btn.click();
            return true;
        })();
        """#

    public static func fillAndSubmit(_ username: String, _ password: String) -> String {
        #"""
        (function() {
            function setValue(el, value) {
                var proto = Object.getPrototypeOf(el);
                var setter = Object.getOwnPropertyDescriptor(proto, 'value');
                if (setter && setter.set) { setter.set.call(el, value); } else { el.value = value; }
                el.dispatchEvent(new Event('input', { bubbles: true }));
                el.dispatchEvent(new Event('change', { bubbles: true }));
            }
            var passwordField = document.querySelector('input[type=password]');
            if (!passwordField) return false;
            var form = passwordField.closest('form');
            if (!form) return false;
            var userField = form.querySelector(
                'input[type=email], input[name*=user i], input[name*=mail i], ' +
                'input[name*=login i], input[type=text]'
            );
            if (!userField) return false;
            setValue(userField, \#(JSON.write(username)));
            setValue(passwordField, \#(JSON.write(password)));
            // Gone if the site answers with the form again.
            window.sailerSubmitted = true;
            var submitBtn = form.querySelector('button[type=submit], input[type=submit]');
            if (submitBtn) { submitBtn.click(); }
            else if (form.requestSubmit) { form.requestSubmit(); }
            else { form.submit(); }
            return true;
        })();
        """#
    }

    /// How the sign-in goes after `fillAndSubmit`: `gone` (no form left: it worked),
    /// `check` (held until Cloudflare's bot check passes, which may want a tap),
    /// `blocked` (the check failed) or `sent`. The names are the university's page's own.
    public static let signInState = #"""
        (function() {
            if (!document.querySelector('input[type=password]')) return 'gone';
            if (!window.sailerSubmitted || typeof turnstileToken === 'undefined' || turnstileToken) return 'sent';
            return window.turnstilePendingSubmit ? 'check' : 'blocked';
        })();
        """#

    // --- The site's preferences ---

    /// `kernel` has the site's current settings; the third is whether it offers to
    /// make the language it was just switched to the account's default.
    public static let preferences = "(window.kernel ? kernel.lang + '|' + kernel.theme + '|' + (document.querySelector('#maviso a[href*=\"lang=!\"]') ? 1 : 0) : '')"

    /// From inside the page: the language switch is only honoured with a Referer, which this sends.
    public static func go(to url: String) -> String { "location.href = \(JSON.write(url));" }

    // --- Taking attendance ---

    /// The students present so far, in the page's order, and whether the server
    /// already has each of them. Null until the page has registered its API endpoint.
    public static let scannedStudents = #"""
        (function() {
            if (!window.attendance || !attendance.api) return null;
            var students = [];
            document.querySelectorAll('ul.integrantes > li').forEach(function(li) {
                if (getComputedStyle(li).display == 'none') return;
                var id = (li.className.match(/username-(\w+)/) || [])[1];
                if (!id) return;
                var img = li.querySelector('img');
                var h1 = li.querySelector('h1');
                students.push({ id: id, name: h1 ? h1.textContent.trim() : '', photo: img ? img.src : '',
                    sent: li.classList.contains('enviado') });
            });
            return JSON.stringify({ students: students });
        })();
        """#

    public static let pendingScans = #"""
        (function() {
            try { return (JSON.parse(localStorage.getItem(attendance.store)) || []).length; } catch (e) { return 0; }
        })();
        """#

    /// Hands a code to the page like its own scanner does, minus the page's own feedback.
    public static func check(_ code: String) -> String {
        #"""
        (function(id) {
            if (!window.attendance || !attendance.api) return null;
            var u = $('.username-' + id + ', .rut-' + id);
            if (!u.length) return JSON.stringify({ status: 'unknown' });
            var status = u.is(':visible') ? 'again' : 'new';
            var name = u.find('h1').text().trim();
            var ok = attendance.ok, wrong = attendance.wrong;
            attendance.ok = attendance.wrong = function() {};
            try { attendance.check(id); } finally { attendance.ok = ok; attendance.wrong = wrong; }
            return JSON.stringify({ status: status, name: name });
        })(\#(JSON.write(code)));
        """#
    }
}
