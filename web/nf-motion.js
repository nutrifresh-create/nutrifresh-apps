/* ==========================================================================
   NUTRIFRESH MOTION & ACTION FEEDBACK ENGINE (v160.26)
   Silky, unhurried, unmistakable motion + guaranteed async module binding.
   Zero external dependencies, 100% offline-safe, compositor-first.
   ========================================================================== */
(function () {
    "use strict";
    if (window.nfMotion && window.nfMotion.__version === "v160.26") return;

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
    let lastTriggerRect = null;
    let lastTriggerAt = 0;
    let lastClickedBtn = null;
    let lastClickedBtnAt = 0;

    function captureTrigger(target) {
        if (!target || typeof target.closest !== "function") return;
        const trigger = target.closest(
            "button, a, [role='button'], [onclick], .nf-card-trigger, .pos-set-nav-btn, .off-menu-row"
        );
        if (!trigger) return;
        const now = Date.now();
        try {
            const r = trigger.getBoundingClientRect();
            if (r && r.width > 4 && r.height > 4) {
                lastTriggerRect = {
                    left: r.left,
                    top: r.top,
                    width: r.width,
                    height: r.height
                };
                lastTriggerAt = now;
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

    document.addEventListener("pointerdown", (e) => captureTrigger(e.target), { capture: true, passive: true });
    document.addEventListener("click", (e) => {
        captureTrigger(e.target);
        const btn = e.target && typeof e.target.closest === "function" ? e.target.closest("button") : null;
        if (btn && !btn.disabled && !isReducedMotion()) {
            if (!btn.hasAttribute("data-nf-morph")) {
                btn.classList.remove("nf-tap-pulse");
                void btn.offsetWidth;
                btn.classList.add("nf-tap-pulse");
                setTimeout(() => btn.classList.remove("nf-tap-pulse"), 440);
            }
        }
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
    // 01. SHARED ELEMENT (420ms) + 07. EXIT ANIMATION (260ms)
    // ----------------------------------------------------------------------
    function animateModalSharedEntry(modalEl) {
        if (!modalEl || isReducedMotion()) return;
        if (modalEl.id && /splash|authgate/i.test(modalEl.id)) return;
        const panel = modalEl.querySelector(":scope > .off-modal-panel, :scope > div");
        if (!panel) return;
        const pRect = panel.getBoundingClientRect();
        if (!pRect || pRect.width < 40 || pRect.height < 40) return;

        // 1. QUICK-ADD BOTTOM SHEET (.nf-mode-quicksheet): Native silky slide UP from bottom!
        if (modalEl.classList.contains("nf-mode-quicksheet") && typeof panel.animate === "function") {
            try {
                if (typeof modalEl.animate === "function") {
                    modalEl.animate([{ opacity: 0 }, { opacity: 1 }], {
                        duration: 260,
                        easing: "cubic-bezier(0.22, 1, 0.36, 1)",
                        fill: "none"
                    });
                }
                panel.animate(
                    [
                        { transform: "translate3d(0, 100%, 0)" },
                        { transform: "translate3d(0, 0, 0)" }
                    ],
                    {
                        duration: 360,
                        easing: "cubic-bezier(0.22, 1, 0.36, 1)",
                        fill: "none"
                    }
                );
                return;
            } catch (_) {}
        }

        // 2. FULL-PAGE SCREENS (.nf-fullpage-modal / .nf-mode-fullpage):
        //    Solid opaque smooth slide-up (zero transparent double-text ghosting!)
        if ((modalEl.classList.contains("nf-fullpage-modal") || modalEl.classList.contains("nf-mode-fullpage")) && typeof panel.animate === "function") {
            try {
                panel.animate(
                    [
                        { transform: "translate3d(0, 42px, 0) scale(0.985)", opacity: 0.92 },
                        { transform: "translate3d(0, 0, 0) scale(1)", opacity: 1 }
                    ],
                    {
                        duration: 320,
                        easing: "cubic-bezier(0.22, 1, 0.36, 1)",
                        fill: "none"
                    }
                );
                return;
            } catch (_) {}
        }

        // 3. STANDARD DIALOGS / POP-UPS: Smooth backdrop fade + Shared Element FLIP grow from trigger!
        if (typeof modalEl.animate === "function") {
            try {
                modalEl.animate([{ opacity: 0 }, { opacity: 1 }], {
                    duration: 280,
                    easing: "cubic-bezier(0.22, 1, 0.36, 1)",
                    fill: "none"
                });
            } catch (_) {}
        }

        const hasFreshTrigger = lastTriggerRect && (Date.now() - lastTriggerAt <= 700);
        if (hasFreshTrigger && typeof panel.animate === "function") {
            const tr = lastTriggerRect;
            const trCx = tr.left + tr.width / 2;
            const trCy = tr.top + tr.height / 2;
            const pCx = pRect.left + pRect.width / 2;
            const pCy = pRect.top + pRect.height / 2;

            const dx = Math.max(-220, Math.min(220, trCx - pCx));
            const dy = Math.max(-280, Math.min(280, trCy - pCy));
            const sx = Math.max(0.68, Math.min(0.92, tr.width / pRect.width));
            const sy = Math.max(0.68, Math.min(0.92, tr.height / pRect.height));
            const startScale = Math.max(0.76, Math.min(0.90, (sx + sy) / 2));

            try {
                panel.animate(
                    [
                        {
                            opacity: 0,
                            transform: `translate3d(${Math.round(dx * 0.52)}px, ${Math.round(dy * 0.52)}px, 0) scale(${startScale.toFixed(3)})`
                        },
                        {
                            opacity: 1,
                            transform: "translate3d(0, 0, 0) scale(1)"
                        }
                    ],
                    {
                        duration: 380,
                        easing: "cubic-bezier(0.22, 1, 0.36, 1)",
                        fill: "none"
                    }
                );
                return;
            } catch (_) {}
        }

        if (typeof panel.animate === "function") {
            try {
                panel.animate(
                    [
                        { opacity: 0, transform: "translate3d(0, 26px, 0) scale(0.94)" },
                        { opacity: 1, transform: "translate3d(0, 0, 0) scale(1)" }
                    ],
                    { duration: 360, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "none" }
                );
            } catch (_) {}
        }
    }

    function cancelModalAnims(el) {
        if (!el) return;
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
        requestAnimationFrame(() => animateModalSharedEntry(el));
    }

    function closeModal(elOrId, onDone) {
        const el = typeof elOrId === "string" ? document.getElementById(elOrId) : elOrId;
        if (!el) return;
        if (el.classList.contains("hidden")) {
            if (typeof onDone === "function") onDone();
            return;
        }
        cancelModalAnims(el);
        const panel = el.querySelector(":scope > .off-modal-panel, :scope > div");
        if (isReducedMotion() || typeof el.animate !== "function" || !panel) {
            el.removeAttribute("data-nf-closing");
            el.classList.add("hidden");
            if (typeof onDone === "function") onDone();
            return;
        }

        el.classList.add("nf-modal-animated");
        el.setAttribute("data-nf-closing", "1");

        const isQuickSheet = el.classList.contains("nf-mode-quicksheet");
        const isFullPage = el.classList.contains("nf-fullpage-modal") || el.classList.contains("nf-mode-fullpage");
        const dur = isQuickSheet ? 210 : (isFullPage ? 200 : 190);
        const anims = [];

        try {
            if (isQuickSheet) {
                anims.push(el.animate([{ opacity: 1 }, { opacity: 0 }], { duration: dur, easing: "ease-out", fill: "forwards" }));
                anims.push(panel.animate(
                    [{ transform: "translate3d(0, 0, 0)" }, { transform: "translate3d(0, 100%, 0)" }],
                    { duration: dur, easing: "cubic-bezier(0.4, 0, 0.2, 1)", fill: "forwards" }
                ));
            } else if (isFullPage) {
                anims.push(panel.animate(
                    [{ transform: "translate3d(0, 0, 0)" }, { transform: "translate3d(0, 100%, 0)" }],
                    { duration: dur, easing: "cubic-bezier(0.4, 0, 0.2, 1)", fill: "forwards" }
                ));
            } else {
                anims.push(el.animate([{ opacity: 1 }, { opacity: 0 }], { duration: dur, easing: "ease-out", fill: "forwards" }));
                anims.push(panel.animate(
                    [{ opacity: 1, transform: "translate3d(0, 0, 0) scale(1)" }, { opacity: 0, transform: "translate3d(0, 18px, 0) scale(0.95)" }],
                    { duration: dur, easing: "cubic-bezier(0.4, 0, 0.2, 1)", fill: "forwards" }
                ));
            }
        } catch (_) {}

        el._nfExitAnims = anims;
        let finished = false;
        const finishClose = () => {
            if (finished) return;
            finished = true;
            if (el.getAttribute("data-nf-closing") === "1") {
                // Hide element FIRST while WAAPI `fill: forwards` still holds it at offscreen/0 opacity — ZERO bounce-back!
                el.classList.add("hidden");
                el.removeAttribute("data-nf-closing");
                cancelModalAnims(el);
                if (typeof onDone === "function") onDone();
            } else {
                cancelModalAnims(el);
            }
        };

        if (anims.length > 0) {
            Promise.allSettled(anims.map((a) => a.finished)).then(finishClose);
        }
        el._nfCloseTimer = setTimeout(finishClose, dur + 55);
    }

    function animatePanel(elOrId, isDrill = false) {
        const el = typeof elOrId === "string" ? document.getElementById(elOrId) : elOrId;
        if (!el || isReducedMotion()) return;
        const cls = isDrill ? "nf-drill-enter" : "nf-panel-enter";
        el.classList.remove("nf-panel-enter", "nf-drill-enter");
        void el.offsetWidth;
        el.classList.add(cls);
    }

    function installModalObserver() {
        if (!document.body || typeof MutationObserver === "undefined") return;
        const obs = new MutationObserver((mutations) => {
            for (let i = 0; i < mutations.length; i++) {
                const m = mutations[i];
                if (m.type !== "attributes" || m.attributeName !== "class") continue;
                const el = m.target;
                if (!el || el.nodeType !== 1) continue;
                const isModal =
                    el.classList.contains("off-modal-backdrop") ||
                    el.hasAttribute("data-nf-modal") ||
                    (el.classList.contains("fixed") && el.classList.contains("inset-0") && /modal|drawer|sheet|overlay/i.test(el.id || ""));
                if (!isModal) continue;
                const wasHidden = String(m.oldValue || "").split(/\s+/).includes("hidden");
                const isNowHidden = el.classList.contains("hidden");
                if (wasHidden && !isNowHidden) {
                    if (el.hasAttribute("data-nf-closing")) continue;
                    cancelModalAnims(el);
                    el.classList.add("nf-modal-animated");
                    requestAnimationFrame(() => {
                        if (!el.hasAttribute("data-nf-closing") && !el.classList.contains("hidden")) {
                            animateModalSharedEntry(el);
                        }
                    });
                }
            }
        });
        obs.observe(document.body, {
            subtree: true,
            attributes: true,
            attributeFilter: ["class"],
            attributeOldValue: true
        });
    }

    // ----------------------------------------------------------------------
    // 04. STAGGER — 45MS SMOOTH CASCADING REVEAL (CAPPED AT 12 ITEMS)
    // ----------------------------------------------------------------------
    function applyStagger(containerOrSel, childSelector) {
        const container = typeof containerOrSel === "string"
            ? document.querySelector(containerOrSel)
            : containerOrSel;
        if (!container) return;
        const children = childSelector
            ? Array.from(container.querySelectorAll(childSelector))
            : Array.from(container.children);
        const maxAnimated = 12;
        for (let i = 0; i < children.length && i < maxAnimated; i++) {
            const el = children[i];
            if (!el || el.nodeType !== 1) continue;
            if (!SUPPORTS_SIBLING_INDEX) {
                el.style.setProperty("--sibling-index", String(i + 1));
            }
            el.classList.remove("nf-stagger-item");
            void el.offsetWidth;
            el.classList.add("nf-stagger-item");
        }
    }

    function observeStaggerContainers(selectors) {
        if (!document.body || typeof MutationObserver === "undefined") return;
        const list = Array.isArray(selectors) ? selectors : [selectors];
        list.forEach((sel) => {
            const container = typeof sel === "string" ? document.querySelector(sel) : sel;
            if (!container || container.dataset.nfStaggerBound === "1") return;
            container.dataset.nfStaggerBound = "1";
            let rafId = 0;
            const obs = new MutationObserver((muts) => {
                let added = false;
                for (let i = 0; i < muts.length; i++) {
                    if (muts[i].addedNodes && muts[i].addedNodes.length > 0) {
                        added = true;
                        break;
                    }
                }
                if (!added) return;
                if (rafId) cancelAnimationFrame(rafId);
                rafId = requestAnimationFrame(() => {
                    rafId = 0;
                    applyStagger(container);
                });
            });
            obs.observe(container, { childList: true });
        });
    }

    // ----------------------------------------------------------------------
    // 05. LAYOUT ANIMATION (380ms SMOOTH FLIP + OPTIONAL VIEW TRANSITION)
    // ----------------------------------------------------------------------
    function animateLayout(containerOrSel, updateFn, keyAttr = "data-nf-key") {
        const container = typeof containerOrSel === "string"
            ? document.querySelector(containerOrSel)
            : containerOrSel;
        if (!container || isReducedMotion() || typeof Element.prototype.animate !== "function") {
            return updateFn();
        }
        const firstMap = new Map();
        const children = Array.from(container.children);
        children.forEach((el, idx) => {
            const key = el.getAttribute(keyAttr) || el.id || `i-${idx}`;
            firstMap.set(key, el.getBoundingClientRect());
        });

        const res = updateFn();

        requestAnimationFrame(() => {
            const nextChildren = Array.from(container.children);
            const maxFlip = Math.min(nextChildren.length, 24);
            for (let i = 0; i < maxFlip; i++) {
                const el = nextChildren[i];
                const key = el.getAttribute(keyAttr) || el.id || `i-${i}`;
                const first = firstMap.get(key);
                if (!first) continue;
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
                            duration: 380,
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
        if (isReducedMotion()) return;

        el.classList.add("nf-num-rolling");
        el.classList.remove("nf-num-tick");
        void el.offsetWidth;
        el.classList.add("nf-num-tick");

        const start = performance.now();
        const dur = 520;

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

    function initMotionEngine() {
        syncReducedMotionUI();
        installModalObserver();
        observeRollingNumbers("[data-nf-roll]");
        document.querySelectorAll("[data-nf-stagger]").forEach((el) => {
            observeStaggerContainers(el);
            applyStagger(el);
        });
    }

    if (document.readyState === "loading") {
        document.addEventListener("DOMContentLoaded", initMotionEngine);
    } else {
        initMotionEngine();
    }

    window.nfMotion = {
        __version: "v160.26",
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
        animatePanel,
        applyStagger,
        observeStaggerContainers,
        animateLayout,
        viewTransition,
        observeRollingNumbers,
        rollElementValue
    };
})();
