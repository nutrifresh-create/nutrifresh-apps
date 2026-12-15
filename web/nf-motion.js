/* ==========================================================================
   NUTRIFRESH MOTION & ACTION FEEDBACK ENGINE (v161.2)
   Silky, unhurried, 60fps GPU-composited motion across Web & Android APK.
   Zero external dependencies, 100% offline-safe, zero layout-thrash.
   ========================================================================== */
(function () {
    "use strict";
    if (window.nfMotion && window.nfMotion.__version === "v161.2") return;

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
    // 01. SHARED ELEMENT & SILKY GPU MODAL ENTRY/EXIT (ZERO 1-FRAME FLASH!)
    // ----------------------------------------------------------------------
    const MOBILE_DOCK_ROOT_IDS = new Set(["parcelPreOrderModal", "customerOrdersModal", "memberModal"]);

    function isMobileDockRootModal(modalEl) {
        return !!(modalEl && modalEl.id && MOBILE_DOCK_ROOT_IDS.has(modalEl.id) && window.innerWidth < 768);
    }

    function animateDockTab(elOrId) {
        const el = typeof elOrId === "string" ? document.getElementById(elOrId) : elOrId;
        if (!el || isReducedMotion()) return;
        if (typeof el.animate === "function") {
            try {
                el.animate(
                    [
                        { opacity: 0, transform: "translate3d(0, 10px, 0)" },
                        { opacity: 1, transform: "translate3d(0, 0, 0)" }
                    ],
                    { duration: 320, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "none" }
                );
                return;
            } catch (_) {}
        }
        el.classList.remove("nf-dock-tab-enter");
        el.classList.add("nf-dock-tab-enter");
    }

    function animateModalSharedEntry(modalEl) {
        if (!modalEl || isReducedMotion()) return;
        if (modalEl.id && /splash|authgate/i.test(modalEl.id)) return;
        const now = Date.now();
        if (modalEl._nfLastEntryAt && (now - modalEl._nfLastEntryAt) < 90) return;
        modalEl._nfLastEntryAt = now;

        const panel = modalEl.querySelector(":scope > .off-modal-panel, :scope > div");
        if (!panel) return;
        const pRect = panel.getBoundingClientRect();
        if (!pRect || pRect.width < 40 || pRect.height < 40) return;

        // 0. MOBILE PERMANENT BOTTOM-DOCK ROOT TABS (Parsel / Pesanan / Member):
        //    Silky in-place cross-glide beneath the persistent bottom dock — ZERO backdrop flash!
        if (isMobileDockRootModal(modalEl)) {
            animateDockTab(panel);
            return;
        }

        // 1. QUICK-ADD BOTTOM SHEET (.nf-mode-quicksheet): Unhurried silky slide UP from bottom!
        //    Animate backdrop alpha only (NOT container opacity) so sheet stays 100% solid opaque!
        if (modalEl.classList.contains("nf-mode-quicksheet") && typeof panel.animate === "function") {
            try {
                if (typeof modalEl.animate === "function") {
                    modalEl.animate(
                        [{ backgroundColor: "rgba(0, 0, 0, 0)" }, { backgroundColor: "rgba(0, 0, 0, 0.58)" }],
                        { duration: 300, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "none" }
                    );
                }
                panel.animate(
                    [
                        { transform: "translate3d(0, 100%, 0)" },
                        { transform: "translate3d(0, 0, 0)" }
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

        // 2. FULL-PAGE SCREENS (.nf-fullpage-modal / .nf-mode-fullpage):
        //    When a Hero Photo flight is active, flyHeroToModal choreographs the panel & text bloom!
        if ((modalEl.classList.contains("nf-fullpage-modal") || modalEl.classList.contains("nf-mode-fullpage")) && typeof panel.animate === "function") {
            if (modalEl.dataset.nfHeroActive === "1") {
                return;
            }
            try {
                if (typeof modalEl.animate === "function") {
                    modalEl.animate(
                        [{ opacity: 0 }, { opacity: 1 }],
                        { duration: 280, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "none" }
                    );
                }
                panel.animate(
                    [
                        { opacity: 0, transform: "translate3d(0, 22px, 0) scale(0.985)" },
                        { opacity: 1, transform: "translate3d(0, 0, 0) scale(1)" }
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

        // 3. STANDARD DIALOGS / POP-UPS: Calm, refined backdrop fade + soft scale-glide!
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

            // Subtle directional origin nudge (clamped gently so dialogs never fly violently from corners)
            const dx = Math.max(-44, Math.min(44, (trCx - pCx) * 0.22));
            const dy = Math.max(-48, Math.min(48, (trCy - pCy) * 0.22)) + 14;

            try {
                panel.animate(
                    [
                        {
                            opacity: 0,
                            transform: `translate3d(${Math.round(dx)}px, ${Math.round(dy)}px, 0) scale(0.945)`
                        },
                        {
                            opacity: 1,
                            transform: "translate3d(0, 0, 0) scale(1)"
                        }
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

        if (typeof panel.animate === "function") {
            try {
                panel.animate(
                    [
                        { opacity: 0, transform: "translate3d(0, 18px, 0) scale(0.955)" },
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
        // Synchronous before paint -> ZERO 1-frame resting-position flash!
        animateModalSharedEntry(el);
    }

    function closeModal(elOrId, onDone, opts = {}) {
        const el = typeof elOrId === "string" ? document.getElementById(elOrId) : elOrId;
        if (!el) return;
        if (el.classList.contains("hidden")) {
            if (typeof onDone === "function") onDone();
            return;
        }
        cancelModalAnims(el);
        delete el.dataset.nfHeroActive;
        document.querySelectorAll(".nf-hero-clone").forEach((n) => n.remove());
        const heroEl = el.querySelector("#custModalFullHeroImg");
        if (heroEl) heroEl.style.opacity = "";
        const badgeEl = el.querySelector("#custModalHeroLogoBadge");
        if (badgeEl) badgeEl.style.opacity = "";
        const panel = el.querySelector(":scope > .off-modal-panel, :scope > div");
        if (isReducedMotion() || typeof el.animate !== "function" || !panel) {
            el.removeAttribute("data-nf-closing");
            el.classList.add("hidden");
            if (typeof onDone === "function") onDone();
            return;
        }

        el.classList.add("nf-modal-animated");
        el.setAttribute("data-nf-closing", "1");

        const fromY = Number(opts && opts.fromY) > 0 ? Math.round(Number(opts.fromY)) : 0;
        const fromAlpha = (opts && typeof opts.fromAlpha === "number") ? opts.fromAlpha : 0.58;
        const isQuickSheet = el.classList.contains("nf-mode-quicksheet") || fromY > 0;
        const isFullPage = !fromY && (el.classList.contains("nf-fullpage-modal") || el.classList.contains("nf-mode-fullpage"));
        const dur = fromY > 0 ? 230 : (isQuickSheet ? 290 : (isFullPage ? 300 : 250));
        const anims = [];

        try {
            if (isQuickSheet) {
                anims.push(el.animate(
                    [{ backgroundColor: `rgba(0, 0, 0, ${fromAlpha.toFixed(3)})` }, { backgroundColor: "rgba(0, 0, 0, 0)" }],
                    { duration: dur, easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                ));
                anims.push(panel.animate(
                    [{ transform: `translate3d(0, ${fromY}px, 0)` }, { transform: "translate3d(0, 100%, 0)" }],
                    { duration: dur, easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                ));
            } else if (isFullPage) {
                // Silky shared-axis zoom-fade dissolve (zero abrupt guillotine drop!)
                anims.push(el.animate(
                    [{ opacity: 1 }, { opacity: 0 }],
                    { duration: Math.max(240, dur - 20), easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                ));
                anims.push(panel.animate(
                    [
                        { opacity: 1, transform: "translate3d(0, 0, 0) scale(1)" },
                        { opacity: 0, transform: "translate3d(0, 24px, 0) scale(0.97)" }
                    ],
                    { duration: dur, easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                ));
            } else {
                anims.push(el.animate(
                    [{ opacity: 1 }, { opacity: 0 }],
                    { duration: dur, easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                ));
                anims.push(panel.animate(
                    [
                        { opacity: 1, transform: "translate3d(0, 0, 0) scale(1)" },
                        { opacity: 0, transform: "translate3d(0, 12px, 0) scale(0.96)" }
                    ],
                    { duration: dur, easing: "cubic-bezier(0.32, 0.72, 0, 1)", fill: "forwards" }
                ));
            }
        } catch (_) {}

        el._nfExitAnims = anims;
        let finished = false;
        const finishClose = () => {
            if (finished) return;
            finished = true;
            if (el.getAttribute("data-nf-closing") === "1") {
                // Hide element FIRST while WAAPI `fill: forwards` holds final frame -> ZERO bounce-back!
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
        el._nfCloseTimer = setTimeout(finishClose, dur + 70);
    }

    function animatePanel(elOrId, isDrill = false) {
        const el = typeof elOrId === "string" ? document.getElementById(elOrId) : elOrId;
        if (!el || isReducedMotion()) return;
        if (typeof el.animate === "function") {
            try {
                el.animate(
                    isDrill
                        ? [
                            { opacity: 0, transform: "translate3d(20px, 0, 0)" },
                            { opacity: 1, transform: "translate3d(0, 0, 0)" }
                        ]
                        : [
                            { opacity: 0, transform: "translate3d(0, 12px, 0)" },
                            { opacity: 1, transform: "translate3d(0, 0, 0)" }
                        ],
                    { duration: isDrill ? 360 : 340, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "none" }
                );
                return;
            } catch (_) {}
        }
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
                    // Run synchronously inside MutationObserver microtask (BEFORE browser paint) -> ZERO 1-frame flash!
                    if (!el.hasAttribute("data-nf-closing") && !el.classList.contains("hidden")) {
                        animateModalSharedEntry(el);
                    }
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
                if (!pill) {
                    pill = document.createElement("span");
                    pill.className = "nf-seg-pill";
                    pill.setAttribute("aria-hidden", "true");
                    container.insertBefore(pill, container.firstChild);
                }
                const btns = Array.from(container.children).filter(
                    (el) => el !== pill && el.tagName === "BUTTON" && !el.classList.contains("hidden") && el.offsetWidth > 0
                );
                if (!btns.length || container.offsetWidth === 0 || container.offsetHeight === 0) {
                    pill.style.opacity = "0";
                    container.removeAttribute("data-nf-seg-ready");
                    return;
                }
                const active = detectActiveSegBtn(btns);
                if (!active) {
                    pill.style.opacity = "0";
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

                const cRect = container.getBoundingClientRect();
                const aRect = active.getBoundingClientRect();
                const x = (aRect.left - cRect.left) + (container.scrollLeft || 0) - (container.clientLeft || 0);
                const y = (aRect.top - cRect.top) + (container.scrollTop || 0) - (container.clientTop || 0);
                const w = aRect.width;
                const h = aRect.height;
                const rad = window.getComputedStyle(active).borderRadius || "9999px";

                if (instant || isReducedMotion() || !st.positioned) {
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
    // 11. TRUE SHARED-ELEMENT HERO PHOTO FLIGHT (100% GPU TRANSFORM, 60FPS!)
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
        if (isReducedMotion() || !targetImgEl || typeof Element.prototype.animate !== "function") {
            clearFlags();
            return;
        }
        const srcRect = sourceRectOrEl && typeof sourceRectOrEl.getBoundingClientRect === "function"
            ? sourceRectOrEl.getBoundingClientRect()
            : sourceRectOrEl;
        if (!srcRect || srcRect.width < 20 || srcRect.height < 20) {
            clearFlags();
            return;
        }

        // Remove any lingering hero clone from rapid consecutive taps
        document.querySelectorAll(".nf-hero-clone").forEach((n) => n.remove());

        // Measure resting target rect SYNCHRONOUSLY while panel is anchored at exact (0, 0)
        const dstRect = targetImgEl.getBoundingClientRect();
        if (!dstRect || dstRect.width < 40 || dstRect.height < 40) {
            clearFlags();
            return;
        }
        const imgSrc = targetImgEl.currentSrc || targetImgEl.src || fallbackSrc;
        if (!imgSrc) {
            clearFlags();
            return;
        }

        targetImgEl.style.opacity = "0";
        if (badgeEl) badgeEl.style.opacity = "0";

        // Smoothly bloom the detail page surface & stagger-glide text AFTER takeoff -> ZERO text clash behind flying photo!
        if (modalEl) {
            const panel = modalEl.querySelector(":scope > div");
            if (panel && typeof panel.animate === "function") {
                try {
                    panel.animate(
                        [{ opacity: 0 }, { opacity: 1 }],
                        { duration: 260, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "none" }
                    );
                } catch (_) {}
            }
            const bodyBlocks = modalEl.querySelectorAll("#custItemScrollBody > div:not(.nf-fullpage-only), #custItemScrollBody > .nf-fullpage-only > div:last-child");
            bodyBlocks.forEach((blk) => {
                try {
                    blk.animate(
                        [
                            { opacity: 0, transform: "translate3d(0, 18px, 0)" },
                            { opacity: 1, transform: "translate3d(0, 0, 0)" }
                        ],
                        { duration: 340, delay: 80, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "backwards" }
                    );
                } catch (_) {}
            });
        }

        // Size clone to FINAL dstRect and animate ONLY GPU `transform` (zero layout/width/height/boxShadow thrashing on Android WebView!)
        const dx = srcRect.left - dstRect.left;
        const dy = srcRect.top - dstRect.top;
        const sx = Math.max(0.15, srcRect.width / dstRect.width);
        const sy = Math.max(0.15, srcRect.height / dstRect.height);

        const clone = document.createElement("img");
        clone.src = imgSrc;
        clone.alt = "";
        clone.className = "nf-hero-clone";
        clone.style.left = `${Math.round(dstRect.left)}px`;
        clone.style.top = `${Math.round(dstRect.top)}px`;
        clone.style.width = `${Math.round(dstRect.width)}px`;
        clone.style.height = `${Math.round(dstRect.height)}px`;
        clone.style.borderRadius = "0px";
        clone.style.transform = `translate3d(${dx.toFixed(1)}px, ${dy.toFixed(1)}px, 0) scale(${sx.toFixed(4)}, ${sy.toFixed(4)})`;
        document.body.appendChild(clone);

        let cleaned = false;
        const cleanup = () => {
            if (cleaned) return;
            cleaned = true;
            // Reveal real hero image underneath the pixel-identical clone FIRST, then remove clone next frame -> 0.0% flicker!
            targetImgEl.style.opacity = "";
            if (badgeEl) {
                badgeEl.style.transition = "opacity 220ms ease-out";
                badgeEl.style.opacity = "";
                setTimeout(() => { if (badgeEl) badgeEl.style.transition = ""; }, 240);
            }
            requestAnimationFrame(() => {
                if (clone.parentNode) clone.parentNode.removeChild(clone);
                if (modalEl) delete modalEl.dataset.nfHeroActive;
            });
        };

        try {
            const anim = clone.animate(
                [
                    { transform: `translate3d(${dx.toFixed(1)}px, ${dy.toFixed(1)}px, 0) scale(${sx.toFixed(4)}, ${sy.toFixed(4)})` },
                    { transform: "translate3d(0, 0, 0) scale(1, 1)" }
                ],
                {
                    duration: 380,
                    easing: "cubic-bezier(0.22, 1, 0.36, 1)",
                    fill: "forwards"
                }
            );
            anim.finished.then(cleanup).catch(cleanup);
        } catch (_) {
            cleanup();
        }
        setTimeout(cleanup, 460);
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
            dock.removeAttribute("data-nf-dock-capsule-ready");
            return;
        }
        const dRect = dock.getBoundingClientRect();
        const bRect = activeBtn.getBoundingClientRect();
        const x = (bRect.left - dRect.left) + (dock.scrollLeft || 0) - (dock.clientLeft || 0);
        const y = (bRect.top - dRect.top) + (dock.scrollTop || 0) - (dock.clientTop || 0);
        const w = bRect.width;
        const h = bRect.height;

        if (instant || isReducedMotion() || !st.positioned) {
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

            const panel = modal.querySelector(":scope > .off-modal-panel, :scope > div");
            if (!panel || hasScrolledAncestor(e.target, panel)) return;

            drag = {
                modal,
                panel,
                startY: e.touches[0].clientY,
                startX: e.touches[0].clientX,
                startAt: Date.now(),
                dy: 0,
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
            }

            if (drag.locked) {
                const effDy = rawDy >= 0 ? rawDy : rawDy * 0.16;
                drag.dy = effDy;
                drag.panel.style.transform = `translate3d(0, ${Math.round(effDy)}px, 0)`;
                // Dim ONLY the backdrop background alpha (NEVER container opacity, keeping white sheet 100% solid!)
                const alpha = Math.max(0.10, 0.60 * (1 - Math.max(0, effDy) / 420));
                drag.alpha = alpha;
                drag.modal.style.backgroundColor = `rgba(0, 0, 0, ${alpha.toFixed(3)})`;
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
                const startAlpha = typeof d.alpha === "number" ? d.alpha : 0.4;
                d.panel.style.transition = "";
                d.modal.style.backgroundColor = "";
                d.panel.style.transform = "";
                closeModal(d.modal, null, { fromY: Math.max(1, Math.round(d.dy)), fromAlpha: startAlpha });
            } else {
                d.modal.style.transition = "background-color 240ms ease-out";
                d.panel.style.transition = "transform 360ms cubic-bezier(0.22, 1, 0.36, 1)";
                d.modal.style.backgroundColor = "";
                d.panel.style.transform = "translate3d(0, 0, 0)";
                setTimeout(() => {
                    d.modal.style.transition = "";
                    d.panel.style.transition = "";
                    d.panel.style.transform = "";
                }, 380);
            }
        };

        document.addEventListener("touchend", finishSwipe, { passive: true });
        document.addEventListener("touchcancel", finishSwipe, { passive: true });
    }

    function initMotionEngine() {
        syncReducedMotionUI();
        installModalObserver();
        initSegmentedPills();
        installSheetSwipeDismiss();
        observeRollingNumbers("[data-nf-roll]");
        document.querySelectorAll("[data-nf-stagger]").forEach((el) => {
            observeStaggerContainers(el);
            applyStagger(el);
        });
        const syncAllDocks = () => {
            document.querySelectorAll(".nf-alan-dock-pill").forEach((d) => syncDockPill(d, null, true));
        };
        syncAllDocks();
        setTimeout(syncAllDocks, 120);
        window.addEventListener("load", syncAllDocks);
    }

    if (document.readyState === "loading") {
        document.addEventListener("DOMContentLoaded", initMotionEngine);
    } else {
        initMotionEngine();
    }

    window.nfMotion = {
        __version: "v161.2",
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
        animateDockTab,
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
        flyHeroToModal,
        flyToCart
    };
})();
