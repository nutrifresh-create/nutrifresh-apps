/* ==========================================================================
   NUTRIFRESH MOTION & ACTION FEEDBACK ENGINE (v163.5)
   Zero-flash fill:both WAAPI, Glide GPU clip-path Card<->Page for Hero Cards,
   App-Launch Uniform Scale for Button->Page/Menu, instant offsetLeft Dock Pill.
   ========================================================================== */
(function () {
    "use strict";
    if (window.nfMotion && window.nfMotion.__version === "v163.5") return;

    const STORAGE_KEY_REDUCED = "nutri_reduced_motion";
    const SUPPORTS_SIBLING_INDEX = !!(
        window.CSS &&
        typeof window.CSS.supports === "function" &&
        window.CSS.supports("animation-delay: calc(sibling-index() * 0.1s)")
    );

    // ----------------------------------------------------------------------
    // RELIABLE ASYNC MODULE READY HELPER (NEVER MISSES <script type="module">)
    // ----------------------------------------------------------------------
    function whenReady(getterFn, callback, maxWaitMs = 20000) {
        const started = Date.now();
        function check() {
            try {
                const val = getterFn();
                if (val) {
                    callback(val);
                    return;
                }
            } catch (_) {}
            if (Date.now() - started < maxWaitMs) {
                setTimeout(check, 60);
            }
        }
        check();
    }

    // ----------------------------------------------------------------------
    // 08. REDUCED MOTION (OS PREFERENCE + IN-APP "KURANGI GERAKAN" TOGGLE)
    // ----------------------------------------------------------------------
    const osReducedMq = window.matchMedia
        ? window.matchMedia("(prefers-reduced-motion: reduce)")
        : null;

    function getStoredReducedPref() {
        try {
            const v = localStorage.getItem(STORAGE_KEY_REDUCED);
            if (v === "1") return true;
            if (v === "0") return false;
        } catch (_) {}
        return null;
    }

    function isReducedMotion() {
        const stored = getStoredReducedPref();
        if (stored !== null) return stored;
        return !!(osReducedMq && osReducedMq.matches);
    }

    function syncReducedMotionUI() {
        const active = isReducedMotion();
        document.documentElement.setAttribute("data-reduced-motion", active ? "1" : "0");
        document.querySelectorAll("[data-reduced-motion-switch]").forEach((btn) => {
            btn.setAttribute("aria-checked", active ? "true" : "false");
            btn.classList.toggle("is-on", active);
        });
        document.querySelectorAll("[data-reduced-motion-label]").forEach((el) => {
            el.textContent = active ? "Aktif (Hemat gerakan — fade ringan)" : "Nonaktif (Animasi penuh halus)";
        });
    }

    function setReducedMotion(enabled) {
        try {
            localStorage.setItem(STORAGE_KEY_REDUCED, enabled ? "1" : "0");
        } catch (_) {}
        syncReducedMotionUI();
        showStatusPill(
            enabled ? "Kurangi Gerakan aktif — transisi jadi fade ringan" : "Animasi penuh halus aktif",
            "success",
            1900
        );
    }

    function toggleReducedMotion() {
        setReducedMotion(!isReducedMotion());
    }

    window.getNutriReducedMotion = isReducedMotion;
    window.setNutriReducedMotion = setReducedMotion;
    window.toggleNutriReducedMotion = toggleReducedMotion;

    if (osReducedMq && typeof osReducedMq.addEventListener === "function") {
        osReducedMq.addEventListener("change", syncReducedMotionUI);
    }
    window.addEventListener("storage", (ev) => {
        if (ev && ev.key === STORAGE_KEY_REDUCED) syncReducedMotionUI();
    });
    syncReducedMotionUI();

    // ----------------------------------------------------------------------
    // POINTER & LAST-CLICKED BUTTON TRACKER (FOR SHARED ELEMENT & MORPH)
    // ----------------------------------------------------------------------
    let lastTriggerEl = null;
    let lastTriggerRect = null;
    let lastTriggerAt = 0;
    let lastClickedBtn = null;
    let lastClickedBtnAt = 0;

    function parseCssColorToRgba(str) {
        if (!str || typeof str !== "string") return null;
        const s = str.trim();
        let m = s.match(/^rgba?\(\s*([\d.]+)\s*[,\s]\s*([\d.]+)\s*[,\s]\s*([\d.]+)(?:\s*[,/]\s*([\d.]+%?))?\s*\)$/i);
        if (m) {
            let a = 1;
            if (m[4] !== undefined) a = m[4].endsWith("%") ? (parseFloat(m[4]) / 100) : parseFloat(m[4]);
            return { r: Math.round(Number(m[1])), g: Math.round(Number(m[2])), b: Math.round(Number(m[3])), a: Number.isFinite(a) ? Math.max(0, Math.min(1, a)) : 1 };
        }
        m = s.match(/^color\(\s*srgb\s+([\d.]+)\s+([\d.]+)\s+([\d.]+)(?:\s*\/\s*([\d.]+%?))?\s*\)$/i);
        if (m) {
            let a = 1;
            if (m[4] !== undefined) a = m[4].endsWith("%") ? (parseFloat(m[4]) / 100) : parseFloat(m[4]);
            return { r: Math.round(Number(m[1]) * 255), g: Math.round(Number(m[2]) * 255), b: Math.round(Number(m[3]) * 255), a: Number.isFinite(a) ? Math.max(0, Math.min(1, a)) : 1 };
        }
        m = s.match(/^#([0-9a-f]{3}|[0-9a-f]{6})$/i);
        if (m) {
            let h = m[1];
            if (h.length === 3) h = h[0] + h[0] + h[1] + h[1] + h[2] + h[2];
            return { r: parseInt(h.slice(0, 2), 16), g: parseInt(h.slice(2, 4), 16), b: parseInt(h.slice(4, 6), 16), a: 1 };
        }
        return null;
    }

    function rgbaToStr(c, overrideAlpha) {
        if (!c) return "";
        const a = overrideAlpha !== undefined ? Math.max(0, Math.min(1, overrideAlpha)) : c.a;
        return `rgba(${c.r}, ${c.g}, ${c.b}, ${Number(a.toFixed(3))})`;
    }

    function sampleTriggerVisual(el, rect) {
        let rad = 20;
        let bg = "";
        let fg = "";
        let borderColor = "rgba(0, 0, 0, 0)";
        let borderWidth = "1.5px";
        let shadow = "0 0 0 rgba(15, 23, 42, 0)";
        let moodAccent = "";
        let iconHtml = "";
        let iconSize = 18;
        const isDark = document.documentElement.getAttribute("data-theme") === "dark";
        const isFloatingAccent = !!(
            el && (
                el.id === "mobNav-cart" ||
                el.classList.contains("nf-alan-side-cart") ||
                el.classList.contains("bg-nutri-green")
            )
        );
        try {
            const cs = window.getComputedStyle(el);
            const br = parseFloat(cs.borderRadius);
            if (Number.isFinite(br) && br >= 0) {
                rad = Math.min(br, Math.min(rect.width, rect.height) / 2);
            }
            const rawBg = cs.backgroundColor || "";
            if (rawBg && rawBg !== "transparent" && rawBg !== "rgba(0, 0, 0, 0)") {
                const parsedBg = parseCssColorToRgba(rawBg);
                bg = parsedBg ? rgbaToStr(parsedBg) : rawBg;
            }
            fg = cs.color || (isDark ? "#f8fafc" : "#181d27");
            const bw = parseFloat(cs.borderTopWidth);
            if (Number.isFinite(bw) && bw > 0) {
                borderWidth = `${Math.min(2.5, bw)}px`;
                const parsedBc = parseCssColorToRgba(cs.borderTopColor || "");
                if (parsedBc) borderColor = rgbaToStr(parsedBc);
            }
            if (cs.boxShadow && cs.boxShadow !== "none") {
                shadow = cs.boxShadow;
            }
            moodAccent = (cs.getPropertyValue("--nf-mood-accent") || window.getComputedStyle(document.documentElement).getPropertyValue("--nf-mood-accent") || "").trim();
        } catch (_) {}
        try {
            const ico = el.querySelector("i");
            if (ico && rect.width <= 180 && rect.height <= 90) {
                iconHtml = ico.outerHTML;
                const ics = window.getComputedStyle(ico);
                if (ics.color) fg = ics.color;
                const fs = parseFloat(ics.fontSize);
                if (Number.isFinite(fs) && fs >= 12 && fs <= 32) iconSize = Math.round(fs);
            }
        } catch (_) {}
        if (isFloatingAccent) {
            if (!bg) {
                const ma = parseCssColorToRgba(moodAccent) || { r: 63, g: 122, b: 32, a: 1 };
                bg = rgbaToStr(ma, 0.78);
            }
            fg = "#ffffff";
            if (iconSize < 20) iconSize = 22;
        } else if (!bg) {
            bg = isDark ? "rgba(30, 41, 59, 0.82)" : "rgba(255, 255, 255, 0.88)";
        }
        return { radius: Math.round(rad), bg, fg, borderColor, borderWidth, shadow, moodAccent, iconHtml, iconSize, isFloatingAccent };
    }

    let lastRingEl = null;
    let lastRingAt = 0;

    function spawnTapRing(trigger) {
        if (!trigger || isReducedMotion() || typeof document === "undefined" || !document.body) return;
        if (trigger.disabled) return;
        if (trigger.matches && trigger.matches("input, textarea, select, [data-no-tap-ring]")) return;
        if (trigger.closest && trigger.closest(".nf-slide-track, [data-nf-seg]")) return;
        const now = Date.now();
        if (trigger === lastRingEl && (now - lastRingAt) < 160) return;
        lastRingEl = trigger;
        lastRingAt = now;
        try {
            const r = trigger.getBoundingClientRect();
            if (!r || r.width < 16 || r.height < 16 || r.width > window.innerWidth * 0.95) return;
            const cs = window.getComputedStyle(trigger);
            const rawBr = parseFloat(cs.borderRadius);
            const br = Number.isFinite(rawBr) && rawBr >= 0 ? Math.min(rawBr, Math.min(r.width, r.height) / 2) : 16;
            const isCard = trigger.classList.contains("modern-prod-card") || !!trigger.closest("#posProductGrid, #posProductList");
            const isAccent = !isCard && (
                trigger.id === "mobNav-cart" ||
                trigger.classList.contains("nf-alan-side-cart") ||
                trigger.classList.contains("bg-nutri-green") ||
                trigger.classList.contains("bg-emerald-600") ||
                trigger.classList.contains("bg-blue-600") ||
                /rgb\(\s*(?:4|5|6|7|8|21|22|34|37|63|79)\s*,/.test(cs.backgroundColor || "")
            );
            const ring = document.createElement("span");
            ring.className = "nf-btn-pulse-ring " + (isCard ? "is-card" : (isAccent ? "is-accent" : "is-neutral"));
            ring.setAttribute("aria-hidden", "true");
            ring.style.width = `${Math.round(r.width)}px`;
            ring.style.height = `${Math.round(r.height)}px`;
            ring.style.borderRadius = `${Math.round(br)}px`;
            const tx = Math.round(r.left);
            const ty = Math.round(r.top);
            ring.style.transform = `translate3d(${tx}px, ${ty}px, 0) scale(0.95)`;
            document.body.appendChild(ring);
            if (typeof ring.animate === "function") {
                const endScale = isCard ? 1.035 : (r.width <= 76 ? 1.32 : 1.12);
                const anim = ring.animate(
                    [
                        { transform: `translate3d(${tx}px, ${ty}px, 0) scale(0.94)`, opacity: isCard ? 0.85 : 0.78 },
                        { transform: `translate3d(${tx}px, ${ty}px, 0) scale(${endScale})`, opacity: 0 }
                    ],
                    { duration: isCard ? 260 : 320, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "forwards" }
                );
                anim.finished.then(() => ring.remove()).catch(() => ring.remove());
            } else {
                setTimeout(() => ring.remove(), 320);
            }
        } catch (_) {}
    }

    function captureTrigger(target, fromPointerDown = false) {
        if (!target || typeof target.closest !== "function") return;
        const trigger = target.closest(
            ".modern-prod-card, #posProductGrid > div, #posProductList > div, button, a, [role='button'], [onclick], .nf-card-trigger, .pos-set-nav-btn, .off-menu-row"
        );
        if (!trigger) return;
        if (trigger.classList && trigger.classList.contains("nf-popout-anchor-x")) return;
        const now = Date.now();
        try {
            const r = trigger.getBoundingClientRect();
            if (r && r.width > 4 && r.height > 4) {
                const vis = sampleTriggerVisual(trigger, r);
                lastTriggerEl = trigger;
                lastTriggerRect = {
                    left: r.left,
                    top: r.top,
                    width: r.width,
                    height: r.height,
                    right: r.right,
                    bottom: r.bottom,
                    radius: vis.radius,
                    bg: vis.bg,
                    fg: vis.fg,
                    borderColor: vis.borderColor,
                    borderWidth: vis.borderWidth,
                    shadow: vis.shadow,
                    moodAccent: vis.moodAccent,
                    iconHtml: vis.iconHtml,
                    iconSize: vis.iconSize,
                    isFloatingAccent: vis.isFloatingAccent
                };
                lastTriggerAt = now;
                if (fromPointerDown) {
                    spawnTapRing(trigger);
                }
            }
        } catch (_) {}

        const btn = target.closest("button, [role='button']");
        if (btn && !btn.disabled) {
            lastClickedBtn = btn;
            lastClickedBtnAt = now;
            window.__nfLastClickedBtn = btn;
            window.__nfLastClickedBtnAt = now;
        }
    }

    document.addEventListener("pointerdown", (e) => captureTrigger(e.target, true), { capture: true, passive: true });
    document.addEventListener("click", (e) => {
        captureTrigger(e.target, false);
    }, { capture: true, passive: true });

    const NAV_DOCK_EXCLUDE_SEL = [
        "#customerBottomNav",
        "#officeMobileDock",
        "#officeSidebar",
        "#staffBottomDockGrid",
        "#adminView > div:first-child nav",
        ".admin-tab",
        ".office-dock-btn",
        ".office-side-btn",
        ".nf-dock-btn",
        ".nf-cat-pill",
        ".period-pill",
        "[data-no-morph]"
    ].join(", ");

    function isNavDockButton(btn) {
        if (!btn || typeof btn.closest !== "function") return false;
        return !!btn.closest(NAV_DOCK_EXCLUDE_SEL);
    }

    function getRecentClickedBtn(maxAgeMs = 900) {
        if (lastClickedBtn && lastClickedBtn.isConnected && Date.now() - lastClickedBtnAt <= maxAgeMs) {
            if (isNavDockButton(lastClickedBtn)) return null;
            return lastClickedBtn;
        }
        return null;
    }

    // ----------------------------------------------------------------------
    // FLOATING ACTION / PRINT STATUS PILL (DYNAMIC ISLAND STYLE)
    // ----------------------------------------------------------------------
    let statusPillHideTimer = 0;

    function ensureStatusPill() {
        let pill = document.getElementById("nfActionStatusPill");
        if (!pill && document.body) {
            pill = document.createElement("div");
            pill.id = "nfActionStatusPill";
            pill.setAttribute("role", "status");
            pill.setAttribute("aria-live", "polite");
            pill.hidden = true;
            pill.innerHTML = `<span class="nf-pill-icon"></span><span class="nf-pill-text"></span>`;
            document.body.appendChild(pill);
        }
        return pill;
    }

    function showStatusPill(text, state = "loading", autoHideMs = 0) {
        const pill = ensureStatusPill();
        if (!pill) return;
        if (statusPillHideTimer) {
            clearTimeout(statusPillHideTimer);
            statusPillHideTimer = 0;
        }
        pill.classList.remove("is-hiding");
        pill.setAttribute("data-state", state);
        const iconEl = pill.querySelector(".nf-pill-icon");
        const textEl = pill.querySelector(".nf-pill-text");
        if (iconEl) {
            if (state === "loading") {
                iconEl.innerHTML = `<span class="nf-morph-ring" aria-hidden="true"></span>`;
            } else if (state === "success") {
                iconEl.innerHTML = `<i class="fa-solid fa-circle-check nf-morph-badge-icon" aria-hidden="true"></i>`;
            } else {
                iconEl.innerHTML = `<i class="fa-solid fa-circle-exclamation nf-morph-badge-icon" aria-hidden="true"></i>`;
            }
        }
        if (textEl) textEl.textContent = String(text || "");
        pill.hidden = false;

        if (autoHideMs > 0) {
            statusPillHideTimer = setTimeout(() => hideStatusPill(), autoHideMs);
        }
    }

    function hideStatusPill() {
        const pill = document.getElementById("nfActionStatusPill");
        if (!pill || pill.hidden) return;
        if (statusPillHideTimer) {
            clearTimeout(statusPillHideTimer);
            statusPillHideTimer = 0;
        }
        if (isReducedMotion()) {
            pill.hidden = true;
            pill.classList.remove("is-hiding");
            return;
        }
        pill.classList.add("is-hiding");
        statusPillHideTimer = setTimeout(() => {
            pill.hidden = true;
            pill.classList.remove("is-hiding");
        }, 250);
    }

    // ----------------------------------------------------------------------
    // 03. MORPH — VIDEO-STYLE BUTTON MORPH (IDLE -> LOADING -> SUCCESS / ERROR)
    // ----------------------------------------------------------------------
    const morphStates = new WeakMap();

    function isCompactIconButton(btn) {
        if (!btn) return false;
        const rect = btn.getBoundingClientRect();
        const txt = (btn.textContent || "").trim();
        return txt.length === 0 || (rect.width > 0 && rect.width <= 54);
    }

    function isTransparentBg(btn) {
        try {
            const cs = window.getComputedStyle(btn);
            const bg = cs.backgroundColor || "";
            const bgImg = cs.backgroundImage || "";
            const hasGradientOrImg = bgImg && bgImg !== "none";
            if (hasGradientOrImg) return false;
            return !bg || bg === "transparent" || bg === "rgba(0, 0, 0, 0)";
        } catch (_) {
            return false;
        }
    }

    function morphStart(btn, loadingText = "Memproses...", opts = {}) {
        if (!btn || !btn.isConnected) return null;
        if (btn.hasAttribute("data-no-morph") || btn.closest("[data-no-morph]")) return null;
        // Never destroy stateful buttons that contain dynamic child IDs (e.g., Dzikir cards)
        if (!opts.allowStateful && btn.querySelector && btn.querySelector("[id]")) return null;
        const prev = morphStates.get(btn);
        if (prev && prev.restoreTimer) clearTimeout(prev.restoreTimer);
        if (prev && prev.timeoutTimer) clearTimeout(prev.timeoutTimer);
        if (prev && prev.finishTimer) clearTimeout(prev.finishTimer);

        const origHtml = prev ? prev.origHtml : btn.innerHTML;
        const origDisabled = prev ? prev.origDisabled : btn.disabled;
        const compact = isCompactIconButton(btn);
        const ghost = isTransparentBg(btn);

        btn.disabled = true;
        btn.setAttribute("aria-busy", "true");
        btn.setAttribute("data-nf-morph", "loading");
        if (ghost) btn.classList.add("nf-morph-ghost");

        btn.innerHTML = compact
            ? `<span class="nf-morph-inner"><span class="nf-morph-ring" aria-hidden="true"></span></span>`
            : `<span class="nf-morph-inner"><span class="nf-morph-ring" aria-hidden="true"></span><span>${escapeHtml(loadingText)}</span></span>`;

        const token = {
            origHtml,
            origDisabled,
            compact,
            ghost,
            startedAt: Date.now(),
            done: false,
            restoreTimer: 0,
            timeoutTimer: 0,
            finishTimer: 0
        };

        const timeoutMs = Number(opts.timeoutMs) > 0 ? Number(opts.timeoutMs) : 16000;
        token.timeoutTimer = setTimeout(() => {
            if (!token.done) {
                morphFinish(btn, false, opts.timeoutText || "Tidak merespon — tekan lagi", {
                    pill: opts.pill !== false,
                    restoreMs: 2100,
                    minLoadingMs: 0
                });
            }
        }, timeoutMs);

        morphStates.set(btn, token);
        return token;
    }

    function morphFinish(btn, ok = true, statusText = "", opts = {}) {
        if (!btn || !btn.isConnected) {
            if (opts.pill && statusText) {
                showStatusPill(statusText, ok ? "success" : "error", ok ? 2100 : 3200);
            }
            return;
        }
        const st = morphStates.get(btn);
        if (!st) return;

        // Keep loading spinner visible for at least minLoadingMs (default 460ms) so fast actions don't flash invisibly!
        const minWait = typeof opts.minLoadingMs === "number" ? opts.minLoadingMs : (isReducedMotion() ? 180 : 460);
        const elapsed = Date.now() - (st.startedAt || 0);
        if (elapsed < minWait) {
            if (st.finishTimer) clearTimeout(st.finishTimer);
            st.finishTimer = setTimeout(() => {
                st.finishTimer = 0;
                morphFinish(btn, ok, statusText, { ...opts, minLoadingMs: 0 });
            }, minWait - elapsed);
            return;
        }

        st.done = true;
        if (st.timeoutTimer) { clearTimeout(st.timeoutTimer); st.timeoutTimer = 0; }
        if (st.restoreTimer) { clearTimeout(st.restoreTimer); st.restoreTimer = 0; }

        const stateName = ok ? "success" : "error";
        btn.setAttribute("aria-busy", "false");
        btn.setAttribute("data-nf-morph", stateName);
        btn.classList.remove("nf-morph-ghost");

        const iconClass = ok ? "fa-check" : "fa-xmark";
        const fallbackLbl = ok ? "Berhasil" : "Gagal, tekan lagi";
        const lbl = statusText || fallbackLbl;

        btn.innerHTML = st.compact
            ? `<span class="nf-morph-inner"><i class="fa-solid ${iconClass} nf-morph-badge-icon" aria-hidden="true"></i></span>`
            : `<span class="nf-morph-inner"><i class="fa-solid ${iconClass} nf-morph-badge-icon" aria-hidden="true"></i><span>${escapeHtml(lbl)}</span></span>`;

        if (!ok) {
            try { if (navigator.vibrate) navigator.vibrate([40, 35, 40]); } catch (_) {}
        } else {
            try { if (navigator.vibrate) navigator.vibrate(14); } catch (_) {}
        }

        const restoreMs = Number(opts.restoreMs) > 0 ? Number(opts.restoreMs) : (ok ? 1300 : 1850);
        st.restoreTimer = setTimeout(() => {
            if (btn.isConnected) {
                btn.innerHTML = st.origHtml;
                btn.disabled = !!st.origDisabled;
                btn.removeAttribute("data-nf-morph");
                btn.removeAttribute("aria-busy");
                btn.classList.remove("nf-morph-ghost");
            }
            morphStates.delete(btn);
        }, restoreMs);
    }

    async function runButtonAction(btnOrNull, asyncFn, opts = {}) {
        const btn = btnOrNull || getRecentClickedBtn(900);
        const loadingText = opts.loadingText || "Memproses...";
        const successText = opts.successText || "Berhasil";
        const errorText = opts.errorText || "Gagal, tekan lagi";
        const usePill = !!opts.pill;
        const pillDelay = typeof opts.pillDelayMs === "number" ? opts.pillDelayMs : 0;

        let pillTimer = 0;
        let pillShown = false;
        const startedAt = Date.now();

        if (btn) morphStart(btn, loadingText, opts);
        if (usePill) {
            if (pillDelay > 0) {
                pillTimer = setTimeout(() => {
                    pillShown = true;
                    showStatusPill(opts.pillLoadingText || loadingText, "loading", 0);
                }, pillDelay);
            } else {
                pillShown = true;
                showStatusPill(opts.pillLoadingText || loadingText, "loading", 0);
            }
        }

        const finalizePill = (ok, txt) => {
            if (!usePill) return;
            if (!pillShown && !opts.alwaysShowResultPill && ok) return;
            const minPill = isReducedMotion() ? 180 : 460;
            const remain = Math.max(0, minPill - (Date.now() - startedAt));
            setTimeout(() => {
                showStatusPill(txt, ok ? "success" : "error", ok ? 2000 : 3200);
            }, remain);
        };

        try {
            const res = await asyncFn();
            if (pillTimer) clearTimeout(pillTimer);
            const failed = res === false;
            if (btn) morphFinish(btn, !failed, failed ? (opts.failText || errorText) : successText, opts);
            finalizePill(!failed, failed ? (opts.pillFailText || opts.failText || errorText) : (opts.pillSuccessText || successText));
            return res;
        } catch (err) {
            if (pillTimer) clearTimeout(pillTimer);
            if (btn) morphFinish(btn, false, errorText, opts);
            finalizePill(false, opts.pillErrorText || errorText);
            throw err;
        }
    }

    function wrapObjectMethods(targetObj, specs) {
        if (!targetObj || typeof targetObj !== "object") return;
        Object.keys(specs || {}).forEach((methodName) => {
            const orig = targetObj[methodName];
            if (typeof orig !== "function" || orig.__nfMorphWrapped) return;
            const cfg = specs[methodName] || {};
            const wrapped = function (...args) {
                const btn = (cfg.btnId && document.getElementById(cfg.btnId)) || getRecentClickedBtn(900);
                if (!btn && !cfg.pill) {
                    return orig.apply(this, args);
                }
                if (typeof cfg.shouldMorph === "function" && !cfg.shouldMorph.apply(this, args)) {
                    return orig.apply(this, args);
                }
                const self = this;
                const startedAt = Date.now();
                const usePill = !!cfg.pill;
                const pillDelay = typeof cfg.pillDelayMs === "number" ? cfg.pillDelayMs : 0;
                let pillTimer = 0;
                let pillVisible = false;

                if (btn) morphStart(btn, cfg.loadingText || "Memproses...", cfg);
                if (usePill) {
                    if (pillDelay > 0) {
                        pillTimer = setTimeout(() => {
                            pillVisible = true;
                            showStatusPill(cfg.pillLoadingText || cfg.loadingText || "Memproses...", "loading", 0);
                        }, pillDelay);
                    } else {
                        pillVisible = true;
                        showStatusPill(cfg.pillLoadingText || cfg.loadingText || "Memproses...", "loading", 0);
                    }
                }

                const finishPill = (failed, txt) => {
                    if (!usePill) return;
                    if (!pillVisible && !cfg.alwaysShowResultPill && !failed) return;
                    const minPill = isReducedMotion() ? 180 : 460;
                    const remain = Math.max(0, minPill - (Date.now() - startedAt));
                    setTimeout(() => {
                        showStatusPill(txt, failed ? "error" : "success", failed ? 3200 : 2000);
                    }, remain);
                };

                let retVal;
                try {
                    retVal = orig.apply(self, args);
                } catch (syncErr) {
                    if (pillTimer) clearTimeout(pillTimer);
                    if (btn) morphFinish(btn, false, cfg.errorText || "Gagal, tekan lagi", cfg);
                    finishPill(true, cfg.pillErrorText || cfg.errorText || "Gagal — coba tekan lagi");
                    throw syncErr;
                }

                if (retVal && typeof retVal.then === "function") {
                    return retVal.then(
                        (res) => {
                            if (pillTimer) clearTimeout(pillTimer);
                            const failed = res === false;
                            if (btn) {
                                morphFinish(
                                    btn,
                                    !failed,
                                    failed ? (cfg.failText || cfg.errorText || "Gagal, tekan lagi") : (cfg.successText || "Berhasil"),
                                    cfg
                                );
                            }
                            finishPill(
                                failed,
                                failed
                                    ? (cfg.pillFailText || cfg.failText || "Gagal — silakan tekan ulang")
                                    : (cfg.pillSuccessText || cfg.successText || "Berhasil")
                            );
                            return res;
                        },
                        (err) => {
                            if (pillTimer) clearTimeout(pillTimer);
                            if (btn) morphFinish(btn, false, cfg.errorText || "Gagal, tekan lagi", cfg);
                            finishPill(true, cfg.pillErrorText || cfg.errorText || "Gagal — silakan tekan ulang");
                            throw err;
                        }
                    );
                }

                // Synchronous return (still show smooth morph confirmation!)
                if (pillTimer) clearTimeout(pillTimer);
                const failed = retVal === false;
                if (btn) morphFinish(btn, !failed, failed ? (cfg.failText || "Gagal, tekan lagi") : (cfg.successText || "Berhasil"), cfg);
                finishPill(failed, failed ? (cfg.pillFailText || "Gagal — tekan ulang") : (cfg.pillSuccessText || cfg.successText || "Berhasil"));
                return retVal;
            };
            wrapped.__nfMorphWrapped = true;
            targetObj[methodName] = wrapped;
        });
    }

    // ----------------------------------------------------------------------
    // 01. SHARED ELEMENT & SILKY GPU MODAL SCRIM ENTRY/EXIT (ZERO FLASH!)
    // ----------------------------------------------------------------------
    const MOBILE_DOCK_ROOT_IDS = new Set(["parcelPreOrderModal", "customerOrdersModal", "memberModal"]);
    const MOBILE_FULLPAGE_EXTRA_IDS = new Set([
        "onlineOrdersModal",
        "posParcelOrderModal",
        "batchLabelModal",
        "stockCardModal",
        "staffDzikirReaderModal"
    ]);
    const MOBILE_SHEET_IDS = new Set([
        "stockActionsSheetModal"
    ]);
    const SYSTEM_MODAL_IDS = new Set([
        "nfAppUpdateModal",
        "nfPermChecklistModal",
        "nfPhotoSourceModal"
    ]);

    function isModalContainer(el) {
        if (!el || el.nodeType !== 1) return false;
        if (el.id && /splash|authgate/i.test(el.id)) return false;
        return !!(
            el.classList.contains("off-modal-backdrop") ||
            el.hasAttribute("data-nf-modal") ||
            (el.id && SYSTEM_MODAL_IDS.has(el.id)) ||
            (el.classList.contains("fixed") && el.classList.contains("inset-0") && /modal|drawer|sheet|overlay/i.test(el.id || ""))
        );
    }

    function getModalPanel(modalEl) {
        if (!modalEl) return null;
        return modalEl.querySelector(":scope > .off-modal-panel, :scope > div:not(.nf-modal-scrim):not(.nf-related-prev-underlay)");
    }

    function clearRelatedUnderlay(modalEl) {
        if (!modalEl || !modalEl.querySelectorAll) return;
        modalEl.querySelectorAll(":scope > .nf-related-prev-underlay").forEach((n) => n.remove());
    }

    function isMobileDockRootModal(modalEl) {
        return !!(modalEl && modalEl.id && MOBILE_DOCK_ROOT_IDS.has(modalEl.id) && window.innerWidth < 768);
    }

    const STATIC_BACKDROP_MODAL_IDS = new Set([
        "officeAuthGateModal",
        "ownerPinModal",
        "customModal",
        "staffAlertModal",
        "webEntryChoiceModal",
        "shiftModal"
    ]);

    function isAnchoredPopoutModal(modalEl) {
        return !!(modalEl && modalEl.getAttribute && modalEl.getAttribute("data-nf-popout") === "anchor");
    }

    function isMorphTriggerPopout(modalEl) {
        return !!(isAnchoredPopoutModal(modalEl) && modalEl.getAttribute("data-nf-morph-trigger") === "1");
    }

    function syncBackgroundScrollLock() {
        if (typeof document === "undefined" || !document.documentElement) return;
        try {
            const openModals = Array.from(document.querySelectorAll(
                'div[id$="Modal"]:not(.hidden), div[id$="Overlay"]:not(.hidden), .off-modal-backdrop:not(.hidden), div[data-nf-modal]:not(.hidden)'
            )).filter((el) => {
                if (!el || el.getAttribute("data-nf-prewarm") === "1" || el.getAttribute("data-nf-closing") === "1") return false;
                if (el.id && /splash/i.test(el.id)) return false;
                if (isMobileDockRootModal(el)) return false;
                const cs = window.getComputedStyle(el);
                return cs.display !== "none" && cs.visibility !== "hidden";
            });
            document.documentElement.classList.toggle("nf-modal-scroll-lock", openModals.length > 0);
        } catch (_) {}
    }

    // Prevent touch-drag scroll leak through modal backdrop/scrim onto the page behind!
    document.addEventListener("touchmove", (e) => {
        if (!document.documentElement.classList.contains("nf-modal-scroll-lock")) return;
        const t = e.target;
        if (!t || t.nodeType !== 1) return;
        // Allow scrolling inside explicit scrollable containers inside an open modal or Leaflet/Google Maps canvas
        if (t.closest(".leaflet-container, .gm-style, #addrPinLeafletMap, #custLiveLeafletMap, #posBranchPinLeafletMap")) return;
        const scroller = t.closest(".overflow-y-auto, .overflow-auto, .nf-addr-search-results, textarea, select");
        if (scroller && scroller.closest('div[id$="Modal"]:not(.hidden), .off-modal-backdrop:not(.hidden), div[data-nf-modal]:not(.hidden)')) {
            return;
        }
        e.preventDefault();
    }, { passive: false });

    function isMobileFullPageModal(modalEl) {
        if (!modalEl || window.innerWidth >= 768) return false;
        if (isAnchoredPopoutModal(modalEl)) return false;
        return !!(
            modalEl.classList.contains("nf-fullpage-modal") ||
            modalEl.classList.contains("nf-mode-fullpage") ||
            (modalEl.id && MOBILE_FULLPAGE_EXTRA_IDS.has(modalEl.id))
        );
    }

    function isBottomSheetModal(modalEl) {
        if (!modalEl || isAnchoredPopoutModal(modalEl)) return false;
        if (window.innerWidth < 640) {
            if (modalEl.classList.contains("nf-mode-quicksheet")) return true;
            if (modalEl.id && MOBILE_SHEET_IDS.has(modalEl.id)) return true;
            if (modalEl.classList.contains("off-modal-backdrop")) return true;
            if (modalEl.classList.contains("items-end") && !isMobileFullPageModal(modalEl)) return true;
        }
        return false;
    }

    function syncModalScrim(modalEl) {
        if (!modalEl || (modalEl.id && /splash|authgate/i.test(modalEl.id))) return null;
        let scrim = modalEl.querySelector(":scope > .nf-modal-scrim");
        if (isMobileDockRootModal(modalEl)) {
            modalEl.classList.remove("nf-scrim-managed");
            if (scrim) scrim.remove();
            return null;
        }
        modalEl.classList.add("nf-scrim-managed");
        if (isMobileFullPageModal(modalEl) && !isAnchoredPopoutModal(modalEl)) {
            if (scrim) scrim.remove();
            return null;
        }
        if (!scrim) {
            scrim = document.createElement("span");
            scrim.className = "nf-modal-scrim";
            scrim.setAttribute("aria-hidden", "true");
            modalEl.insertBefore(scrim, modalEl.firstChild);
        }
        scrim.style.transition = "";
        scrim.style.opacity = "";
        return scrim;
    }

    function animateDockTab(elOrId, dir = 1) {
        const el = typeof elOrId === "string" ? document.getElementById(elOrId) : elOrId;
        if (!el || isReducedMotion()) return;
        const shiftX = Math.max(-24, Math.min(24, (Number(dir) || 0) * 18));
        if (typeof el.animate === "function") {
            scheduleGpuAnim(
                null,
                el,
                { transform: `translate3d(${shiftX}px, 12px, 0) scale(0.985)`, opacity: 0.25 },
                [
                    { opacity: 0.25, transform: `translate3d(${shiftX}px, 12px, 0) scale(0.985)` },
                    { opacity: 1, transform: "translate3d(0, 0, 0) scale(1)" }
                ],
                { duration: 330, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "none" }
            );
            return;
        }
        el.classList.remove("nf-dock-tab-enter");
        el.classList.add("nf-dock-tab-enter");
    }

    // Ultra-light GPU Presentation Cascade (compositor transform+opacity ONLY, max 8 visible viewport nodes -> zero Android lag!)
    function animatePresentationEntrance(rootOrSel, opts = {}) {
        if (isReducedMotion()) return;
        const root = typeof rootOrSel === "string" ? document.querySelector(rootOrSel) : rootOrSel;
        if (!root) return;
        const maxNodes = Math.max(1, Math.min(10, Number(opts.maxNodes) || 8));
        const staggerMs = Math.max(20, Math.min(60, Number(opts.staggerMs) || 34));
        const vh = (window.innerHeight || 850) + 70;
        let candidates = [];
        if (Array.isArray(opts.nodes)) {
            candidates = opts.nodes.map((n) => (typeof n === "string" ? document.querySelector(n) : n)).filter(Boolean);
        } else {
            const topKids = Array.from(root.children).filter((el) => {
                if (!el || el.nodeType !== 1 || el.classList.contains("hidden") || el.getAttribute("aria-hidden") === "true") return false;
                if (/^(SCRIPT|STYLE)$/i.test(el.tagName)) return false;
                return el.offsetHeight > 0;
            });
            for (let i = 0; i < topKids.length && candidates.length < maxNodes; i++) {
                const el = topKids[i];
                if (opts.cardsGridSel && el.matches(opts.cardsGridSel)) {
                    const cards = Array.from(el.children).filter((c) => c && c.nodeType === 1 && !c.classList.contains("hidden"));
                    for (let j = 0; j < cards.length && candidates.length < maxNodes; j++) {
                        candidates.push(cards[j]);
                    }
                } else {
                    candidates.push(el);
                }
            }
            if (opts.cardsGridSel) {
                const grid = document.querySelector(opts.cardsGridSel);
                if (grid && !topKids.includes(grid)) {
                    const cards = Array.from(grid.children).filter((c) => c && c.nodeType === 1 && !c.classList.contains("hidden"));
                    for (let j = 0; j < cards.length && candidates.length < maxNodes; j++) {
                        candidates.push(cards[j]);
                    }
                }
            }
        }
        const visible = candidates.filter((el, idx) => {
            if (candidates.indexOf(el) !== idx || typeof el.animate !== "function") return false;
            const r = el.getBoundingClientRect();
            return r.width > 0 && r.height > 0 && r.top < vh && r.bottom > -40;
        }).slice(0, maxNodes);

        const baseDelay = Math.max(0, Number(opts.delayMs) || 0);
        const startY = Number.isFinite(Number(opts.offsetY)) ? Number(opts.offsetY) : 16;
        const startX = Number.isFinite(Number(opts.offsetX)) ? Number(opts.offsetX) : 0;
        visible.forEach((el, idx) => {
            cancelTargetScheduledAnim(el);
            const delay = baseDelay + idx * staggerMs;
            try {
                const a = el.animate(
                    [
                        { opacity: 0, transform: `translate3d(${startX}px, ${startY}px, 0) scale(0.975)` },
                        { opacity: 1, transform: "translate3d(0px, 0px, 0) scale(1)" }
                    ],
                    { duration: 360, delay, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "backwards" }
                );
                el._nfActiveAnims = [a];
                a.finished.then(() => {
                    if (el._nfActiveAnims && el._nfActiveAnims[0] === a) el._nfActiveAnims = null;
                }).catch(() => {});
            } catch (_) {}
        });
    }

    function animateDockSwitch(opts = {}) {
        const dir = Number(opts.dir) >= 0 ? 1 : -1;
        const outIds = Array.isArray(opts.outModalIds) ? opts.outModalIds : [];
        outIds.forEach((id) => {
            const m = document.getElementById(id);
            if (!m || m.classList.contains("hidden")) return;
            const panel = getModalPanel(m) || m;
            cancelTargetScheduledAnim(panel);
            if (isReducedMotion() || typeof panel.animate !== "function") {
                m.classList.add("hidden");
                return;
            }
            m.dataset.nfTabLeaving = "1";
            try {
                const anim = panel.animate(
                    [
                        { opacity: 1, transform: "translate3d(0px, 0px, 0)" },
                        { opacity: 0, transform: `translate3d(${-dir * 20}px, 0px, 0)` }
                    ],
                    { duration: 185, easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                );
                panel._nfLeaveAnim = anim;
                anim.finished.then(() => {
                    try { anim.cancel(); } catch (_) {}
                    panel.style.transform = "";
                    panel.style.opacity = "";
                    if (m.dataset.nfTabLeaving === "1") {
                        delete m.dataset.nfTabLeaving;
                        m.classList.add("hidden");
                    }
                }).catch(() => {});
            } catch (_) {
                delete m.dataset.nfTabLeaving;
                m.classList.add("hidden");
            }
        });

        const inModal = typeof opts.inModal === "string" ? document.getElementById(opts.inModal) : opts.inModal;
        if (inModal) {
            delete inModal.dataset.nfTabLeaving;
            const panel = getModalPanel(inModal) || inModal;
            if (panel._nfLeaveAnim) {
                try { panel._nfLeaveAnim.cancel(); } catch (_) {}
                panel._nfLeaveAnim = null;
            }
            inModal.dataset.nfDockSwitching = "1";
            inModal.classList.remove("hidden");
            if (!isReducedMotion()) {
                animateDockTab(panel, dir);
                if (opts.presentationContainer) {
                    requestAnimationFrame(() => {
                        const rootEl = typeof opts.presentationContainer === "string"
                            ? document.querySelector(opts.presentationContainer)
                            : opts.presentationContainer;
                        if (rootEl) animatePresentationEntrance(rootEl, { staggerMs: 32, offsetY: 12, maxNodes: 7, delayMs: 25 });
                    });
                }
            }
            return;
        }

        const inFeed = typeof opts.inView === "string" ? document.getElementById(opts.inView) : opts.inView;
        if (inFeed && !isReducedMotion()) {
            animateDockTab(inFeed, dir);
            if (opts.cardsGridSel) {
                animatePresentationEntrance(inFeed, { cardsGridSel: opts.cardsGridSel, staggerMs: 30, offsetY: 12, maxNodes: 7, delayMs: 20 });
            }
        }
    }

    // ----------------------------------------------------------------------
    // 14. PERCEIVED PERFORMANCE HELPERS (v161.7): PARTIAL LIST, SKELETONS, BLUR-UP
    // ----------------------------------------------------------------------
    function animatePartialList(containerOrSel) {
        const el = typeof containerOrSel === "string" ? document.querySelector(containerOrSel) : containerOrSel;
        if (!el || isReducedMotion()) return;
        if (typeof el.animate === "function") {
            scheduleGpuAnim(
                null,
                el,
                { transform: "translate3d(0, 8px, 0)", opacity: 0.65 },
                [
                    { opacity: 0.65, transform: "translate3d(0, 8px, 0)" },
                    { opacity: 1, transform: "translate3d(0, 0, 0)" }
                ],
                { duration: 270, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "none" }
            );
        }
    }

    function buildSkeletonRowsHtml(count = 3, asTableCols = 0) {
        const n = Math.max(1, Math.min(8, Number(count) || 3));
        const rows = [];
        for (let i = 0; i < n; i++) {
            const w1 = i % 2 === 0 ? "62%" : "48%";
            const w2 = i % 2 === 0 ? "38%" : "52%";
            const inner = `<div class="nf-skel-row" aria-busy="true" aria-label="Memuat data"><div class="nf-skel-avatar"></div><div style="flex:1;min-width:0;display:flex;flex-direction:column;gap:7px;"><div class="nf-skel-line" style="width:${w1};height:11px;"></div><div class="nf-skel-line" style="width:${w2};height:9px;"></div></div><div class="nf-skel-pill"></div></div>`;
            if (asTableCols > 0) {
                rows.push(`<tr><td colspan="${asTableCols}" style="padding:0;">${inner}</td></tr>`);
            } else {
                rows.push(inner);
            }
        }
        return rows.join("");
    }

    function initBlurUpImages() {
        if (typeof document === "undefined") return;
        const shouldEnhance = (img) => {
            if (!img || img.nodeName !== "IMG") return false;
            if (img.dataset.nfBlurBound === "1") return false;
            const src = String(img.getAttribute("src") || "");
            if (!src || src.startsWith("data:") || /icon|logo|alan-fruits-3d/i.test(src)) return false;
            if (img.classList.contains("nf-alan-3d-art-img") || img.classList.contains("nf-hero-clone")) return false;
            if (img.closest("header, nav, .nf-fly-orb")) return false;
            return true;
        };
        const bindImg = (img) => {
            if (!shouldEnhance(img)) return;
            img.dataset.nfBlurBound = "1";
            // Already cached & decoded -> stay sharp immediately, ZERO flicker!
            if (img.complete && img.naturalWidth > 0) return;
            img.classList.add("nf-blurup-pending");
            let done = false;
            const reveal = () => {
                if (done) return;
                done = true;
                img.classList.remove("nf-blurup-pending");
                img.classList.add("nf-blurup-ready");
                setTimeout(() => img.classList.remove("nf-blurup-ready"), 420);
            };
            img.addEventListener("load", reveal, { once: true });
            img.addEventListener("error", reveal, { once: true });
            // Safety cap so slow/offline images never stay blurred forever
            setTimeout(reveal, 2600);
        };
        document.querySelectorAll("img").forEach(bindImg);
        if (typeof MutationObserver !== "undefined" && document.body) {
            const mo = new MutationObserver((muts) => {
                for (let i = 0; i < muts.length; i++) {
                    const added = muts[i].addedNodes;
                    if (!added || !added.length) continue;
                    for (let j = 0; j < added.length; j++) {
                        const node = added[j];
                        if (!node || node.nodeType !== 1) continue;
                        if (node.nodeName === "IMG") bindImg(node);
                        else if (node.querySelectorAll) {
                            node.querySelectorAll("img").forEach(bindImg);
                        }
                    }
                }
            });
            mo.observe(document.body, { childList: true, subtree: true });
        }
    }

    function resolveLiveOriginRect(modalEl) {
        if (!modalEl) return null;
        try {
            const el = modalEl._nfOriginEl;
            if (el && el.isConnected && typeof el.getBoundingClientRect === "function") {
                const r = el.getBoundingClientRect();
                if (r && r.width > 8 && r.height > 8 && r.bottom > -24 && r.top < window.innerHeight + 24) {
                    let rad = (modalEl._nfOriginRect && modalEl._nfOriginRect.radius) || 20;
                    try {
                        const br = parseFloat(window.getComputedStyle(el).borderRadius);
                        if (Number.isFinite(br) && br >= 0) rad = Math.min(br, Math.min(r.width, r.height) / 2);
                    } catch (_) {}
                    let photoRect = null;
                    try {
                        const img = el.querySelector("img[data-nf-hero-img='1'], .nf-prod-photo-box img, img");
                        if (img) {
                            const ir = img.getBoundingClientRect();
                            if (ir && ir.width > 20 && ir.height > 20) {
                                photoRect = { left: ir.left, top: ir.top, width: ir.width, height: ir.height, right: ir.right, bottom: ir.bottom };
                            }
                        }
                    } catch (_) {}
                    const vis = sampleTriggerVisual(el, r);
                    const prev = modalEl._nfOriginRect || {};
                    return {
                        left: r.left, top: r.top, width: r.width, height: r.height, right: r.right, bottom: r.bottom,
                        radius: Math.round(rad), photoRect,
                        bg: prev.bg || vis.bg, fg: prev.fg || vis.fg,
                        borderColor: prev.borderColor || vis.borderColor, borderWidth: prev.borderWidth || vis.borderWidth,
                        shadow: prev.shadow || vis.shadow, moodAccent: prev.moodAccent || vis.moodAccent,
                        iconHtml: prev.iconHtml || vis.iconHtml, iconSize: prev.iconSize || vis.iconSize,
                        isFloatingAccent: !!(prev.isFloatingAccent || vis.isFloatingAccent)
                    };
                }
            }
        } catch (_) {}
        return modalEl._nfOriginRect || null;
    }

    // Glide "1. The card becomes the page" & "2. Back goes back":
    // Computes exact compositor GPU clip-path: inset(...) + STRICTLY UNIFORM scale (ZERO squish!)
    // so the tapped fruit card photo sits pixel-for-pixel over its Beranda card at t=0 and unfolds cleanly to 100%!
    function computeGlideCardClipSpec(srcRect, srcPhotoRect, pRect, heroRect, srcRadius) {
        const sRect = {
            left: srcRect.left,
            top: srcRect.top,
            width: srcRect.width,
            height: srcRect.height,
            right: typeof srcRect.right === "number" ? srcRect.right : (srcRect.left + srcRect.width),
            bottom: typeof srcRect.bottom === "number" ? srcRect.bottom : (srcRect.top + srcRect.height)
        };
        const rad = Math.max(12, Math.min(Math.round(srcRadius || srcRect.radius || 22), Math.round(Math.min(sRect.width, sRect.height) / 2)));

        // Mode A: Card WITH Hero Photo (Fruit Detail from Beranda or Related Products)
        if (srcPhotoRect && heroRect && heroRect.width > 60 && heroRect.height > 60 && srcPhotoRect.width > 24 && srcPhotoRect.height > 24) {
            const rawScale = Math.max(srcPhotoRect.width / heroRect.width, srcPhotoRect.height / heroRect.height);
            const s = Math.max(0.32, Math.min(0.92, rawScale));
            const hCx = (heroRect.left - pRect.left) + heroRect.width / 2;
            const hCy = (heroRect.top - pRect.top) + heroRect.height / 2;
            const sCx = srcPhotoRect.left + srcPhotoRect.width / 2;
            const sCy = srcPhotoRect.top + srcPhotoRect.height / 2;
            const tx = Math.round(sCx - pRect.left - hCx * s);
            const ty = Math.round(sCy - pRect.top - hCy * s);

            const cLeft = Math.max(0, Math.min(pRect.width - 32, Math.round((sRect.left - pRect.left - tx) / s)));
            const cTop = Math.max(0, Math.min(pRect.height - 32, Math.round((sRect.top - pRect.top - ty) / s)));
            const cRight = Math.max(0, Math.min(pRect.width - cLeft - 32, Math.round(pRect.width - (sRect.right - pRect.left - tx) / s)));
            const cBottom = Math.max(0, Math.min(pRect.height - cTop - 32, Math.round(pRect.height - (sRect.bottom - pRect.top - ty) / s)));
            const cRad = Math.max(12, Math.min(80, Math.round(rad / s)));

            return {
                transformOrigin: "0px 0px",
                transformClosed: `translate3d(${tx}px, ${ty}px, 0) scale(${s.toFixed(4)})`,
                transformOpen: "translate3d(0px, 0px, 0) scale(1)",
                clipClosed: `inset(${cTop}px ${cRight}px ${cBottom}px ${cLeft}px round ${cRad}px)`,
                clipOpen: "inset(0px 0px 0px 0px round 0px)"
            };
        }

        // Mode B: Button or Card WITHOUT Hero Photo -> Full-Page Screen (Cart, Settings, Order Detail, Dzikir, POS Full-Page)
        const cLeft = Math.max(0, Math.min(pRect.width - 28, Math.round(sRect.left - pRect.left)));
        const cTop = Math.max(0, Math.min(pRect.height - 28, Math.round(sRect.top - pRect.top)));
        const cRight = Math.max(0, Math.min(pRect.width - cLeft - 28, Math.round(pRect.right - sRect.right)));
        const cBottom = Math.max(0, Math.min(pRect.height - cTop - 28, Math.round(pRect.bottom - sRect.bottom)));
        const ox = Math.max(0, Math.min(pRect.width, Math.round((sRect.left + sRect.width / 2) - pRect.left)));
        const oy = Math.max(0, Math.min(pRect.height, Math.round((sRect.top + sRect.height / 2) - pRect.top)));

        return {
            transformOrigin: `${ox}px ${oy}px`,
            transformClosed: "translate3d(0px, 0px, 0) scale(0.92)",
            transformOpen: "translate3d(0px, 0px, 0) scale(1)",
            clipClosed: `inset(${cTop}px ${cRight}px ${cBottom}px ${cLeft}px round ${rad}px)`,
            clipOpen: "inset(0px 0px 0px 0px round 0px)"
        };
    }

    // Glide "3. Menus start at their button":
    // Pops centered dialogs / menus / popovers straight out of the exact button corner!
    function computeButtonOriginSpec(tr, pRect) {
        const trCx = tr.left + tr.width / 2;
        const trCy = tr.top + tr.height / 2;
        const pCx = pRect.left + pRect.width / 2;
        const pCy = pRect.top + pRect.height / 2;
        const ox = Math.max(0, Math.min(pRect.width, Math.round(trCx - pRect.left)));
        const oy = Math.max(0, Math.min(pRect.height, Math.round(trCy - pRect.top)));
        const dx = Math.max(-160, Math.min(160, Math.round((trCx - pCx) * 0.52)));
        const dy = Math.max(-180, Math.min(180, Math.round((trCy - pCy) * 0.52)));
        return { ox, oy, dx, dy };
    }

    function computeContainerClipSpec(tr, pRect, openRadius = 0) {
        const cLeft = Math.max(0, Math.min(pRect.width - 20, Math.round(tr.left - pRect.left)));
        const cTop = Math.max(0, Math.min(pRect.height - 20, Math.round(tr.top - pRect.top)));
        const trRight = typeof tr.right === "number" ? tr.right : (tr.left + tr.width);
        const trBottom = typeof tr.bottom === "number" ? tr.bottom : (tr.top + tr.height);
        const cRight = Math.max(0, Math.min(pRect.width - cLeft - 20, Math.round(pRect.right - trRight)));
        const cBottom = Math.max(0, Math.min(pRect.height - cTop - 20, Math.round(pRect.bottom - trBottom)));
        const closedW = Math.max(20, pRect.width - cLeft - cRight);
        const closedH = Math.max(20, pRect.height - cTop - cBottom);
        const closedRad = Math.max(10, Math.min(Math.round(tr.radius || 24), Math.round(Math.min(closedW, closedH) / 2)));
        const ox = Math.max(0, Math.min(pRect.width, Math.round(cLeft + closedW / 2)));
        const oy = Math.max(0, Math.min(pRect.height, Math.round(cTop + closedH / 2)));
        return {
            cLeft, cTop, cRight, cBottom, closedW, closedH, closedRad, ox, oy,
            clipClosed: `inset(${cTop}px ${cRight}px ${cBottom}px ${cLeft}px round ${closedRad}px)`,
            clipOpen: `inset(0px 0px 0px 0px round ${Math.max(0, Math.round(openRadius))}px)`
        };
    }

    // Universal Button -> Centered Dialog pixel-exact Container Morph spec:
    // At t=0, the dialog is translated right over the button center, uniformly scaled & clipped
    // to match the EXACT pixel width, height, and border-radius of the tapped button!
    function computeCenteredContainerMorphSpec(tr, pRect, panelRad = 24) {
        const trW = Math.max(24, tr.width || 40);
        const trH = Math.max(24, tr.height || 40);
        const trCx = tr.left + trW / 2;
        const trCy = tr.top + trH / 2;
        const pW = Math.max(80, pRect.width);
        const pH = Math.max(80, pRect.height);
        const pCx = pRect.left + pW / 2;
        const pCy = pRect.top + pH / 2;

        // Uniform scale ensures clip insets are ALWAYS >= 0 and exact screen size === (trW, trH)
        const s = Math.max(0.24, Math.min(0.92, Math.max(trW / pW, trH / pH)));
        const cW = Math.min(pW, trW / s);
        const cH = Math.min(pH, trH / s);
        const cX = Math.max(0, Math.round((pW - cW) / 2));
        const cY = Math.max(0, Math.round((pH - cH) / 2));
        const rawRad = Math.max(10, Math.min(Math.round(tr.radius || 18), Math.round(Math.min(trW, trH) / 2)));
        const cRad = Math.max(10, Math.min(Math.round(rawRad / s), Math.round(Math.min(cW, cH) / 2)));

        const dx = Math.round(trCx - pCx);
        const dy = Math.round(trCy - pCy);

        return {
            s, cX, cY, cW, cH, cRad, dx, dy,
            transformClosed: `translate3d(${dx}px, ${dy}px, 0) scale(${s.toFixed(4)})`,
            transformOpen: "translate3d(0px, 0px, 0) scale(1)",
            clipClosed: `inset(${cY}px ${cX}px ${cY}px ${cX}px round ${cRad}px)`,
            clipOpen: `inset(0px 0px 0px 0px round ${Math.max(0, Math.round(panelRad))}px)`
        };
    }

    function mountCenteredMorphVeil(panel, originRect, spec) {
        if (!panel || !originRect || !spec) return null;
        clearMorphVeil(panel);
        const veil = document.createElement("span");
        veil.className = "nf-morph-veil";
        veil.setAttribute("aria-hidden", "true");
        const isDark = document.documentElement.getAttribute("data-theme") === "dark";
        veil.style.background = originRect.bg || (isDark ? "#1e293b" : "#ffffff");
        if (originRect.iconHtml) {
            const icoWrap = document.createElement("span");
            icoWrap.className = "nf-morph-veil-ico";
            icoWrap.style.left = `${spec.cX}px`;
            icoWrap.style.top = `${spec.cY}px`;
            icoWrap.style.width = `${Math.round(spec.cW)}px`;
            icoWrap.style.height = `${Math.round(spec.cH)}px`;
            icoWrap.style.color = originRect.fg || (isDark ? "#f8fafc" : "#181d27");
            icoWrap.style.transform = `scale(${Math.min(2.6, 1 / Math.max(0.32, spec.s)).toFixed(3)})`;
            icoWrap.innerHTML = originRect.iconHtml;
            veil.appendChild(icoWrap);
        }
        panel.appendChild(veil);
        return veil;
    }

    function restorePopoutTrigger(modalEl) {
        if (!modalEl) return;
        const hiddenEl = modalEl._nfHiddenTriggerEl;
        if (hiddenEl && hiddenEl.style) {
            hiddenEl.style.visibility = "";
        }
        modalEl._nfHiddenTriggerEl = null;
    }

    function clearPopoutAnchorX(modalEl, keepHiddenTrigger = false) {
        if (!modalEl) return;
        modalEl.classList.remove("nf-has-anchor-x");
        if (modalEl.querySelectorAll) {
            modalEl.querySelectorAll(":scope > .nf-popout-anchor-x").forEach((b) => b.remove());
        }
        if (!keepHiddenTrigger) {
            restorePopoutTrigger(modalEl);
        }
    }

    function computeAnchorColorSpec(tr) {
        const isDark = document.documentElement.getAttribute("data-theme") === "dark";
        const parsedRestBg = parseCssColorToRgba(tr.bg || "");
        const restBorder = tr.borderColor || (tr.isFloatingAccent ? "rgba(255, 255, 255, 0.56)" : (isDark ? "rgba(255, 255, 255, 0.14)" : "rgba(15, 23, 42, 0.04)"));
        const restShadow = (tr.shadow && tr.shadow !== "none") ? tr.shadow : "0 2px 8px -3px rgba(15, 23, 42, 0.12)";

        if (tr.isFloatingAccent) {
            const baseRgb = parsedRestBg || parseCssColorToRgba(tr.moodAccent || "") || { r: 63, g: 122, b: 32, a: 0.78 };
            const restBg = rgbaToStr(baseRgb, parsedRestBg ? parsedRestBg.a : 0.78);
            // Smooth, gentle elevation from resting translucent mood accent (78%) -> richer frosted mood accent (94%)!
            const openBg = rgbaToStr(baseRgb, isDark ? 0.94 : 0.92);
            const openBorder = isDark ? "rgba(255, 255, 255, 0.44)" : "rgba(255, 255, 255, 0.62)";
            const openShadow = "inset 0 2px 4px rgba(255, 255, 255, 0.42), inset 0 -2px 6px rgba(15, 23, 42, 0.16), 0 14px 32px -6px rgba(15, 23, 42, 0.36)";
            return { restBg, openBg, restBorder, openBorder, restShadow, openShadow };
        }

        // Neutral header / detail button (e.g., Settings Gear or Detail Cart):
        // Smoothly glide from resting soft tint -> crisp elevated surface (zero abrupt flash or dark-scrim muddiness!)
        const restBg = parsedRestBg
            ? rgbaToStr(parsedRestBg)
            : (isDark ? "rgba(30, 41, 59, 0.78)" : "rgba(255, 255, 255, 0.88)");
        const openBg = isDark ? "rgba(30, 41, 59, 0.98)" : "rgba(255, 255, 255, 0.98)";
        const openBorder = isDark ? "rgba(255, 255, 255, 0.22)" : "rgba(15, 23, 42, 0.10)";
        const openShadow = isDark
            ? "0 12px 28px -6px rgba(0, 0, 0, 0.58)"
            : "0 10px 24px -6px rgba(15, 23, 42, 0.22), 0 2px 6px -2px rgba(15, 23, 42, 0.08)";
        return { restBg, openBg, restBorder, openBorder, restShadow, openShadow };
    }

    function mountPopoutAnchorX(modalEl, tr, triggerEl) {
        if (!modalEl || !tr) return null;
        clearPopoutAnchorX(modalEl, false);
        const btn = document.createElement("button");
        btn.type = "button";
        btn.className = "nf-popout-anchor-x" + (tr.isFloatingAccent ? " is-floating-accent" : "");
        btn.setAttribute("aria-label", "Tutup");
        const w = Math.max(36, Math.round(tr.width || 42));
        const h = Math.max(36, Math.round(tr.height || 42));
        const rad = Math.max(12, Math.min(Math.round(tr.radius || 999), Math.round(Math.min(w, h) / 2)));
        const isDark = document.documentElement.getAttribute("data-theme") === "dark";
        const cSpec = computeAnchorColorSpec(tr);
        btn._nfColorSpec = cSpec;

        btn.style.left = `${Math.round(tr.left)}px`;
        btn.style.top = `${Math.round(tr.top)}px`;
        btn.style.width = `${w}px`;
        btn.style.height = `${h}px`;
        btn.style.borderRadius = `${rad}px`;
        btn.style.borderWidth = tr.borderWidth || "1.5px";
        btn.style.backgroundColor = cSpec.restBg;
        btn.style.borderColor = cSpec.restBorder;
        btn.style.boxShadow = cSpec.restShadow;
        btn.style.color = tr.isFloatingAccent ? "#ffffff" : (tr.fg || (isDark ? "#f8fafc" : "#181d27"));

        const icoSize = Math.max(15, Math.min(26, Math.round(tr.iconSize || 18)));
        const fromSpan = document.createElement("span");
        fromSpan.className = "nf-anchor-ico-from";
        fromSpan.style.fontSize = `${icoSize}px`;
        fromSpan.innerHTML = tr.iconHtml || '<i class="fa-solid fa-ellipsis"></i>';
        const xSpan = document.createElement("span");
        xSpan.className = "nf-anchor-ico-x";
        xSpan.style.fontSize = `${Math.min(24, icoSize + 1)}px`;
        xSpan.innerHTML = '<i class="fa-solid fa-xmark"></i>';
        btn.appendChild(fromSpan);
        btn.appendChild(xSpan);

        btn.addEventListener("click", (ev) => {
            ev.preventDefault();
            ev.stopPropagation();
            closeModal(modalEl);
        });

        // Hide the REAL underlying button so there is ONLY ONE floating button transforming (ZERO ghost double-circle!)
        if (triggerEl && triggerEl.style && triggerEl.isConnected) {
            triggerEl.style.visibility = "hidden";
            modalEl._nfHiddenTriggerEl = triggerEl;
        }

        modalEl.appendChild(btn);
        modalEl.classList.add("nf-has-anchor-x");

        // Silky color + shadow + lift + icon spin: Resting Button -> Elevated Floating X!
        if (!isReducedMotion() && typeof btn.animate === "function") {
            try {
                const surfaceAnim = btn.animate(
                    [
                        {
                            transform: "translate3d(0, 0, 0) scale(0.95)",
                            backgroundColor: cSpec.restBg,
                            borderColor: cSpec.restBorder,
                            boxShadow: cSpec.restShadow
                        },
                        {
                            transform: "translate3d(0, -2.5px, 0) scale(1.04)",
                            offset: 0.55
                        },
                        {
                            transform: "translate3d(0, -1.5px, 0) scale(1)",
                            backgroundColor: cSpec.openBg,
                            borderColor: cSpec.openBorder,
                            boxShadow: cSpec.openShadow
                        }
                    ],
                    { duration: 340, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "forwards" }
                );
                const a1 = fromSpan.animate(
                    [
                        { opacity: 1, transform: "rotate(0deg) scale(1)" },
                        { opacity: 0, transform: "rotate(90deg) scale(0.45)" }
                    ],
                    { duration: 220, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "forwards" }
                );
                const a2 = xSpan.animate(
                    [
                        { opacity: 0, transform: "rotate(-90deg) scale(0.45)" },
                        { opacity: 1, transform: "rotate(0deg) scale(1)" }
                    ],
                    { duration: 290, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "forwards" }
                );
                if (Array.isArray(modalEl._nfEntryAnims)) {
                    modalEl._nfEntryAnims.push(surfaceAnim, a1, a2);
                }
            } catch (_) {
                btn.style.backgroundColor = cSpec.openBg;
                btn.style.borderColor = cSpec.openBorder;
                btn.style.boxShadow = cSpec.openShadow;
            }
        } else {
            btn.style.backgroundColor = cSpec.openBg;
            btn.style.borderColor = cSpec.openBorder;
            btn.style.boxShadow = cSpec.openShadow;
            fromSpan.style.opacity = "0";
            xSpan.style.opacity = "1";
        }
        return btn;
    }

    function reversePopoutAnchorX(modalEl, dur = 290) {
        if (!modalEl) return [];
        const btn = modalEl.querySelector(":scope > .nf-popout-anchor-x");
        if (!btn) return [];
        const fromSpan = btn.querySelector(".nf-anchor-ico-from");
        const xSpan = btn.querySelector(".nf-anchor-ico-x");
        const cSpec = btn._nfColorSpec || null;
        const out = [];
        try {
            if (typeof btn.animate === "function") {
                const kf = cSpec
                    ? [
                        {
                            transform: "translate3d(0, -1.5px, 0) scale(1)",
                            backgroundColor: cSpec.openBg,
                            borderColor: cSpec.openBorder,
                            boxShadow: cSpec.openShadow
                        },
                        {
                            transform: "translate3d(0, 0, 0) scale(0.95)",
                            offset: 0.48
                        },
                        {
                            transform: "translate3d(0, 0, 0) scale(1)",
                            backgroundColor: cSpec.restBg,
                            borderColor: cSpec.restBorder,
                            boxShadow: cSpec.restShadow
                        }
                    ]
                    : [
                        { transform: "translate3d(0, -1.5px, 0) scale(1)" },
                        { transform: "translate3d(0, 0, 0) scale(0.95)", offset: 0.48 },
                        { transform: "translate3d(0, 0, 0) scale(1)" }
                    ];
                out.push(btn.animate(kf, { duration: dur, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "forwards" }));
            }
            if (xSpan && typeof xSpan.animate === "function") {
                out.push(xSpan.animate(
                    [
                        { opacity: 1, transform: "rotate(0deg) scale(1)" },
                        { opacity: 0, transform: "rotate(-90deg) scale(0.45)" }
                    ],
                    { duration: Math.round(dur * 0.78), easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                ));
            }
            if (fromSpan && typeof fromSpan.animate === "function") {
                out.push(fromSpan.animate(
                    [
                        { opacity: 0, transform: "rotate(90deg) scale(0.45)" },
                        { opacity: 1, transform: "rotate(0deg) scale(1)" }
                    ],
                    { duration: dur, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "forwards" }
                ));
            }
        } catch (_) {}
        return out;
    }

    function positionAnchoredPopout(panel, tr, modalEl) {
        if (!panel || !tr) return { placement: "below", alignRight: true };
        const vw = window.innerWidth || 390;
        const vh = window.innerHeight || 800;
        const isWide = !!(modalEl && modalEl.getAttribute("data-nf-popout-size") === "wide");
        const hasMorphBtn = isMorphTriggerPopout(modalEl);
        const margin = isWide ? 10 : 12;
        const maxW = isWide ? (vw >= 768 ? 420 : 396) : 356;
        const pw = Math.min(vw - margin * 2, maxW);
        const trCx = tr.left + tr.width / 2;
        const trCy = tr.top + tr.height / 2;
        const trRight = typeof tr.right === "number" ? tr.right : (tr.left + tr.width);
        const trBottom = typeof tr.bottom === "number" ? tr.bottom : (tr.top + tr.height);
        const alignRight = trCx >= vw * 0.48;

        let left = alignRight ? Math.round(trRight - pw) : Math.round(tr.left);
        left = Math.max(margin, Math.min(vw - pw - margin, left));
        panel.style.left = `${left}px`;
        panel.style.right = "auto";

        if (hasMorphBtn) {
            // Place cleanly adjacent to the morphed X button (NEVER covering it!)
            if (trCy >= vh * 0.52) {
                const bottomPx = Math.max(margin, Math.round(vh - tr.top + 10));
                const availH = Math.max(240, Math.min(Math.round(tr.top - 22), isWide ? 600 : 540));
                panel.style.top = "auto";
                panel.style.bottom = `${bottomPx}px`;
                panel.style.maxHeight = `${availH}px`;
                return { placement: "above", alignRight };
            } else {
                const topPx = Math.max(margin, Math.round(trBottom + 8));
                const availH = Math.max(240, Math.min(Math.round(vh - topPx - 14), isWide ? 620 : 560));
                panel.style.top = `${topPx}px`;
                panel.style.bottom = "auto";
                panel.style.maxHeight = `${availH}px`;
                return { placement: "below", alignRight };
            }
        }

        // Non-morphed anchored popout (POS compact menus): cover trigger cleanly
        const estH = Math.min(Math.round(vh * 0.78), Math.max(220, panel.offsetHeight || 360));
        if (trCy > vh * 0.56) {
            const topUp = Math.max(margin, Math.min(vh - estH - margin, Math.round(trBottom - estH + 4)));
            panel.style.top = `${topUp}px`;
            panel.style.bottom = "auto";
            return { placement: "above", alignRight };
        } else {
            const topDown = Math.max(margin, Math.min(vh - estH - margin, Math.round(tr.top - 6)));
            panel.style.top = `${topDown}px`;
            panel.style.bottom = "auto";
            return { placement: "below", alignRight };
        }
    }

    // Computes seamless corner-anchored clip-path + shift right toward the morphed X button
    function computePopoutCornerSpec(tr, pRect, panelRad, layoutInfo) {
        const pW = Math.max(80, pRect.width);
        const pH = Math.max(80, pRect.height);
        const trW = Math.max(32, Math.min(pW - 16, Math.round(tr.width || 44)));
        const trH = Math.max(32, Math.min(pH - 16, Math.round(tr.height || 44)));
        const trCx = tr.left + (tr.width || 44) / 2;
        const trCy = tr.top + (tr.height || 44) / 2;

        // Horizontal clip region aligned directly to the button's horizontal center inside the panel
        const localCx = Math.max(trW / 2, Math.min(pW - trW / 2, Math.round(trCx - pRect.left)));
        const cLeft = Math.max(0, Math.round(localCx - trW / 2));
        const cRight = Math.max(0, Math.round(pW - (localCx + trW / 2)));

        const isAbove = layoutInfo && layoutInfo.placement === "above";
        const cTop = isAbove ? Math.max(0, Math.round(pH - trH)) : 0;
        const cBottom = isAbove ? 0 : Math.max(0, Math.round(pH - trH));

        const closedRad = Math.max(12, Math.min(Math.round(tr.radius || 22), Math.round(Math.min(trW, trH) / 2)));
        const ox = Math.round(localCx);
        const oy = isAbove ? Math.round(pH) : 0;
        const dy = isAbove ? Math.round(Math.min(64, Math.max(12, trCy - pRect.bottom))) : Math.round(Math.max(-64, Math.min(-12, trCy - pRect.top)));

        return {
            ox, oy, dy,
            transformOrigin: `${ox}px ${oy}px`,
            transformClosed: `translate3d(0px, ${dy}px, 0) scale(0.92)`,
            transformOpen: "translate3d(0px, 0px, 0) scale(1)",
            clipClosed: `inset(${cTop}px ${cRight}px ${cBottom}px ${cLeft}px round ${closedRad}px)`,
            clipOpen: `inset(0px 0px 0px 0px round ${Math.max(0, Math.round(panelRad))}px)`
        };
    }

    function clearMorphVeil(panel) {
        if (!panel || !panel.querySelectorAll) return;
        panel.querySelectorAll(":scope > .nf-morph-veil").forEach((v) => v.remove());
    }

    function mountMorphVeil(panel, originRect, pRect) {
        if (!panel || !originRect || !pRect) return null;
        clearMorphVeil(panel);
        const veil = document.createElement("span");
        veil.className = "nf-morph-veil";
        veil.setAttribute("aria-hidden", "true");
        const isDark = document.documentElement.getAttribute("data-theme") === "dark";
        const bg = originRect.bg || (isDark ? "#1e293b" : "#ffffff");
        veil.style.background = bg;
        if (originRect.iconHtml) {
            const icoWrap = document.createElement("span");
            icoWrap.className = "nf-morph-veil-ico";
            icoWrap.style.left = `${Math.round(originRect.left - pRect.left)}px`;
            icoWrap.style.top = `${Math.round(originRect.top - pRect.top)}px`;
            icoWrap.style.width = `${Math.round(originRect.width)}px`;
            icoWrap.style.height = `${Math.round(originRect.height)}px`;
            icoWrap.style.color = originRect.fg || (isDark ? "#f8fafc" : "#181d27");
            icoWrap.innerHTML = originRect.iconHtml;
            veil.appendChild(icoWrap);
        }
        panel.appendChild(veil);
        return veil;
    }

    function animateStagedInnerReveal(ownerEl, targets, baseDelayMs = 60) {
        if (!Array.isArray(targets) || targets.length === 0) return;
        targets.forEach((el, idx) => {
            if (!el || typeof el.animate !== "function") return;
            const cs = window.getComputedStyle(el);
            if (cs.display === "none") return;
            const d = Math.min(180, baseDelayMs + idx * 24);
            try {
                const a = el.animate(
                    [
                        { opacity: 0, transform: "translate3d(0, 10px, 0)" },
                        { opacity: 1, transform: "translate3d(0, 0, 0)" }
                    ],
                    { duration: 240, delay: d, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "backwards" }
                );
                if (ownerEl && Array.isArray(ownerEl._nfEntryAnims)) ownerEl._nfEntryAnims.push(a);
            } catch (_) {}
        });
    }

    // Zero-flash synchronous WAAPI GPU scheduler (v163.5):
    // Launches compositor animations SYNCHRONOUSLY with `fill: "both"` so keyframe 0 holds
    // immediately from microsecond 0 while Blink finishes Style/Layout/GPU texture upload
    // (eliminating the first-fruit Beranda flash completely!). Blink automatically sets
    // anim.startTime on the exact vsync when GPU textures are ready, then cleanupInline()
    // cancels the finished animations and releases will-change cleanly.
    function cancelTargetScheduledAnim(targetEl) {
        if (!targetEl) return;
        targetEl._nfAnimGen = (targetEl._nfAnimGen || 0) + 1;
        if (targetEl._nfRafId) {
            cancelAnimationFrame(targetEl._nfRafId);
            targetEl._nfRafId = 0;
        }
        if (targetEl._nfRafId2) {
            cancelAnimationFrame(targetEl._nfRafId2);
            targetEl._nfRafId2 = 0;
        }
        if (Array.isArray(targetEl._nfActiveAnims)) {
            targetEl._nfActiveAnims.forEach((a) => { try { a.cancel(); } catch (_) {} });
            targetEl._nfActiveAnims = null;
        }
    }

    function scheduleGpuAnim(ownerEl, targetEl, startStyle, keyframes, timing, onDone, extraTracks) {
        if (!targetEl || typeof targetEl.animate !== "function") {
            if (typeof onDone === "function") onDone();
            return;
        }
        cancelTargetScheduledAnim(targetEl);
        const gen = targetEl._nfAnimGen;

        const hasClip = startStyle && startStyle.clipPath !== undefined;
        targetEl.style.willChange = hasClip ? "transform, clip-path, opacity" : "transform, opacity";
        if (startStyle && startStyle.transformOrigin !== undefined) {
            targetEl.style.transformOrigin = startStyle.transformOrigin;
        }
        // Clear any leftover inline transform/clipPath/opacity so WAAPI fill:"both" has sole control (zero 1-frame handoff glitch!)
        targetEl.style.transform = "";
        targetEl.style.clipPath = "";
        targetEl.style.opacity = "";

        const cleanupInline = () => {
            if (targetEl._nfAnimGen !== gen) return;
            if (Array.isArray(targetEl._nfActiveAnims)) {
                targetEl._nfActiveAnims.forEach((a) => { try { a.cancel(); } catch (_) {} });
                targetEl._nfActiveAnims = null;
            }
            targetEl.style.transform = "";
            targetEl.style.clipPath = "";
            targetEl.style.opacity = "";
            targetEl.style.transformOrigin = "";
            targetEl.style.willChange = "";
            if (typeof onDone === "function") onDone();
        };

        try {
            const anims = [];
            const mainTiming = Object.assign({}, timing, { fill: "both" });
            const mainAnim = targetEl.animate(keyframes, mainTiming);
            mainAnim.pause();
            mainAnim.currentTime = 0;
            anims.push(mainAnim);
            if (Array.isArray(extraTracks)) {
                for (let i = 0; i < extraTracks.length; i++) {
                    const tr = extraTracks[i];
                    if (tr && tr.keyframes && tr.timing) {
                        const ea = targetEl.animate(tr.keyframes, Object.assign({}, tr.timing, { fill: "both" }));
                        ea.pause();
                        ea.currentTime = 0;
                        anims.push(ea);
                    }
                }
            }
            targetEl._nfActiveAnims = anims;
            if (ownerEl) {
                if (!Array.isArray(ownerEl._nfEntryAnims)) ownerEl._nfEntryAnims = [];
                anims.forEach((a) => ownerEl._nfEntryAnims.push(a));
            }
            const startPlayback = () => {
                if (targetEl._nfAnimGen !== gen || !targetEl.isConnected || (ownerEl && (ownerEl.classList.contains("hidden") || ownerEl.getAttribute("data-nf-closing") === "1"))) {
                    cleanupInline();
                    return;
                }
                targetEl._nfGpuWarmed = true;
                for (let i = 0; i < anims.length; i++) {
                    try { anims[i].play(); } catch (_) {}
                }
                Promise.allSettled(anims.map((a) => a.finished)).then(cleanupInline);
            };
            const isColdFirstOpen = !targetEl._nfGpuWarmed;
            targetEl._nfRafId = requestAnimationFrame(() => {
                targetEl._nfRafId = 0;
                if (targetEl._nfAnimGen !== gen || !targetEl.isConnected || (ownerEl && (ownerEl.classList.contains("hidden") || ownerEl.getAttribute("data-nf-closing") === "1"))) {
                    cleanupInline();
                    return;
                }
                if (isColdFirstOpen) {
                    targetEl._nfRafId2 = requestAnimationFrame(() => {
                        targetEl._nfRafId2 = 0;
                        startPlayback();
                    });
                } else {
                    startPlayback();
                }
            });
        } catch (_) {
            cleanupInline();
        }
    }

    function animateModalSharedEntry(modalEl) {
        if (!modalEl) return;
        if (modalEl.id && /splash|authgate/i.test(modalEl.id)) return;
        const now = Date.now();
        if (modalEl._nfLastEntryAt && (now - modalEl._nfLastEntryAt) < 90) return;
        modalEl._nfLastEntryAt = now;

        // Always configure scrim / zero-flash transparent container before reduced-motion early exit
        const scrim = syncModalScrim(modalEl);
        const panel = getModalPanel(modalEl);
        if (panel) syncPillsInSubtree(panel, true);
        if (isReducedMotion()) return;

        if (!panel) return;
        const pRect = panel.getBoundingClientRect();
        if (!pRect || pRect.width < 40 || pRect.height < 40) return;

        // 0. MOBILE PERMANENT BOTTOM-DOCK ROOT TABS (Parsel / Pesanan / Member):
        //    Silky in-place cross-glide beneath the persistent bottom dock — ZERO backdrop flash!
        if (isMobileDockRootModal(modalEl)) {
            if (modalEl.dataset.nfDockSwitching === "1") {
                delete modalEl.dataset.nfDockSwitching;
                return;
            }
            animateDockTab(panel);
            return;
        }

        const entryAnims = [];
        modalEl._nfEntryAnims = entryAnims;
        const hasFreshTrigger = !!(lastTriggerRect && (Date.now() - lastTriggerAt <= 750));

        // 1. BOTTOM SHEETS (Quick-Add, Menu Stok, POS Payment/Item Input, Mobile Office sheets):
        //    Paint-synced GPU rise + hardware dim scrim (0ms mobile blur overhead!)
        if (isBottomSheetModal(modalEl) && typeof panel.animate === "function") {
            modalEl._nfOriginMode = "sheet";
            if (scrim && typeof scrim.animate === "function") {
                scheduleGpuAnim(modalEl, scrim, { opacity: 0 }, [{ opacity: 0 }, { opacity: 1 }], {
                    duration: 320, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "none"
                });
            }
            scheduleGpuAnim(
                modalEl,
                panel,
                { transform: "translate3d(0, 100%, 0)" },
                [
                    { transform: "translate3d(0, 100%, 0)" },
                    { transform: "translate3d(0, 0, 0)" }
                ],
                { duration: 380, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "none" }
            );
            return;
        }

        // 1B. ANCHORED POPOUT MENUS ([data-nf-popout="anchor"] — Pengaturan, Keranjang, & Menu Popout):
        if (isAnchoredPopoutModal(modalEl) && typeof panel.animate === "function") {
            if (scrim && typeof scrim.animate === "function") {
                scheduleGpuAnim(modalEl, scrim, {}, [{ opacity: 0 }, { opacity: 1 }], {
                    duration: 260, easing: "cubic-bezier(0.22, 1, 0.36, 1)"
                });
            }
            if (hasFreshTrigger) {
                modalEl._nfOriginEl = lastTriggerEl;
                modalEl._nfOriginRect = { ...lastTriggerRect };
                modalEl._nfOriginMode = "popout";
                const layoutInfo = positionAnchoredPopout(panel, lastTriggerRect, modalEl);
                modalEl._nfPopoutLayout = layoutInfo;
                const livePRect = panel.getBoundingClientRect();
                const panelRad = Math.round(parseFloat(window.getComputedStyle(panel).borderRadius) || 26);
                const useMorphBtn = isMorphTriggerPopout(modalEl);

                if (useMorphBtn) {
                    mountPopoutAnchorX(modalEl, lastTriggerRect, lastTriggerEl);
                    const pSpec = computePopoutCornerSpec(lastTriggerRect, livePRect, panelRad, layoutInfo);
                    scheduleGpuAnim(
                        modalEl,
                        panel,
                        { transformOrigin: pSpec.transformOrigin, clipPath: pSpec.clipClosed },
                        [
                            { clipPath: pSpec.clipClosed, transform: pSpec.transformClosed },
                            { clipPath: pSpec.clipOpen, transform: pSpec.transformOpen }
                        ],
                        { duration: 350, easing: "cubic-bezier(0.22, 1, 0.36, 1)" },
                        null,
                        [{ keyframes: [{ opacity: 0 }, { opacity: 1 }], timing: { duration: 110, easing: "ease-out" } }]
                    );
                } else {
                    clearPopoutAnchorX(modalEl);
                    const cSpec = computeContainerClipSpec(lastTriggerRect, livePRect, panelRad);
                    const veil = mountMorphVeil(panel, lastTriggerRect, livePRect);
                    if (veil) {
                        scheduleGpuAnim(modalEl, veil, {}, [{ opacity: 1 }, { opacity: 0 }], {
                            duration: 150, easing: "cubic-bezier(0.22, 1, 0.36, 1)"
                        }, () => veil.remove());
                    }
                    scheduleGpuAnim(
                        modalEl,
                        panel,
                        { transformOrigin: `${cSpec.ox}px ${cSpec.oy}px`, clipPath: cSpec.clipClosed },
                        [
                            { clipPath: cSpec.clipClosed, transform: "translate3d(0px, 0px, 0) scale(0.92)" },
                            { clipPath: cSpec.clipOpen, transform: "translate3d(0px, 0px, 0) scale(1)" }
                        ],
                        { duration: 360, easing: "cubic-bezier(0.22, 1, 0.36, 1)" },
                        () => clearMorphVeil(panel)
                    );
                }
                const innerKids = Array.from(panel.children).filter((el) => !el.classList.contains("nf-morph-veil"));
                animateStagedInnerReveal(modalEl, innerKids, 40);
            } else {
                clearPopoutAnchorX(modalEl);
                modalEl._nfOriginEl = null;
                modalEl._nfOriginRect = null;
                modalEl._nfOriginMode = "dialog";
                scheduleGpuAnim(
                    modalEl,
                    panel,
                    { transformOrigin: "top right" },
                    [
                        { opacity: 0, transform: "translate3d(0, -10px, 0) scale(0.86)" },
                        { opacity: 1, transform: "translate3d(0, 0, 0) scale(1)" }
                    ],
                    { duration: 310, easing: "cubic-bezier(0.22, 1, 0.36, 1)" }
                );
            }
            return;
        }

        // 2. FULL-PAGE SCREENS (.nf-fullpage-modal / .nf-mode-fullpage / Cart / Dzikir / POS Full-Page):
        //    TRUE Container Transform directly out of the tapped button's exact circle/pill shape & color!
        if ((modalEl.classList.contains("nf-fullpage-modal") || modalEl.classList.contains("nf-mode-fullpage") || isMobileFullPageModal(modalEl)) && typeof panel.animate === "function") {
            if (modalEl.dataset.nfHeroActive === "1") {
                return;
            }
            if (hasFreshTrigger) {
                modalEl._nfOriginEl = lastTriggerEl;
                modalEl._nfOriginRect = { ...lastTriggerRect };
                modalEl._nfOriginMode = "container";
            } else {
                modalEl._nfOriginEl = null;
                modalEl._nfOriginRect = null;
                modalEl._nfOriginMode = "fullpage";
            }
            if (scrim && typeof scrim.animate === "function") {
                scheduleGpuAnim(modalEl, scrim, {}, [{ opacity: 0 }, { opacity: 1 }], {
                    duration: 320, easing: "cubic-bezier(0.22, 1, 0.36, 1)"
                });
            }
            if (hasFreshTrigger) {
                const openRad = Math.round(parseFloat(window.getComputedStyle(panel).borderRadius) || 0);
                const cSpec = computeContainerClipSpec(lastTriggerRect, pRect, openRad);
                const veil = mountMorphVeil(panel, lastTriggerRect, pRect);
                if (veil) {
                    scheduleGpuAnim(modalEl, veil, {}, [{ opacity: 1 }, { opacity: 0 }], {
                        duration: 185, easing: "cubic-bezier(0.22, 1, 0.36, 1)"
                    }, () => veil.remove());
                }
                scheduleGpuAnim(
                    modalEl,
                    panel,
                    { transformOrigin: `${cSpec.ox}px ${cSpec.oy}px`, clipPath: cSpec.clipClosed },
                    [
                        { clipPath: cSpec.clipClosed, transform: "translate3d(0px, 0px, 0) scale(1)" },
                        { clipPath: cSpec.clipOpen, transform: "translate3d(0px, 0px, 0) scale(1)" }
                    ],
                    { duration: 400, easing: "cubic-bezier(0.22, 1, 0.36, 1)" },
                    () => clearMorphVeil(panel)
                );
                const innerKids = Array.from(panel.children).filter((el) => !el.classList.contains("nf-morph-veil"));
                animateStagedInnerReveal(modalEl, innerKids, 55);
            } else {
                scheduleGpuAnim(
                    modalEl,
                    panel,
                    {},
                    [
                        { opacity: 0.2, transform: "translate3d(0, 22px, 0) scale(0.96)" },
                        { opacity: 1, transform: "translate3d(0, 0, 0) scale(1)" }
                    ],
                    { duration: 350, easing: "cubic-bezier(0.22, 1, 0.36, 1)" }
                );
            }
            return;
        }

        // 3. STANDARD DIALOGS / MENUS / POPOVERS (Katalog, POS, Staff, Office):
        //    TRUE Container Transform directly from the exact button shape, radius & coordinates (ZERO miniature box!)
        if (scrim && typeof scrim.animate === "function") {
            scheduleGpuAnim(modalEl, scrim, {}, [{ opacity: 0 }, { opacity: 1 }], {
                duration: 290, easing: "cubic-bezier(0.22, 1, 0.36, 1)"
            });
        }

        if (hasFreshTrigger && typeof panel.animate === "function") {
            modalEl._nfOriginEl = lastTriggerEl;
            modalEl._nfOriginRect = { ...lastTriggerRect };
            modalEl._nfOriginMode = "button";
            const panelRad = Math.round(parseFloat(window.getComputedStyle(panel).borderRadius) || 24);
            const cSpec = computeCenteredContainerMorphSpec(lastTriggerRect, pRect, panelRad);
            scheduleGpuAnim(
                modalEl,
                panel,
                { transformOrigin: "50% 50%", clipPath: cSpec.clipClosed },
                [
                    { clipPath: cSpec.clipClosed, transform: cSpec.transformClosed },
                    { clipPath: cSpec.clipOpen, transform: cSpec.transformOpen }
                ],
                { duration: 360, easing: "cubic-bezier(0.22, 1, 0.36, 1)" },
                () => {
                    syncPillsInSubtree(panel, true);
                },
                [{ keyframes: [{ opacity: 0 }, { opacity: 1 }], timing: { duration: 115, easing: "ease-out" } }]
            );
            const innerKids = Array.from(panel.children).filter((el) => !el.classList.contains("nf-morph-veil"));
            animateStagedInnerReveal(modalEl, innerKids, 35);
            return;
        }

        modalEl._nfOriginEl = null;
        modalEl._nfOriginRect = null;
        modalEl._nfOriginMode = "dialog";
        if (typeof panel.animate === "function") {
            scheduleGpuAnim(
                modalEl,
                panel,
                { transform: "translate3d(0, 18px, 0) scale(0.92)", opacity: 0.12 },
                [
                    { opacity: 0.12, transform: "translate3d(0, 18px, 0) scale(0.92)" },
                    { opacity: 1, transform: "translate3d(0, 0, 0) scale(1)" }
                ],
                { duration: 320, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "none" },
                () => {
                    syncPillsInSubtree(panel, true);
                }
            );
        }
    }

    function cancelModalAnims(el) {
        if (!el) return;
        const panel = getModalPanel(el);
        if (panel) {
            cancelTargetScheduledAnim(panel);
            clearMorphVeil(panel);
            panel.style.transform = "";
            panel.style.clipPath = "";
            panel.style.opacity = "";
            panel.style.transformOrigin = "";
            panel.style.willChange = "";
        }
        clearPopoutAnchorX(el);
        if (!el._nfKeepRelatedUnderlay) clearRelatedUnderlay(el);
        const scrim = el.querySelector && el.querySelector(":scope > .nf-modal-scrim");
        if (scrim) {
            cancelTargetScheduledAnim(scrim);
            scrim.style.opacity = "";
            scrim.style.willChange = "";
        }
        if (el._nfEntryAnims) {
            el._nfEntryAnims.forEach((a) => { try { a.cancel(); } catch (_) {} });
            el._nfEntryAnims = null;
        }
        if (el._nfExitAnims) {
            el._nfExitAnims.forEach((a) => { try { a.cancel(); } catch (_) {} });
            el._nfExitAnims = null;
        }
        if (el._nfCloseTimer) {
            clearTimeout(el._nfCloseTimer);
            el._nfCloseTimer = 0;
        }
    }

    function openModal(elOrId) {
        const el = typeof elOrId === "string" ? document.getElementById(elOrId) : elOrId;
        if (!el) return;
        cancelModalAnims(el);
        el.removeAttribute("data-nf-closing");
        el.classList.add("nf-modal-animated");
        el.classList.remove("hidden");
        // Synchronous before paint -> ZERO 1-frame resting-position flash!
        animateModalSharedEntry(el);
        syncBackgroundScrollLock();
    }

    function closeModal(elOrId, onDone, opts = {}) {
        const el = typeof elOrId === "string" ? document.getElementById(elOrId) : elOrId;
        if (!el) return;
        if (el.classList.contains("hidden")) {
            if (typeof onDone === "function") onDone();
            return;
        }
        const scrim = el.querySelector(":scope > .nf-modal-scrim");
        let liveScrimOpacity = 1;
        if (opts && typeof opts.fromOpacity === "number" && Number.isFinite(opts.fromOpacity)) {
            liveScrimOpacity = Math.max(0, Math.min(1, opts.fromOpacity));
        } else if (scrim) {
            try {
                const parsedOp = parseFloat(window.getComputedStyle(scrim).opacity);
                if (Number.isFinite(parsedOp)) liveScrimOpacity = Math.max(0, Math.min(1, parsedOp));
            } catch (_) {}
        }

        const preservedAnchorX = el.querySelector ? el.querySelector(":scope > .nf-popout-anchor-x") : null;
        const preservedHiddenTrig = el._nfHiddenTriggerEl || null;
        if (preservedAnchorX) preservedAnchorX.remove();
        cancelModalAnims(el);
        if (preservedAnchorX && isMorphTriggerPopout(el)) {
            el.appendChild(preservedAnchorX);
            el.classList.add("nf-has-anchor-x");
            if (preservedHiddenTrig && preservedHiddenTrig.style && preservedHiddenTrig.isConnected) {
                preservedHiddenTrig.style.visibility = "hidden";
                el._nfHiddenTriggerEl = preservedHiddenTrig;
            }
        }
        delete el.dataset.nfHeroActive;
        document.querySelectorAll(".nf-hero-clone").forEach((n) => n.remove());
        const heroEl = el.querySelector("#custModalFullHeroImg");
        if (heroEl) heroEl.style.opacity = "";
        const badgeEl = el.querySelector("#custModalHeroLogoBadge");
        if (badgeEl) badgeEl.style.opacity = "";

        const panel = getModalPanel(el);
        if (isReducedMotion() || typeof el.animate !== "function" || !panel) {
            if (scrim) { scrim.style.transition = ""; scrim.style.opacity = ""; }
            el.removeAttribute("data-nf-closing");
            el.classList.add("hidden");
            if (typeof onDone === "function") onDone();
            return;
        }

        el.classList.add("nf-modal-animated");
        el.setAttribute("data-nf-closing", "1");

        const fromY = Number(opts && opts.fromY) > 0 ? Math.round(Number(opts.fromY)) : 0;
        const isSheet = isBottomSheetModal(el) || fromY > 0;
        const isFullPage = !fromY && !isAnchoredPopoutModal(el) && (el.classList.contains("nf-fullpage-modal") || el.classList.contains("nf-mode-fullpage") || isMobileFullPageModal(el));
        const dur = fromY > 0 ? 250 : (isSheet ? 310 : (isFullPage ? 340 : 280));
        const scrimDur = Math.max(220, dur - 20);
        const anims = [];

        if (scrim) {
            scrim.style.transition = "";
            scrim.style.opacity = "";
        }

        try {
            if (isSheet) {
                if (scrim && typeof scrim.animate === "function") {
                    anims.push(scrim.animate(
                        [{ opacity: liveScrimOpacity }, { opacity: 0 }],
                        { duration: scrimDur, easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                    ));
                }
                anims.push(panel.animate(
                    [{ transform: `translate3d(0, ${fromY}px, 0)` }, { transform: "translate3d(0, 100%, 0)" }],
                    { duration: dur, easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                ));
            } else if (isFullPage) {
                // Glide "2. Back goes back": folds cleanly via GPU clip-path + uniform scale right back into the exact card or button!
                if (scrim && typeof scrim.animate === "function") {
                    anims.push(scrim.animate(
                        [{ opacity: liveScrimOpacity }, { opacity: 0 }],
                        { duration: scrimDur, easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                    ));
                }
                const originRect = resolveLiveOriginRect(el);
                const pRect = panel.getBoundingClientRect();
                if (originRect && pRect && pRect.width > 40 && pRect.height > 40 && el._nfOriginMode === "card") {
                    panel.style.willChange = "transform, clip-path, opacity";
                    const heroElLive = el.querySelector("#custModalFullHeroImg");
                    const heroRectLive = (heroElLive && heroElLive.offsetWidth > 40) ? heroElLive.getBoundingClientRect() : null;
                    const photoRectLive = originRect.photoRect || el._nfOriginPhotoRect || null;
                    const spec = computeGlideCardClipSpec(originRect, photoRectLive, pRect, heroRectLive, originRect.radius);
                    panel.style.transformOrigin = spec.transformOrigin;
                    anims.push(panel.animate(
                        [
                            { clipPath: spec.clipOpen, transform: spec.transformOpen },
                            { clipPath: spec.clipClosed, transform: spec.transformClosed }
                        ],
                        { duration: 340, easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                    ));
                    // Stay 100% solid opaque while folding into the exact fruit card, then cross-dissolve smoothly at the final 22%
                    anims.push(panel.animate(
                        [
                            { opacity: 1 },
                            { opacity: 1, offset: 0.78 },
                            { opacity: 0 }
                        ],
                        { duration: 340, easing: "linear", fill: "forwards" }
                    ));
                } else if (originRect && pRect && pRect.width > 40 && pRect.height > 40 && (el._nfOriginMode === "container" || el._nfOriginMode === "launch" || el._nfOriginMode === "clip")) {
                    panel.style.willChange = "clip-path, opacity";
                    const openRad = Math.round(parseFloat(window.getComputedStyle(panel).borderRadius) || 0);
                    const cSpec = computeContainerClipSpec(originRect, pRect, openRad);
                    const veil = mountMorphVeil(panel, originRect, pRect);
                    if (veil) {
                        anims.push(veil.animate(
                            [
                                { opacity: 0 },
                                { opacity: 0, offset: 0.35 },
                                { opacity: 0.96, offset: 0.88 },
                                { opacity: 0.96 }
                            ],
                            { duration: 330, easing: "ease-in-out", fill: "forwards" }
                        ));
                    }
                    anims.push(panel.animate(
                        [
                            { clipPath: cSpec.clipOpen },
                            { clipPath: cSpec.clipClosed }
                        ],
                        { duration: 330, easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                    ));
                    anims.push(panel.animate(
                        [
                            { opacity: 1 },
                            { opacity: 1, offset: 0.86 },
                            { opacity: 0 }
                        ],
                        { duration: 330, easing: "linear", fill: "forwards" }
                    ));
                } else {
                    anims.push(panel.animate(
                        [
                            { opacity: 1, transform: "translate3d(0, 0, 0) scale(1)" },
                            { opacity: 0, transform: "translate3d(0, 22px, 0) scale(0.95)" }
                        ],
                        { duration: 280, easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                    ));
                }
            } else {
                if (scrim && typeof scrim.animate === "function") {
                    anims.push(scrim.animate(
                        [{ opacity: liveScrimOpacity }, { opacity: 0 }],
                        { duration: scrimDur, easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                    ));
                } else {
                    anims.push(el.animate(
                        [{ opacity: 1 }, { opacity: 0 }],
                        { duration: scrimDur, easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                    ));
                }
                const originRect = resolveLiveOriginRect(el);
                const pRect = panel.getBoundingClientRect();
                panel.style.willChange = "transform, opacity";
                if (originRect && pRect && pRect.width > 40 && pRect.height > 40 && el._nfOriginMode === "popout") {
                    panel.style.willChange = "transform, clip-path, opacity";
                    const panelRad = Math.round(parseFloat(window.getComputedStyle(panel).borderRadius) || 26);
                    const useMorphBtn = isMorphTriggerPopout(el);
                    if (useMorphBtn) {
                        const revBtns = reversePopoutAnchorX(el, 290);
                        revBtns.forEach((a) => anims.push(a));
                        const pSpec = computePopoutCornerSpec(originRect, pRect, panelRad, el._nfPopoutLayout);
                        panel.style.transformOrigin = pSpec.transformOrigin;
                        anims.push(panel.animate(
                            [
                                { clipPath: pSpec.clipOpen, transform: pSpec.transformOpen },
                                { clipPath: pSpec.clipClosed, transform: pSpec.transformClosed }
                            ],
                            { duration: 270, easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                        ));
                        anims.push(panel.animate(
                            [
                                { opacity: 1 },
                                { opacity: 1, offset: 0.55 },
                                { opacity: 0 }
                            ],
                            { duration: 250, easing: "ease-out", fill: "forwards" }
                        ));
                    } else {
                        const cSpec = computeContainerClipSpec(originRect, pRect, panelRad);
                        panel.style.transformOrigin = `${cSpec.ox}px ${cSpec.oy}px`;
                        const veil = mountMorphVeil(panel, originRect, pRect);
                        if (veil) {
                            anims.push(veil.animate(
                                [
                                    { opacity: 0 },
                                    { opacity: 0, offset: 0.40 },
                                    { opacity: 0.94, offset: 0.88 },
                                    { opacity: 0.94 }
                                ],
                                { duration: 290, easing: "ease-in-out", fill: "forwards" }
                            ));
                        }
                        anims.push(panel.animate(
                            [
                                { clipPath: cSpec.clipOpen, transform: "translate3d(0px, 0px, 0) scale(1)" },
                                { clipPath: cSpec.clipClosed, transform: "translate3d(0px, 0px, 0) scale(0.92)" }
                            ],
                            { duration: 290, easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                        ));
                        anims.push(panel.animate(
                            [
                                { opacity: 1 },
                                { opacity: 1, offset: 0.84 },
                                { opacity: 0 }
                            ],
                            { duration: 290, easing: "linear", fill: "forwards" }
                        ));
                    }
                } else if (originRect && pRect && pRect.width > 40 && pRect.height > 40 && el._nfOriginMode === "button") {
                    panel.style.willChange = "transform, clip-path, opacity";
                    const panelRad = Math.round(parseFloat(window.getComputedStyle(panel).borderRadius) || 24);
                    const cSpec = computeCenteredContainerMorphSpec(originRect, pRect, panelRad);
                    panel.style.transformOrigin = "50% 50%";
                    anims.push(panel.animate(
                        [
                            { clipPath: cSpec.clipOpen, transform: cSpec.transformOpen },
                            { clipPath: cSpec.clipClosed, transform: cSpec.transformClosed }
                        ],
                        { duration: 280, easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                    ));
                    anims.push(panel.animate(
                        [
                            { opacity: 1 },
                            { opacity: 1, offset: 0.55 },
                            { opacity: 0 }
                        ],
                        { duration: 260, easing: "ease-out", fill: "forwards" }
                    ));
                } else {
                    anims.push(panel.animate(
                        [
                            { opacity: 1, transform: "translate3d(0, 0, 0) scale(1)" },
                            { opacity: 0, transform: "translate3d(0, 14px, 0) scale(0.92)" }
                        ],
                        { duration: 260, easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                    ));
                }
            }
        } catch (_) {}

        el._nfExitAnims = anims;
        let finished = false;
        const finishClose = () => {
            if (finished) return;
            finished = true;
            if (el.getAttribute("data-nf-closing") === "1") {
                el.classList.add("hidden");
                el.removeAttribute("data-nf-closing");
                if (panel) {
                    panel.style.transformOrigin = ""; panel.style.clipPath = ""; panel.style.willChange = "";
                    if (isAnchoredPopoutModal(el)) { panel.style.left = ""; panel.style.top = ""; panel.style.right = ""; panel.style.bottom = ""; panel.style.maxHeight = ""; }
                }
                if (scrim) { scrim.style.transition = ""; scrim.style.opacity = ""; }
                cancelModalAnims(el);
                syncBackgroundScrollLock();
                if (typeof onDone === "function") onDone();
            } else {
                if (panel) {
                    panel.style.transformOrigin = ""; panel.style.clipPath = ""; panel.style.willChange = "";
                    if (isAnchoredPopoutModal(el)) { panel.style.left = ""; panel.style.top = ""; panel.style.right = ""; panel.style.bottom = ""; panel.style.maxHeight = ""; }
                }
                cancelModalAnims(el);
            }
        };

        if (anims.length > 0) {
            anims.forEach((a) => { try { a.pause(); a.currentTime = 0; } catch (_) {} });
            requestAnimationFrame(() => {
                if (el.getAttribute("data-nf-closing") !== "1") return;
                anims.forEach((a) => { try { a.play(); } catch (_) {} });
                Promise.allSettled(anims.map((a) => a.finished)).then(finishClose);
            });
        }
        el._nfCloseTimer = setTimeout(finishClose, dur + 110);
    }

    // Non-modal full-screen subpage Glide Card<->Page clip-path helper
    // (used by Customer Order Detail Page, Mobile Settings Detail, Member Sub-Panes)
    function openSubpage(elOrId, triggerElOrRect) {
        const el = typeof elOrId === "string" ? document.getElementById(elOrId) : elOrId;
        if (!el) return;
        cancelTargetScheduledAnim(el);
        el.removeAttribute("data-nf-closing");
        el.classList.remove("hidden");
        if (isReducedMotion() || typeof el.animate !== "function") return;
        const pRect = el.getBoundingClientRect();
        if (!pRect || pRect.width < 40 || pRect.height < 40) return;

        let trigEl = null;
        let trigRect = null;
        if (triggerElOrRect && triggerElOrRect.nodeType === 1) {
            trigEl = triggerElOrRect;
            const r = trigEl.getBoundingClientRect();
            if (r && r.width > 8 && r.height > 8) {
                const rad = parseFloat(window.getComputedStyle(trigEl).borderRadius) || 18;
                trigRect = { left: r.left, top: r.top, width: r.width, height: r.height, right: r.right, bottom: r.bottom, radius: Math.round(rad) };
            }
        } else if (triggerElOrRect && typeof triggerElOrRect.width === "number") {
            trigRect = triggerElOrRect;
        } else if (lastTriggerRect && (Date.now() - lastTriggerAt <= 750)) {
            trigEl = lastTriggerEl;
            trigRect = { ...lastTriggerRect };
        }

        if (trigRect) {
            el._nfOriginEl = trigEl;
            el._nfOriginRect = trigRect;
            const cSpec = computeContainerClipSpec(trigRect, pRect, 0);
            const veil = mountMorphVeil(el, trigRect, pRect);
            if (veil) {
                scheduleGpuAnim(el, veil, {}, [{ opacity: 0.92 }, { opacity: 0 }], {
                    duration: 165, easing: "ease-out"
                }, () => veil.remove());
            }
            scheduleGpuAnim(
                el,
                el,
                { transformOrigin: `${cSpec.ox}px ${cSpec.oy}px`, clipPath: cSpec.clipClosed },
                [
                    { clipPath: cSpec.clipClosed, transform: "translate3d(0px, 0px, 0) scale(1)" },
                    { clipPath: cSpec.clipOpen, transform: "translate3d(0px, 0px, 0) scale(1)" }
                ],
                { duration: 370, easing: "cubic-bezier(0.22, 1, 0.36, 1)" },
                () => clearMorphVeil(el)
            );
        } else {
            animatePanel(el, true);
        }
    }

    function closeSubpage(elOrId, onDone) {
        const el = typeof elOrId === "string" ? document.getElementById(elOrId) : elOrId;
        if (!el) { if (typeof onDone === "function") onDone(); return; }
        if (el.classList.contains("hidden")) { if (typeof onDone === "function") onDone(); return; }
        cancelTargetScheduledAnim(el);
        if (isReducedMotion() || typeof el.animate !== "function") {
            el.classList.add("hidden");
            if (typeof onDone === "function") onDone();
            return;
        }
        el.setAttribute("data-nf-closing", "1");
        const pRect = el.getBoundingClientRect();
        const originRect = resolveLiveOriginRect(el);
        const anims = [];
        const dur = 290;
        el.style.willChange = "transform, opacity";
        try {
            if (originRect && pRect && pRect.width > 40 && pRect.height > 40) {
                const ox = Math.max(0, Math.min(pRect.width, Math.round((originRect.left + originRect.width / 2) - pRect.left)));
                const oy = Math.max(0, Math.min(pRect.height, Math.round((originRect.top + originRect.height / 2) - pRect.top)));
                el.style.transformOrigin = `${ox}px ${oy}px`;
                anims.push(el.animate(
                    [
                        { transform: "translate3d(0px, 0px, 0) scale(1)" },
                        { transform: "translate3d(0px, 0px, 0) scale(0.22)" }
                    ],
                    { duration: dur, easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                ));
                anims.push(el.animate(
                    [{ opacity: 1 }, { opacity: 1, offset: 0.50 }, { opacity: 0 }],
                    { duration: dur, easing: "linear", fill: "forwards" }
                ));
            } else {
                anims.push(el.animate(
                    [{ opacity: 1, transform: "translate3d(0,0,0)" }, { opacity: 0, transform: "translate3d(24px,0,0)" }],
                    { duration: 240, easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                ));
            }
        } catch (_) {}
        let done = false;
        const finish = () => {
            if (done) return;
            done = true;
            if (el.getAttribute("data-nf-closing") === "1") {
                el.classList.add("hidden");
                el.removeAttribute("data-nf-closing");
            }
            anims.forEach((a) => { try { a.cancel(); } catch (_) {} });
            el.style.transformOrigin = "";
            el.style.clipPath = "";
            el.style.transform = "";
            el.style.opacity = "";
            el.style.willChange = "";
            if (typeof onDone === "function") onDone();
        };
        if (anims.length > 0) Promise.allSettled(anims.map((a) => a.finished)).then(finish);
        setTimeout(finish, dur + 70);
    }

    function animatePanel(elOrId, isDrill = false) {
        const el = typeof elOrId === "string" ? document.getElementById(elOrId) : elOrId;
        if (!el || isReducedMotion()) return;
        if (typeof el.animate === "function") {
            const startT = isDrill ? "translate3d(22px, 0, 0)" : "translate3d(0, 14px, 0)";
            scheduleGpuAnim(
                null,
                el,
                { transform: startT, opacity: 0.16 },
                [
                    { opacity: 0.16, transform: startT },
                    { opacity: 1, transform: "translate3d(0, 0, 0)" }
                ],
                { duration: isDrill ? 360 : 340, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "none" }
            );
            return;
        }
        const cls = isDrill ? "nf-drill-enter" : "nf-panel-enter";
        el.classList.remove("nf-panel-enter", "nf-drill-enter");
        void el.offsetWidth;
        el.classList.add(cls);
    }

    function installModalObserver() {
        if (!document.body || typeof MutationObserver === "undefined") return;
        const obs = new MutationObserver((mutations) => {
            const openedSet = new Set();
            for (let i = 0; i < mutations.length; i++) {
                const m = mutations[i];
                if (m.type === "childList" && m.target === document.body && m.addedNodes) {
                    for (let j = 0; j < m.addedNodes.length; j++) {
                        const node = m.addedNodes[j];
                        if (node && node.nodeType === 1 && node.id && SYSTEM_MODAL_IDS.has(node.id) && !node.classList.contains("hidden")) {
                            openedSet.add(node);
                        }
                    }
                    continue;
                }
                if (m.type !== "attributes" || m.attributeName !== "class") continue;
                const el = m.target;
                if (!isModalContainer(el)) continue;
                const wasHidden = String(m.oldValue || "").split(/\s+/).includes("hidden");
                const isNowHidden = el.classList.contains("hidden");
                if (wasHidden && !isNowHidden) {
                    openedSet.add(el);
                } else if (!wasHidden && isNowHidden && el.getAttribute("data-nf-prewarm") !== "1") {
                    clearPopoutAnchorX(el, false);
                    el._nfKeepRelatedUnderlay = false;
                    clearRelatedUnderlay(el);
                }
            }
            openedSet.forEach((el) => {
                if (el.hasAttribute("data-nf-closing") || el.getAttribute("data-nf-prewarm") === "1" || el.classList.contains("hidden")) return;
                // If flyHeroToModal already choreographed entry synchronously right after un-hiding, keep its animations intact!
                if (el.dataset.nfHeroActive === "1") {
                    el.classList.add("nf-modal-animated");
                    return;
                }
                const now = Date.now();
                if (el._nfLastEntryAt && (now - el._nfLastEntryAt) < 90) return;
                cancelModalAnims(el);
                el.classList.add("nf-modal-animated");
                // Run synchronously inside MutationObserver microtask (BEFORE browser paint) -> ZERO 1-frame flash!
                animateModalSharedEntry(el);
            });
            syncBackgroundScrollLock();
        });
        obs.observe(document.body, {
            subtree: true,
            childList: true,
            attributes: true,
            attributeFilter: ["class"],
            attributeOldValue: true
        });
    }

    // Intercept ONLY pure single-statement `.classList.add('hidden')` close triggers (× buttons & backdrops)
    // so EVERY simple modal across all 4 apps dissolves its blur + card smoothly without affecting custom handlers!
    const RE_BACKDROP_HIDE = /^\s*if\s*\(\s*event\.target\s*===\s*this\s*\)\s*(?:this|document\.getElementById\(\s*['"][\w-]+['"]\s*\)\??)\.classList\.add\(\s*['"]hidden['"]\s*\)\s*;?\s*$/;
    const RE_BTN_HIDE_ID = /^\s*document\.getElementById\(\s*['"]([\w-]+)['"]\s*\)\??\.classList\.add\(\s*['"]hidden['"]\s*\)\s*;?\s*$/;

    function installSmoothInlineCloseInterceptor() {
        document.addEventListener("click", (e) => {
            if (e.defaultPrevented || isReducedMotion()) return;
            const rawTarget = e.target;
            if (!rawTarget || rawTarget.nodeType !== 1) return;

            // 1. Universal Backdrop Tap-to-Dismiss (applies to ALL popouts & modals in POS, Katalog, Staff, Office!)
            const backdropModal = (rawTarget.classList && rawTarget.classList.contains("nf-modal-scrim"))
                ? rawTarget.parentElement
                : rawTarget;
            if (backdropModal && isModalContainer(backdropModal) && !backdropModal.classList.contains("hidden") && backdropModal.getAttribute("data-nf-closing") !== "1") {
                const oc = backdropModal.getAttribute("onclick");
                if (oc && RE_BACKDROP_HIDE.test(oc)) {
                    e.preventDefault();
                    e.stopImmediatePropagation();
                    closeModal(backdropModal);
                    return;
                }
                // If modal has NO custom backdrop onclick, allow smooth tap-outside close (excluding security/confirm locks & mobile root tabs)
                const isLockedModal = !!(
                    (backdropModal.id && STATIC_BACKDROP_MODAL_IDS.has(backdropModal.id)) ||
                    backdropModal.getAttribute("data-nf-static-backdrop") === "1" ||
                    (backdropModal.id === "nfAppUpdateModal" && backdropModal.dataset.locked === "1") ||
                    isMobileDockRootModal(backdropModal) ||
                    (backdropModal.id === "customerItemModal" && backdropModal.classList.contains("nf-mode-fullpage"))
                );
                if (!oc && !isLockedModal) {
                    e.preventDefault();
                    e.stopImmediatePropagation();
                    if (backdropModal.id === "parcelBuilderModal" && window.app) {
                        window.app._activePoBuildId = null;
                    }
                    closeModal(backdropModal);
                    return;
                }
            }

            // 2. Pure close button click: onclick="document.getElementById('xxxModal').classList.add('hidden')"
            const btn = typeof rawTarget.closest === "function"
                ? rawTarget.closest("button[onclick], a[onclick], [role='button'][onclick]")
                : null;
            if (btn && !btn.disabled) {
                const oc = btn.getAttribute("onclick");
                const m = oc ? RE_BTN_HIDE_ID.exec(oc) : null;
                if (m && m[1]) {
                    const targetModal = document.getElementById(m[1]);
                    if (targetModal && isModalContainer(targetModal) && !targetModal.classList.contains("hidden")) {
                        e.preventDefault();
                        e.stopImmediatePropagation();
                        closeModal(targetModal);
                    }
                }
            }
        }, true);
    }

    // ----------------------------------------------------------------------
    // 04. STAGGER — FIRST-REVEAL-ONLY CASCADE (ZERO BACKGROUND RE-BLINK / KEDUT!)
    // ----------------------------------------------------------------------
    const staggerMeta = new WeakMap();

    function countRealItems(container) {
        if (!container) return 0;
        let n = 0;
        const ch = container.children;
        for (let i = 0; i < ch.length; i++) {
            const el = ch[i];
            if (el && el.nodeType === 1 && !el.classList.contains("nf-skel-card") && !el.classList.contains("hidden")) {
                n++;
            }
        }
        return n;
    }

    function armStagger(containerOrSel) {
        const container = typeof containerOrSel === "string"
            ? document.querySelector(containerOrSel)
            : containerOrSel;
        if (!container) return;
        const st = staggerMeta.get(container) || { revealed: false, armed: true };
        st.armed = true;
        staggerMeta.set(container, st);
    }

    function applyStagger(containerOrSel, childSelector) {
        if (isReducedMotion()) return;
        const container = typeof containerOrSel === "string"
            ? document.querySelector(containerOrSel)
            : containerOrSel;
        if (!container) return;
        const children = childSelector
            ? Array.from(container.querySelectorAll(childSelector))
            : Array.from(container.children);
        const maxAnimated = 16;
        let idx = 0;
        for (let i = 0; i < children.length && idx < maxAnimated; i++) {
            const el = children[i];
            if (!el || el.nodeType !== 1 || el.classList.contains("nf-skel-card") || el.classList.contains("hidden")) continue;
            idx++;
            if (!SUPPORTS_SIBLING_INDEX) {
                el.style.setProperty("--sibling-index", String(Math.min(idx, 7)));
            }
            el.classList.add("nf-stagger-item");
        }
        if (idx > 0) {
            // Strip class once animation completes so future live refreshes never re-play or flicker
            setTimeout(() => {
                for (let i = 0; i < children.length && i < maxAnimated + 4; i++) {
                    if (children[i] && children[i].classList) children[i].classList.remove("nf-stagger-item");
                }
            }, 680);
        }
    }

    function observeStaggerContainers(selectors) {
        if (!document.body || typeof MutationObserver === "undefined") return;
        const list = Array.isArray(selectors) ? selectors : [selectors];
        list.forEach((sel) => {
            const container = typeof sel === "string" ? document.querySelector(sel) : sel;
            if (!container || container.dataset.nfStaggerBound === "1") return;
            container.dataset.nfStaggerBound = "1";
            const initialCount = countRealItems(container);
            const st = { revealed: initialCount > 0, armed: initialCount === 0, rafId: 0 };
            staggerMeta.set(container, st);

            const obs = new MutationObserver((muts) => {
                let added = false;
                for (let i = 0; i < muts.length; i++) {
                    if (muts[i].addedNodes && muts[i].addedNodes.length > 0) {
                        added = true;
                        break;
                    }
                }
                if (!added) return;
                const realCount = countRealItems(container);
                if (realCount === 0) {
                    // Container became empty/skeleton -> arm for next real reveal
                    st.revealed = false;
                    st.armed = true;
                    return;
                }
                // Only animate when transitioning empty->populated OR explicitly armed via armStagger()!
                // Never re-stagger on background onSnapshot refreshes -> ZERO POS/Katalog kedut-kedut!
                if (!st.armed && st.revealed) return;
                st.revealed = true;
                st.armed = false;
                if (st.rafId) cancelAnimationFrame(st.rafId);
                st.rafId = requestAnimationFrame(() => {
                    st.rafId = 0;
                    applyStagger(container);
                });
            });
            obs.observe(container, { childList: true });
        });
    }

    // ----------------------------------------------------------------------
    // 05. LAYOUT ANIMATION (340ms SMOOTH FLIP + data-nf-flip-id + ENTER)
    // ----------------------------------------------------------------------
    function animateLayout(containerOrSel, updateFn, keyAttr = "data-nf-flip-id") {
        const container = typeof containerOrSel === "string"
            ? document.querySelector(containerOrSel)
            : containerOrSel;
        if (!container || isReducedMotion() || typeof Element.prototype.animate !== "function") {
            return updateFn();
        }
        const getKey = (el, idx) =>
            el.getAttribute(keyAttr) || el.getAttribute("data-nf-key") || el.id || `i-${idx}`;
        const firstMap = new Map();
        const children = Array.from(container.children);
        children.forEach((el, idx) => {
            if (!el || el.nodeType !== 1) return;
            firstMap.set(getKey(el, idx), el.getBoundingClientRect());
        });

        const res = updateFn();

        requestAnimationFrame(() => {
            const nextChildren = Array.from(container.children);
            const maxFlip = Math.min(nextChildren.length, 32);
            for (let i = 0; i < maxFlip; i++) {
                const el = nextChildren[i];
                if (!el || el.nodeType !== 1) continue;
                const key = getKey(el, i);
                const first = firstMap.get(key);
                if (!first) {
                    // Gently reveal newly inserted rows
                    if (firstMap.size > 0) {
                        try {
                            el.animate(
                                [
                                    { opacity: 0.2, transform: "translate3d(0, 10px, 0)" },
                                    { opacity: 1, transform: "translate3d(0, 0, 0)" }
                                ],
                                { duration: 280, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "none" }
                            );
                        } catch (_) {}
                    }
                    continue;
                }
                const last = el.getBoundingClientRect();
                const dx = first.left - last.left;
                const dy = first.top - last.top;
                if (Math.abs(dx) < 1 && Math.abs(dy) < 1) continue;
                try {
                    el.animate(
                        [
                            { transform: `translate3d(${Math.round(dx)}px, ${Math.round(dy)}px, 0)` },
                            { transform: "translate3d(0, 0, 0)" }
                        ],
                        {
                            duration: 340,
                            easing: "cubic-bezier(0.22, 1, 0.36, 1)",
                            fill: "none"
                        }
                    );
                } catch (_) {}
            }
        });
        return res;
    }

    function viewTransition(updateFn) {
        if (isReducedMotion() || typeof document.startViewTransition !== "function") {
            return updateFn();
        }
        try {
            return document.startViewTransition(() => updateFn());
        } catch (_) {
            return updateFn();
        }
    }

    // ----------------------------------------------------------------------
    // 06. ROLLING NUMBERS — 520ms SMOOTH DIGIT ROLL (MICROTASK-SAFE)
    // ----------------------------------------------------------------------
    const NUM_REGEX = /^([+-]?\s*(?:Rp\.?\s*)?)(-?\d{1,3}(?:\.\d{3})+|-?\d+)(\s*(?:Poin|pt|pts|item|pcs|orang|hari|jam|menit|transaksi|catatan|pengeluaran|%)?)$/i;
    const rollMeta = new WeakMap();

    function parseFormattedNumber(raw) {
        const s = String(raw || "").trim();
        const m = NUM_REGEX.exec(s);
        if (!m) return null;
        const prefix = m[1] || "";
        const digitsStr = m[2] || "0";
        const suffix = m[3] || "";
        const useDots = digitsStr.includes(".") || /Rp/i.test(prefix);
        const val = parseInt(digitsStr.replace(/\./g, ""), 10);
        if (!Number.isFinite(val)) return null;
        const isNegPrefix = prefix.trim().startsWith("-");
        return {
            raw: s,
            prefix,
            suffix,
            useDots,
            val: isNegPrefix && val > 0 ? -val : val
        };
    }

    function formatRolledNumber(parsed, num) {
        const rounded = Math.round(num);
        const absVal = Math.abs(rounded);
        const formattedAbs = parsed.useDots ? absVal.toLocaleString("id-ID") : String(absVal);
        let prefix = parsed.prefix;
        if (rounded < 0 && !prefix.includes("-")) {
            prefix = "-" + prefix;
        } else if (rounded >= 0 && prefix.trim().startsWith("-")) {
            prefix = prefix.replace("-", "");
        }
        return `${prefix}${formattedAbs}${parsed.suffix}`;
    }

    function rollElementValue(el, nextText) {
        if (!el) return;
        const parsedNext = parseFormattedNumber(nextText);
        if (!parsedNext) return;
        let meta = rollMeta.get(el);
        if (!meta) {
            meta = { lastVal: parsedNext.val, rafId: 0, expectedText: undefined };
            rollMeta.set(el, meta);
            el.classList.add("nf-num-rolling");
            return;
        }
        if (meta.lastVal === parsedNext.val) return;
        const fromVal = meta.lastVal;
        const toVal = parsedNext.val;
        meta.lastVal = toVal;

        if (meta.rafId) {
            cancelAnimationFrame(meta.rafId);
            meta.rafId = 0;
        }
        // Skip digit roll during initial boot hydration (<1400ms) -> zero startup kedut!
        if (isReducedMotion() || performance.now() < 1400) return;

        el.classList.add("nf-num-rolling");

        const start = performance.now();
        const dur = 460;

        const step = (now) => {
            const p = Math.min(1, (now - start) / dur);
            const eased = 1 - Math.pow(1 - p, 3);
            const cur = fromVal + (toVal - fromVal) * eased;
            const txt = p >= 1 ? parsedNext.raw : formatRolledNumber(parsedNext, cur);
            meta.expectedText = txt;
            el.textContent = txt;
            if (p < 1) {
                meta.rafId = requestAnimationFrame(step);
            } else {
                meta.rafId = 0;
            }
        };
        meta.rafId = requestAnimationFrame(step);
    }

    function resetRoll(elOrId) {
        const el = typeof elOrId === "string" ? document.getElementById(elOrId) : elOrId;
        if (!el) return;
        const meta = rollMeta.get(el);
        if (meta && meta.rafId) {
            cancelAnimationFrame(meta.rafId);
        }
        rollMeta.delete(el);
    }

    function observeRollingNumbers(idsOrSelectors) {
        if (typeof MutationObserver === "undefined") return;
        const arr = Array.isArray(idsOrSelectors) ? idsOrSelectors : [idsOrSelectors];
        arr.forEach((sel) => {
            const els = typeof sel === "string"
                ? (sel.startsWith("#") || sel.startsWith(".") || sel.startsWith("[")
                    ? Array.from(document.querySelectorAll(sel))
                    : [document.getElementById(sel)].filter(Boolean))
                : [sel].filter(Boolean);
            els.forEach((el) => {
                if (!el || el.dataset.nfRollBound === "1") return;
                el.dataset.nfRollBound = "1";
                const initParsed = parseFormattedNumber(el.textContent);
                if (initParsed) {
                    rollMeta.set(el, { lastVal: initParsed.val, rafId: 0, expectedText: undefined });
                    el.classList.add("nf-num-rolling");
                }
                const obs = new MutationObserver(() => {
                    const meta = rollMeta.get(el);
                    if (meta && meta.expectedText !== undefined && el.textContent === meta.expectedText) return;
                    rollElementValue(el, el.textContent);
                });
                obs.observe(el, { childList: true, characterData: true, subtree: true });
            });
        });
    }

    function escapeHtml(str) {
        return String(str || "")
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
            .replace(/"/g, "&quot;")
            .replace(/'/g, "&#39;");
    }

    // ----------------------------------------------------------------------
    // 10. SPRING SLIDING PILL INDICATOR ([data-nf-seg])
    // ----------------------------------------------------------------------
    const segStates = new WeakMap();

    function detectActiveSegBtn(buttons) {
        for (let i = 0; i < buttons.length; i++) {
            const b = buttons[i];
            if (
                b.classList.contains("is-active") ||
                b.classList.contains("nf-mood-pill-active") ||
                b.classList.contains("bg-white") ||
                b.getAttribute("aria-selected") === "true" ||
                b.getAttribute("aria-pressed") === "true"
            ) {
                return b;
            }
        }
        return buttons[0] || null;
    }

    function measureUnscaledOffset(container, active) {
        let x = 0;
        let y = 0;
        if (active.offsetParent === container) {
            x = active.offsetLeft;
            y = active.offsetTop;
        } else {
            let node = active;
            while (node && node !== container) {
                x += node.offsetLeft || 0;
                y += node.offsetTop || 0;
                if (node !== active) {
                    x += node.clientLeft || 0;
                    y += node.clientTop || 0;
                }
                node = node.offsetParent;
            }
            if (node !== container) {
                const cRect = container.getBoundingClientRect();
                const aRect = active.getBoundingClientRect();
                const sx = (container.offsetWidth > 0 && cRect.width > 0) ? (cRect.width / container.offsetWidth) : 1;
                const sy = (container.offsetHeight > 0 && cRect.height > 0) ? (cRect.height / container.offsetHeight) : 1;
                x = ((aRect.left - cRect.left) / sx) + (container.scrollLeft || 0) - (container.clientLeft || 0);
                y = ((aRect.top - cRect.top) / sy) + (container.scrollTop || 0) - (container.clientTop || 0);
            }
        }
        return {
            x,
            y,
            w: active.offsetWidth || 0,
            h: active.offsetHeight || 0
        };
    }

    function syncPillsInSubtree(root, instant = true) {
        if (!root || !root.querySelectorAll) return;
        if (root.matches && root.matches("[data-nf-seg]")) syncSegmentedPills(root, instant);
        root.querySelectorAll("[data-nf-seg]").forEach((seg) => syncSegmentedPills(seg, instant));
        if (typeof window.__nfSyncSlidingTracks === "function") {
            window.__nfSyncSlidingTracks(root, instant);
        }
    }

    function syncSegmentedPills(containerOrNull, instant = false) {
        const targets = containerOrNull
            ? [typeof containerOrNull === "string" ? document.querySelector(containerOrNull) : containerOrNull].filter(Boolean)
            : Array.from(document.querySelectorAll("[data-nf-seg]"));

        targets.forEach((container) => {
            if (!container || container.classList.contains("nf-slide-track")) return;
            bindSegmentedContainer(container);
            const st = segStates.get(container);
            if (!st || st.updating) return;
            st.updating = true;
            if (st.mo) st.mo.disconnect();
            try {
                let pill = container.querySelector(":scope > .nf-seg-pill");
                let recreated = false;
                if (!pill) {
                    pill = document.createElement("span");
                    pill.className = "nf-seg-pill";
                    pill.setAttribute("aria-hidden", "true");
                    container.insertBefore(pill, container.firstChild);
                    recreated = true;
                }
                const btns = Array.from(container.children).filter(
                    (el) => el !== pill && el.tagName === "BUTTON" && !el.classList.contains("hidden") && el.offsetWidth > 0
                );
                if (!btns.length || container.offsetWidth === 0 || container.offsetHeight === 0) {
                    pill.style.opacity = "0";
                    st.positioned = false;
                    container.removeAttribute("data-nf-seg-ready");
                    return;
                }
                const active = detectActiveSegBtn(btns);
                if (!active) {
                    pill.style.opacity = "0";
                    st.positioned = false;
                    return;
                }
                const isMood =
                    active.classList.contains("nf-mood-pill-active") ||
                    active.classList.contains("off-subtab-btn");
                pill.classList.toggle("is-mood", isMood);

                btns.forEach((b) => {
                    const isAct = b === active;
                    b.classList.toggle("nf-seg-active", isAct);
                    b.classList.toggle("is-mood-text", isAct && isMood);
                });

                // Measure unscaled layout offsets directly so parent modal scale animations NEVER shrink or offset the sliding pill!
                const { x, y, w, h } = measureUnscaledOffset(container, active);
                const rad = window.getComputedStyle(active).borderRadius || "9999px";

                if (instant || isReducedMotion() || !st.positioned || recreated || pill.style.opacity !== "1") {
                    const prev = pill.style.transition;
                    pill.style.transition = "none";
                    pill.style.width = `${w}px`;
                    pill.style.height = `${h}px`;
                    pill.style.borderRadius = rad;
                    pill.style.transform = `translate3d(${x}px, ${y}px, 0)`;
                    pill.style.opacity = "1";
                    void pill.offsetWidth;
                    pill.style.transition = prev;
                } else {
                    pill.style.width = `${w}px`;
                    pill.style.height = `${h}px`;
                    pill.style.borderRadius = rad;
                    pill.style.transform = `translate3d(${x}px, ${y}px, 0)`;
                    pill.style.opacity = "1";
                }
                st.positioned = true;
                container.setAttribute("data-nf-seg-ready", "1");
            } finally {
                st.updating = false;
                if (st.mo) {
                    st.mo.observe(container, { attributes: true, subtree: true, childList: true, attributeFilter: ["class", "aria-selected", "aria-pressed"] });
                }
            }
        });
    }

    function bindSegmentedContainer(container) {
        if (!container || segStates.has(container) || container.classList.contains("nf-slide-track")) return;
        container.classList.add("nf-seg-track");
        const st = { updating: false, positioned: false, rafId: 0, mo: null };
        segStates.set(container, st);

        const schedule = (instant) => {
            if (st.rafId) return;
            st.rafId = requestAnimationFrame(() => {
                st.rafId = 0;
                syncSegmentedPills(container, instant);
            });
        };

        container.addEventListener("click", (e) => {
            if (e.target && e.target.closest && e.target.closest("button")) {
                setTimeout(() => schedule(false), 16);
            }
        });

        if (typeof MutationObserver !== "undefined") {
            st.mo = new MutationObserver(() => {
                if (!st.updating) schedule(false);
            });
            st.mo.observe(container, { attributes: true, subtree: true, childList: true, attributeFilter: ["class", "aria-selected", "aria-pressed"] });
        }

        if (typeof ResizeObserver !== "undefined") {
            const ro = new ResizeObserver(() => schedule(true));
            ro.observe(container);
        }
    }

    function initSegmentedPills() {
        syncSegmentedPills(null, true);
        // Re-sync when modals reveal hidden segmented controls
        document.addEventListener("click", () => {
            setTimeout(() => {
                document.querySelectorAll("[data-nf-seg]").forEach((c) => {
                    if (c.offsetWidth > 0 && c.getAttribute("data-nf-seg-ready") !== "1") {
                        syncSegmentedPills(c, true);
                    }
                });
            }, 60);
        }, true);
    }

    // ----------------------------------------------------------------------
    // 11. GLIDE STUDIO GPU CLIP-PATH CARD <-> PAGE MORPH (v162.1)
    //     - Exact card boundary clip-path: inset(...) unfolds into full page
    //     - Uniform hero photo scale matches card thumbnail pixel-for-pixel (ZERO squish!)
    //     - Supports both Beranda fruit cards AND "Buah & Produk Serupa" related cards!
    // ----------------------------------------------------------------------
    function flyHeroToModal(sourceRectOrEl, targetImgEl, fallbackSrc, opts = {}) {
        const modalEl = opts.modalEl || null;
        const badgeEl = opts.badgeEl || null;
        const clearFlags = () => {
            if (targetImgEl) targetImgEl.style.opacity = "";
            if (badgeEl) {
                badgeEl.style.opacity = "";
                badgeEl.style.transition = "";
            }
            if (modalEl) delete modalEl.dataset.nfHeroActive;
        };
        document.querySelectorAll(".nf-hero-clone").forEach((n) => n.remove());
        if (targetImgEl) targetImgEl.style.opacity = "";
        if (badgeEl) badgeEl.style.opacity = "";

        if (isReducedMotion() || !modalEl || typeof Element.prototype.animate !== "function") {
            clearFlags();
            return;
        }
        const sourceCardEl = (opts && opts.sourceCardEl) || (sourceRectOrEl && sourceRectOrEl.nodeType === 1 ? sourceRectOrEl : null);
        const srcRect = (sourceRectOrEl && typeof sourceRectOrEl.width === "number" && sourceRectOrEl.width > 20)
            ? sourceRectOrEl
            : (sourceCardEl && typeof sourceCardEl.getBoundingClientRect === "function" ? sourceCardEl.getBoundingClientRect() : null);
        if (!srcRect || srcRect.width < 20 || srcRect.height < 20) {
            clearFlags();
            return;
        }

        let srcPhotoRect = (opts && opts.sourcePhotoRect) || null;
        if (!srcPhotoRect && sourceCardEl && typeof sourceCardEl.querySelector === "function") {
            const img = sourceCardEl.querySelector("img[data-nf-hero-img='1'], .nf-prod-photo-box img, img");
            if (img) {
                const ir = img.getBoundingClientRect();
                if (ir && ir.width > 20 && ir.height > 20) {
                    srcPhotoRect = { left: ir.left, top: ir.top, width: ir.width, height: ir.height, right: ir.right, bottom: ir.bottom };
                }
            }
        }
        const srcRadius = Number(opts && opts.sourceRadius) > 0 ? Number(opts.sourceRadius) : (srcRect.radius || 22);

        // Save origin for "2. Back goes back" reverse fold!
        // When hopping via "Buah & Produk Serupa" (preserveBackOrigin=true), keep Beranda origin intact for clean return!
        if (!opts || !opts.preserveBackOrigin) {
            modalEl._nfOriginEl = sourceCardEl || null;
            modalEl._nfOriginRect = {
                left: srcRect.left, top: srcRect.top, width: srcRect.width, height: srcRect.height,
                right: typeof srcRect.right === "number" ? srcRect.right : (srcRect.left + srcRect.width),
                bottom: typeof srcRect.bottom === "number" ? srcRect.bottom : (srcRect.top + srcRect.height),
                radius: srcRadius
            };
            modalEl._nfOriginPhotoRect = srcPhotoRect;
        }
        modalEl._nfOriginMode = "card";

        cancelModalAnims(modalEl);
        modalEl.classList.add("nf-modal-animated");
        const scrim = syncModalScrim(modalEl);
        const panel = getModalPanel(modalEl);
        if (!panel) {
            clearFlags();
            return;
        }
        const pRect = panel.getBoundingClientRect();
        if (!pRect || pRect.width < 40 || pRect.height < 40) {
            clearFlags();
            return;
        }
        const heroRect = (targetImgEl && targetImgEl.offsetWidth > 40) ? targetImgEl.getBoundingClientRect() : null;
        const spec = computeGlideCardClipSpec(srcRect, srcPhotoRect, pRect, heroRect, srcRadius);

        if (scrim && typeof scrim.animate === "function") {
            scheduleGpuAnim(modalEl, scrim, { opacity: 0 }, [{ opacity: 0 }, { opacity: 1 }], {
                duration: 320, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "none"
            });
        }

        scheduleGpuAnim(
            modalEl,
            panel,
            { transformOrigin: spec.transformOrigin, transform: spec.transformClosed, clipPath: spec.clipClosed, opacity: 1 },
            [
                { clipPath: spec.clipClosed, transform: spec.transformClosed },
                { clipPath: spec.clipOpen, transform: spec.transformOpen }
            ],
            { duration: 400, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "none" },
            () => {
                if (modalEl) {
                    delete modalEl.dataset.nfHeroActive;
                    modalEl._nfKeepRelatedUnderlay = false;
                    clearRelatedUnderlay(modalEl);
                }
            }
        );

        const stagedEls = [
            panel.querySelector(".nf-page-topbar"),
            panel.querySelector("#custModalQtyBox"),
            panel.querySelector("#custModalWeightPreferenceContainer"),
            panel.querySelector("#custModalNoteBox"),
            panel.querySelector("#custModalPoInfoBox"),
            panel.querySelector(":scope > div:last-child")
        ].filter(Boolean);
        animateStagedInnerReveal(modalEl, stagedEls, 65);
    }

    function prewarmModal(elOrId) {
        const el = typeof elOrId === "string" ? document.getElementById(elOrId) : elOrId;
        if (!el || el._nfPrewarmed || !el.classList.contains("hidden")) return;
        el._nfPrewarmed = true;
        try {
            el.setAttribute("data-nf-prewarm", "1");
            const prevVis = el.style.visibility;
            const prevPe = el.style.pointerEvents;
            const prevOp = el.style.opacity;
            el.style.visibility = "hidden";
            el.style.pointerEvents = "none";
            el.style.opacity = "0";
            el.classList.remove("hidden");
            const panel = getModalPanel(el);
            if (panel) {
                void panel.offsetHeight;
                panel._nfGpuWarmed = true;
            }
            requestAnimationFrame(() => {
                el.classList.add("hidden");
                el.style.visibility = prevVis;
                el.style.pointerEvents = prevPe;
                el.style.opacity = prevOp;
                el.removeAttribute("data-nf-prewarm");
            });
        } catch (_) {
            el.classList.add("hidden");
            el.removeAttribute("data-nf-prewarm");
        }
    }

    // ----------------------------------------------------------------------
    // 11B. SILKY GPU SLIDING ACTIVE CAPSULE FOR FLOATING BOTTOM DOCKS
    // ----------------------------------------------------------------------
    const dockMeta = new WeakMap();

    function syncDockPill(dockElOrSel, activeBtnOrNull, instant = false) {
        const dock = typeof dockElOrSel === "string" ? document.querySelector(dockElOrSel) : dockElOrSel;
        if (!dock) return;
        let st = dockMeta.get(dock);
        if (!st) {
            st = { positioned: false, ro: null };
            dockMeta.set(dock, st);
            if (typeof ResizeObserver !== "undefined") {
                st.ro = new ResizeObserver(() => syncDockPill(dock, null, true));
                st.ro.observe(dock);
            }
        }
        let capsule = dock.querySelector(":scope > .nf-dock-capsule");
        if (!capsule) {
            capsule = document.createElement("span");
            capsule.className = "nf-dock-capsule";
            capsule.setAttribute("aria-hidden", "true");
            dock.insertBefore(capsule, dock.firstChild);
        }
        const activeBtn = activeBtnOrNull || dock.querySelector(":scope > button.nf-dock-active, :scope > button[aria-current='page']");
        if (!activeBtn || dock.offsetWidth === 0 || activeBtn.offsetWidth === 0) {
            capsule.style.opacity = "0";
            st.positioned = false;
            dock.removeAttribute("data-nf-dock-capsule-ready");
            return;
        }
        // Use unscaled offsetLeft/offsetTop coordinates so scrollable/animated docks NEVER jitter, drift, or shrink!
        const { x, y, w, h } = measureUnscaledOffset(dock, activeBtn);

        if (instant || isReducedMotion() || !st.positioned || capsule.style.opacity !== "1") {
            const prev = capsule.style.transition;
            capsule.style.transition = "none";
            capsule.style.width = `${w.toFixed(1)}px`;
            capsule.style.height = `${h.toFixed(1)}px`;
            capsule.style.transform = `translate3d(${x.toFixed(1)}px, ${y.toFixed(1)}px, 0)`;
            capsule.style.opacity = "1";
            void capsule.offsetWidth;
            capsule.style.transition = prev || "";
        } else {
            capsule.style.width = `${w.toFixed(1)}px`;
            capsule.style.height = `${h.toFixed(1)}px`;
            capsule.style.transform = `translate3d(${x.toFixed(1)}px, ${y.toFixed(1)}px, 0)`;
            capsule.style.opacity = "1";
        }
        st.positioned = true;
        dock.setAttribute("data-nf-dock-capsule-ready", "1");
    }

    // ----------------------------------------------------------------------
    // 12. FLY-TO-CART MICRO-CELEBRATION (ARC ORB + SPRING CART BOUNCE)
    // ----------------------------------------------------------------------
    function findVisibleTarget(selector) {
        const els = Array.from(document.querySelectorAll(selector));
        for (let i = 0; i < els.length; i++) {
            const r = els[i].getBoundingClientRect();
            if (r && r.width > 8 && r.height > 8) return { el: els[i], rect: r };
        }
        return null;
    }

    function flyToCart(sourceRectOrEl, targetSelector, imgSrc) {
        const dest = findVisibleTarget(targetSelector || "#mobNav-cart");
        if (!dest) return;
        const popCart = () => {
            if (!dest.el || typeof dest.el.animate !== "function") return;
            try {
                dest.el.animate(
                    isReducedMotion()
                        ? [{ opacity: 0.72 }, { opacity: 1 }]
                        : [
                            { transform: "scale(1)" },
                            { transform: "scale(1.16)" },
                            { transform: "scale(0.95)" },
                            { transform: "scale(1)" }
                        ],
                    {
                        duration: isReducedMotion() ? 160 : 340,
                        easing: "cubic-bezier(0.34, 1.48, 0.64, 1)",
                        fill: "none"
                    }
                );
            } catch (_) {}
        };

        if (isReducedMotion() || typeof Element.prototype.animate !== "function") {
            popCart();
            return;
        }

        const srcRect = sourceRectOrEl && typeof sourceRectOrEl.getBoundingClientRect === "function"
            ? sourceRectOrEl.getBoundingClientRect()
            : sourceRectOrEl;
        if (!srcRect || (srcRect.width === 0 && srcRect.height === 0)) {
            popCart();
            return;
        }

        const startX = srcRect.left + srcRect.width / 2 - 17;
        const startY = srcRect.top + srcRect.height / 2 - 17;
        const endX = dest.rect.left + dest.rect.width / 2 - 17;
        const endY = dest.rect.top + dest.rect.height / 2 - 17;
        const midX = (startX + endX) / 2;
        const midY = Math.min(startY, endY) - 52;

        const orb = document.createElement("div");
        orb.className = "nf-fly-orb";
        if (imgSrc && typeof imgSrc === "string" && !/javascript:/i.test(imgSrc)) {
            const im = document.createElement("img");
            im.src = imgSrc;
            im.alt = "";
            im.onerror = () => { im.remove(); };
            orb.appendChild(im);
        }
        document.body.appendChild(orb);

        let done = false;
        const finish = () => {
            if (done) return;
            done = true;
            if (orb.parentNode) orb.parentNode.removeChild(orb);
            popCart();
        };

        try {
            const anim = orb.animate(
                [
                    { transform: `translate3d(${Math.round(startX)}px, ${Math.round(startY)}px, 0) scale(1)`, opacity: 1 },
                    { transform: `translate3d(${Math.round(midX)}px, ${Math.round(midY)}px, 0) scale(0.84)`, opacity: 0.96, offset: 0.48 },
                    { transform: `translate3d(${Math.round(endX)}px, ${Math.round(endY)}px, 0) scale(0.32)`, opacity: 0.2 }
                ],
                {
                    duration: 420,
                    easing: "cubic-bezier(0.22, 1, 0.36, 1)",
                    fill: "forwards"
                }
            );
            anim.finished.then(finish).catch(finish);
        } catch (_) {
            finish();
        }
        setTimeout(finish, 480);
    }

    // ----------------------------------------------------------------------
    // 13. SWIPE-DOWN TO DISMISS ON MOBILE BOTTOM SHEETS
    // ----------------------------------------------------------------------
    function hasScrolledAncestor(target, boundary) {
        let cur = target;
        while (cur && cur !== boundary && cur !== document.body) {
            if (cur.scrollHeight > cur.clientHeight + 2 && cur.scrollTop > 2) {
                return true;
            }
            cur = cur.parentElement;
        }
        return false;
    }

    function installSheetSwipeDismiss() {
        // Inject subtle grabber on mobile [data-nf-sheet] modals that lack one
        document.querySelectorAll("[data-nf-sheet]").forEach((panel) => {
            if (!panel.querySelector(".nf-sheet-grabber")) {
                const grab = document.createElement("div");
                grab.className = "nf-sheet-grabber";
                grab.setAttribute("aria-hidden", "true");
                panel.insertBefore(grab, panel.firstChild);
            }
        });

        let drag = null;

        document.addEventListener("touchstart", (e) => {
            if (window.innerWidth > 768 || !e.touches || e.touches.length !== 1) return;
            const modal = e.target && e.target.closest ? e.target.closest("[data-nf-swipe-close], .nf-mode-quicksheet") : null;
            if (!modal || modal.classList.contains("hidden") || modal.getAttribute("data-nf-closing") === "1") return;
            // On #customerItemModal, ONLY swipe-dismiss in quicksheet mode (not full-page detail)
            if (modal.id === "customerItemModal" && !modal.classList.contains("nf-mode-quicksheet")) return;

            const panel = getModalPanel(modal);
            if (!panel || hasScrolledAncestor(e.target, panel)) return;

            drag = {
                modal,
                panel,
                scrim: modal.querySelector(":scope > .nf-modal-scrim"),
                startY: e.touches[0].clientY,
                startX: e.touches[0].clientX,
                startAt: Date.now(),
                dy: 0,
                ratio: 1,
                locked: false,
                aborted: false
            };
        }, { passive: true });

        document.addEventListener("touchmove", (e) => {
            if (!drag || drag.aborted || !e.touches || e.touches.length !== 1) return;
            const curY = e.touches[0].clientY;
            const curX = e.touches[0].clientX;
            const rawDy = curY - drag.startY;
            const rawDx = curX - drag.startX;

            if (!drag.locked) {
                if (Math.abs(rawDx) > Math.abs(rawDy) && Math.abs(rawDx) > 8) {
                    drag.aborted = true;
                    return;
                }
                if (rawDy < 8) {
                    if (rawDy < -12) drag.aborted = true;
                    return;
                }
                drag.locked = true;
                drag.panel.style.transition = "none";
                if (drag.scrim) drag.scrim.style.transition = "none";
            }

            if (drag.locked) {
                const effDy = rawDy >= 0 ? rawDy : rawDy * 0.16;
                drag.dy = effDy;
                drag.panel.style.transform = `translate3d(0, ${Math.round(effDy)}px, 0)`;
                // Continuously melt BOTH blur and tint via `.nf-modal-scrim` opacity (keeping white sheet 100% solid!)
                const ratio = Math.max(0.05, Math.min(1, 1 - Math.max(0, effDy) / 360));
                drag.ratio = ratio;
                if (drag.scrim) {
                    drag.scrim.style.opacity = ratio.toFixed(3);
                }
            }
        }, { passive: true });

        const finishSwipe = () => {
            if (!drag) return;
            const d = drag;
            drag = null;
            if (!d.locked) return;

            const dt = Math.max(16, Date.now() - d.startAt);
            const vy = d.dy / dt;
            const shouldDismiss = d.dy > 85 || vy > 0.55;

            if (shouldDismiss) {
                const startOpacity = typeof d.ratio === "number" ? d.ratio : 0.7;
                d.panel.style.transition = "";
                d.panel.style.transform = "";
                if (d.scrim) {
                    d.scrim.style.transition = "";
                    d.scrim.style.opacity = "";
                }
                closeModal(d.modal, null, { fromY: Math.max(1, Math.round(d.dy)), fromOpacity: startOpacity });
            } else {
                d.panel.style.transition = "transform 360ms cubic-bezier(0.22, 1, 0.36, 1)";
                d.panel.style.transform = "translate3d(0, 0, 0)";
                if (d.scrim) {
                    d.scrim.style.transition = "opacity 300ms cubic-bezier(0.22, 1, 0.36, 1)";
                    d.scrim.style.opacity = "1";
                }
                setTimeout(() => {
                    d.panel.style.transition = "";
                    d.panel.style.transform = "";
                    if (d.scrim) {
                        d.scrim.style.transition = "";
                        d.scrim.style.opacity = "";
                    }
                }, 380);
            }
        };

        document.addEventListener("touchend", finishSwipe, { passive: true });
        document.addEventListener("touchcancel", finishSwipe, { passive: true });
    }

    function initMotionEngine() {
        syncReducedMotionUI();
        installModalObserver();
        installSmoothInlineCloseInterceptor();
        initSegmentedPills();
        installSheetSwipeDismiss();
        observeRollingNumbers("[data-nf-roll]");
        document.querySelectorAll("[data-nf-stagger]").forEach((el) => {
            observeStaggerContainers(el);
            applyStagger(el);
        });
        const syncAllDocks = () => {
            document.querySelectorAll(".nf-alan-dock-pill, #staffBottomDockGrid, #officeMobileDock > div").forEach((d) => syncDockPill(d, null, true));
            if (window.innerWidth < 768) {
                const posDock = document.querySelector("#adminView > div:first-child nav");
                if (posDock) syncDockPill(posDock, null, true);
            }
        };
        syncAllDocks();
        setTimeout(syncAllDocks, 120);
        window.addEventListener("load", syncAllDocks);
        initBlurUpImages();
    }

    if (document.readyState === "loading") {
        document.addEventListener("DOMContentLoaded", initMotionEngine);
    } else {
        initMotionEngine();
    }

    window.nfMotion = {
        __version: "v164.2",
        whenReady,
        isReducedMotion,
        setReducedMotion,
        toggleReducedMotion,
        syncReducedMotionUI,
        getRecentClickedBtn,
        morphStart,
        morphFinish,
        runButtonAction,
        wrapObjectMethods,
        showStatusPill,
        hideStatusPill,
        openModal,
        closeModal,
        openSubpage,
        closeSubpage,
        animatePanel,
        animateDockTab,
        animatePresentationEntrance,
        animateDockSwitch,
        animatePartialList,
        buildSkeletonRowsHtml,
        applyStagger,
        armStagger,
        observeStaggerContainers,
        animateLayout,
        viewTransition,
        observeRollingNumbers,
        rollElementValue,
        resetRoll,
        syncSegmentedPills,
        syncDockPill,
        spawnTapRing,
        prewarmModal,
        flyHeroToModal,
        flyToCart
    };
})();
