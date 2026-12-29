(() => {
  const I18N = {
    zh: {
      meta: {
        title: "AndroidPane — 原生轻量的 macOS Android 模拟器",
        desc: "AndroidPane 是一款面向 Apple Silicon Mac 的开源轻量 Android 模拟器客户端，使用 SwiftUI + Metal 原生开发，自动下载 Google 官方 Android Emulator。"
      },
      "nav.features": "核心特性",
      "nav.arch": "架构说明",
      "nav.shortcuts": "快捷键",
      "nav.download": "下载",
      "hero.badge": "v0.2.0 · Apple Silicon · Apache-2.0",
      "hero.title1": "把 Android 装进",
      "hero.title2": "原生 macOS 窗口",
      "hero.lead": "使用 SwiftUI + Metal 原生打造的开源轻量 Android 模拟器客户端。首次启动自动拉取 Google 官方模拟器，后台无头运行，前台流畅呈现。",
      "hero.download": "下载最新版",
      "hero.source": "查看源码",
      "hero.meta1": "macOS 15+",
      "hero.meta2": "压缩包约 10 MB",
      "hero.meta3": "无 Electron / JVM 外壳",
      "mock.tip.shot": "截屏 (⇧⌘S)",
      "mock.tip.rotate": "横竖屏切换 (⇧⌘L)",
      "mock.tip.finger": "Touch ID 指纹 (⇧⌘T)",
      "mock.tip.files": "文件传输 (⇧⌘F)",
      "mock.tip.qr": "扫描二维码 (⇧⌘K)",
      "mock.app.photos": "相册",
      "mock.app.settings": "设置",
      "mock.app.browser": "浏览器",
      "mock.search": "搜索应用或网页",
      "mock.fp.done": "Touch ID 已验证",
      "mock.panel.files": "文件传输",
      "mock.panel.drop": "拖入 APK 直接安装，或拖入图片 / 文件发送至设备",
      "mock.panel.installed": "已安装 · 24.8 MB",
      "mock.panel.saved": "已保存到 Downloads",
      "mock.panel.qr": "扫描二维码",
      "mock.panel.qrHint": "使用虚拟摄像头投喂二维码图片",
      "mock.ctrl.rotate": "切换横竖屏",
      "mock.ctrl.navOn": "底部导航栏：开",
      "mock.ctrl.navOff": "底部导航栏：关",
      "mock.ctrl.files": "文件传输侧栏",
      "mock.caption": "概念演示窗口 · 点击工具栏按钮可直接体验交互",
      "toast.shot": "截图已保存至桌面并复制到剪贴板",
      "toast.back": "已发送返回键 (⌘[)",
      "toast.home": "已回到主屏幕 (⇧⌘H)",
      "toast.recents": "已打开最近任务 (⇧⌘R)",
      "toast.rotateLand": "已切换为横屏",
      "toast.rotatePort": "已切换为竖屏",
      "spec.size": "应用压缩包体积",
      "spec.stack": "纯原生界面与画面渲染",
      "spec.arch": "专为 Apple Silicon 优化",
      "spec.license": "开源协议 · 不捆绑 SDK",
      "feat.kicker": "FEATURES",
      "feat.title": "该有的趁手能力，不多不少",
      "feat.sub": "围绕日常开发、测试与预览打磨的原生体验，告别笨重的 Electron / JVM 管理界面。",
      "feat.setup.t": "免终端引导安装",
      "feat.setup.d": "首次启动图形化下载模拟器引擎、platform-tools 与 ARM64 系统镜像（可选 Android 15 AOSP / Google Play 与 Android 16），支持进度显示、取消下载和完整错误查看。",
      "feat.win.t": "自适应设备窗口",
      "feat.win.d": "支持等比缩放，内置「文件传输」与「扫描二维码」侧栏，底部虚拟导航键可随时开关。",
      "feat.rot.t": "横竖屏切换",
      "feat.rot.d": "在竖屏与横屏之间快速切换，窗口尺寸与触控坐标自动同步映射。",
      "feat.shot.t": "原生截屏",
      "feat.shot.d": "直接抓取安卓原始高清帧，自动保存至桌面并复制到系统剪贴板。",
      "feat.clip.t": "双向剪贴板",
      "feat.clip.d": "Mac 与 Android 文本剪贴板双向同步，原生支持 ⌘V / ⌘C / ⌘X / ⌘A 快捷键。",
      "feat.touch.t": "Touch ID 虚拟指纹",
      "feat.touch.d": "通过 macOS Touch ID 本地验证后触发模拟器虚拟指纹触控，也可在设置中按需关闭验证。",
      "feat.store.kbd": "管理 ⌄",
      "feat.store.t": "便捷存储管理",
      "feat.store.d": "支持单独清理开机快照（保留已装 App 与文件），或一键重置设备数据以回收磁盘空间。",
      "arch.kicker": "ARCHITECTURE",
      "arch.title": "薄而透明，复用官方引擎",
      "arch.sub": "不魔改内核、不随包分发镜像，只把 macOS 前台交互做到干净利落。",
      "arch.n1": "SwiftUI 窗口管理 · Metal 画面呈现 · AppKit 输入与剪贴板",
      "arch.n2": "streamScreenshot · sendTouch · sendKey · streamClipboard",
      "arch.n3": "Google 官方 ARM64 镜像 · 快照保存与快速恢复",
      "arch.c1.t": "零隐私越界",
      "arch.c1.d": "虚拟摄像头走模拟器的 imagefile: 后端，不请求也不调用 Mac 物理摄像头。",
      "arch.c2.t": "快照式启停",
      "arch.c2.d": "正常停止时自动保存 default_boot 快照，下次打开即可快速回到工作现场。",
      "arch.c3.t": "本地下载管理",
      "arch.c3.d": "SDK、镜像与虚拟设备统一存放在 Application Support/AndroidPane/，卸载干净。",
      "arch.security": "安全说明：macOS Touch ID 仅作为本地验证门卫，通过后向模拟器发送 adb emu finger touch 1，真实生物识别数据不会离开 macOS。模拟器虚拟指纹不具备硬件安全芯片隔离，不建议用于高敏感交易。",
      "sc.kicker": "SHORTCUTS",
      "sc.title": "顺手的键盘操作",
      "sc.back": "返回",
      "sc.home": "主屏幕",
      "sc.recents": "最近任务",
      "sc.shot": "截屏并复制",
      "sc.rotate": "切换横屏 / 竖屏",
      "sc.finger": "Touch ID → 虚拟指纹",
      "sc.files": "开关文件传输面板",
      "sc.qr": "开关扫描二维码面板",
      "sc.settings": "设备设置",
      "sc.edit": "粘贴 / 复制 / 剪切 / 全选",
      "dl.title": "立即体验 AndroidPane",
      "dl.sub": "下载预构建的 Apple Silicon 版本，或使用本地 Xcode 从源码一键编译安装。",
      "dl.release": "前往 GitHub Releases 下载",
      "dl.readme": "阅读文档",
      "dl.gatekeeper": "未公证的本地 / ad-hoc 构建首次打开如被 macOS 拦截，请前往「系统设置 → 隐私与安全性」点击「仍要打开」。",
      "dl.buildLabel": "从源码编译",
      "dl.copy": "复制命令",
      "dl.copied": "已复制",
      "req.chip": "Apple Silicon (arm64)",
      "req.os": "macOS 15+",
      "req.xcode": "完整版 Xcode 16+",
      "req.disk": "约 8 GB 可用空间",
      "footer.attr": "Android 是 Google LLC 的商标。AndroidPane 为独立开源项目，与 Google 无隶属关系。应用图标中的 Android 小机器人轮廓修改自 Google 创作并共享的作品，遵循 Creative Commons 3.0 Attribution License。",
      readmeHref: "https://github.com/ChenZengQing/AndroidPane/blob/main/README.zh-CN.md"
    },
    en: {
      meta: {
        title: "AndroidPane — Lightweight Native Android Emulator for macOS",
        desc: "A lightweight, open-source Android emulator GUI for Apple Silicon Macs built natively with SwiftUI and Metal, powered by Google's official Android Emulator."
      },
      "nav.features": "Features",
      "nav.arch": "Architecture",
      "nav.shortcuts": "Shortcuts",
      "nav.download": "Download",
      "hero.badge": "v0.2.0 · Apple Silicon · Apache-2.0",
      "hero.title1": "Android inside a",
      "hero.title2": "native macOS pane",
      "hero.lead": "A lightweight, open-source Android emulator GUI built with SwiftUI and Metal. Downloads Google's official emulator on first launch, runs headless, and renders smoothly in a native window.",
      "hero.download": "Download Latest",
      "hero.source": "View Source",
      "hero.meta1": "macOS 15+",
      "hero.meta2": "~10 MB zipped",
      "hero.meta3": "No Electron or JVM shell",
      "mock.tip.shot": "Screenshot (⇧⌘S)",
      "mock.tip.rotate": "Toggle orientation (⇧⌘L)",
      "mock.tip.finger": "Touch ID fingerprint (⇧⌘T)",
      "mock.tip.files": "File transfer (⇧⌘F)",
      "mock.tip.qr": "Scan QR (⇧⌘K)",
      "mock.app.photos": "Photos",
      "mock.app.settings": "Settings",
      "mock.app.browser": "Browser",
      "mock.search": "Search apps or web",
      "mock.fp.done": "Touch ID verified",
      "mock.panel.files": "File Transfer",
      "mock.panel.drop": "Drop an APK to install, or drop images and files to send to the device",
      "mock.panel.installed": "Installed · 24.8 MB",
      "mock.panel.saved": "Saved to Downloads",
      "mock.panel.qr": "Scan QR",
      "mock.panel.qrHint": "Feed a QR image via the virtual camera",
      "mock.ctrl.rotate": "Rotate",
      "mock.ctrl.navOn": "Nav Bar: On",
      "mock.ctrl.navOff": "Nav Bar: Off",
      "mock.ctrl.files": "File Panel",
      "mock.caption": "Interactive concept window · Click toolbar icons to preview",
      "toast.shot": "Saved to Desktop and copied to clipboard",
      "toast.back": "Sent Back key (⌘[)",
      "toast.home": "Sent Home key (⇧⌘H)",
      "toast.recents": "Sent Recents key (⇧⌘R)",
      "toast.rotateLand": "Switched to landscape",
      "toast.rotatePort": "Switched to portrait",
      "spec.size": "Zipped app size",
      "spec.stack": "Native UI & Metal rendering",
      "spec.arch": "Built for Apple Silicon",
      "spec.license": "Open source · No bundled SDK",
      "feat.kicker": "FEATURES",
      "feat.title": "Everything you reach for, nothing bloated",
      "feat.sub": "Focused native ergonomics for daily testing and previews without a heavy Electron or JVM wrapper.",
      "feat.setup.t": "No-terminal setup",
      "feat.setup.d": "Guided download of the emulator engine, platform-tools, and ARM64 system images (Android 15 AOSP / Google Play and Android 16) with progress, cancellation, and full error logs.",
      "feat.win.t": "Adaptive device window",
      "feat.win.d": "Proportional resizing, integrated File Transfer and Scan QR side panels, and a toggleable bottom navigation bar.",
      "feat.rot.t": "Orientation toggle",
      "feat.rot.d": "Switches cleanly between portrait and landscape with automatic window reshaping and touch coordinate mapping.",
      "feat.shot.t": "Native screenshots",
      "feat.shot.d": "Captures the original guest frame directly to your Desktop and clipboard.",
      "feat.clip.t": "Bidirectional clipboard",
      "feat.clip.d": "Automatic Mac ↔ Android text clipboard sync with native ⌘V / ⌘C / ⌘X / ⌘A shortcuts.",
      "feat.touch.t": "Touch ID fingerprint",
      "feat.touch.d": "Gates emulator virtual fingerprint touches behind macOS Touch ID, with a toggle in Settings.",
      "feat.store.kbd": "Manage ⌄",
      "feat.store.t": "Storage management",
      "feat.store.d": "Clear saved Quick Boot snapshots while keeping apps and files, or factory-reset a device to reclaim space.",
      "arch.kicker": "ARCHITECTURE",
      "arch.title": "Thin, transparent, built on the official engine",
      "arch.sub": "No custom kernel forks or redistributed images — just a crisp macOS front end.",
      "arch.n1": "SwiftUI window chrome · Metal rendering · AppKit input & clipboard",
      "arch.n2": "streamScreenshot · sendTouch · sendKey · streamClipboard",
      "arch.n3": "Official Google ARM64 images · Snapshot save & quick resume",
      "arch.c1.t": "Privacy-first camera",
      "arch.c1.d": "The virtual camera uses the emulator's imagefile: backend without accessing your Mac's camera.",
      "arch.c2.t": "Snapshot resume",
      "arch.c2.d": "Clean stops save the default_boot snapshot so the next launch picks right back up.",
      "arch.c3.t": "Self-contained storage",
      "arch.c3.d": "SDK, images, and devices live inside Application Support/AndroidPane/ for clean removal.",
      "arch.security": "Security note: macOS Touch ID acts only as a local gate before sending adb emu finger touch 1 to the emulator; real biometric data never leaves macOS. Emulator virtual fingerprints are not hardware-backed and should not be relied on for sensitive transactions.",
      "sc.kicker": "SHORTCUTS",
      "sc.title": "Keyboard-friendly controls",
      "sc.back": "Back",
      "sc.home": "Home",
      "sc.recents": "Recents",
      "sc.shot": "Screenshot & copy",
      "sc.rotate": "Toggle portrait / landscape",
      "sc.finger": "Touch ID → virtual fingerprint",
      "sc.files": "Toggle File Transfer panel",
      "sc.qr": "Toggle Scan QR panel",
      "sc.settings": "Device settings",
      "sc.edit": "Paste / Copy / Cut / Select all",
      "dl.title": "Try AndroidPane today",
      "dl.sub": "Grab the prebuilt Apple Silicon release, or compile from source with Xcode in one command.",
      "dl.release": "Download from GitHub Releases",
      "dl.readme": "Read Docs",
      "dl.gatekeeper": "If macOS blocks an ad-hoc build, open System Settings → Privacy & Security and choose Open Anyway.",
      "dl.buildLabel": "Build from source",
      "dl.copy": "Copy",
      "dl.copied": "Copied",
      "req.chip": "Apple Silicon (arm64)",
      "req.os": "macOS 15+",
      "req.xcode": "Full Xcode 16+",
      "req.disk": "~8 GB free disk",
      "footer.attr": "Android is a trademark of Google LLC. AndroidPane is an independent open-source project not affiliated with Google. The Android robot silhouette in the app icon is modified from work created and shared by Google under the Creative Commons 3.0 Attribution License.",
      readmeHref: "https://github.com/ChenZengQing/AndroidPane/blob/main/README.md"
    }
  };

  let currentLang = "zh";
  let navVisible = true;
  let activePanel = null;
  let toastTimer = null;

  const $ = (sel) => document.querySelector(sel);
  const paneWindow = $("#paneWindow");
  const btnRotate = $("#btnRotate");
  const btnFiles = $("#btnFiles");
  const btnQR = $("#btnQR");
  const btnShot = $("#btnShot");
  const btnFinger = $("#btnFinger");
  const chipRotate = $("#chipRotate");
  const chipNav = $("#chipNav");
  const chipFiles = $("#chipFiles");
  const androidNavbar = $("#androidNavbar");
  const panelFiles = $("#panelFiles");
  const panelQR = $("#panelQR");
  const shutterFlash = $("#shutterFlash");
  const fpOverlay = $("#fpOverlay");
  const screenToast = $("#screenToast");
  const siteHeader = $("#siteHeader");

  function t(key) {
    return (I18N[currentLang] && I18N[currentLang][key]) || key;
  }

  function updateClock() {
    const now = new Date();
    const hh = String(now.getHours()).padStart(2, "0");
    const mm = String(now.getMinutes()).padStart(2, "0");
    const clockStr = `${hh}:${mm}`;
    $("#statusClock").textContent = clockStr;
    $("#heroClock").textContent = clockStr;

    const dateEl = $("#heroDate");
    if (currentLang === "zh") {
      const days = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"];
      dateEl.textContent = `${now.getMonth() + 1}月${now.getDate()}日 ${days[now.getDay()]}`;
    } else {
      dateEl.textContent = now.toLocaleDateString("en-US", {
        weekday: "short",
        month: "short",
        day: "numeric"
      });
    }
  }

  function showToast(message) {
    screenToast.textContent = message;
    screenToast.classList.add("show");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => {
      screenToast.classList.remove("show");
    }, 1800);
  }

  function applyLang(lang) {
    currentLang = lang === "en" ? "en" : "zh";
    document.documentElement.lang = currentLang === "zh" ? "zh-CN" : "en";
    document.title = I18N[currentLang].meta.title;

    const desc = document.querySelector('meta[name="description"]');
    if (desc) desc.setAttribute("content", I18N[currentLang].meta.desc);

    document.querySelectorAll("[data-i18n]").forEach((el) => {
      const key = el.getAttribute("data-i18n");
      if (I18N[currentLang][key]) {
        el.textContent = I18N[currentLang][key];
      }
    });

    document.querySelectorAll("[data-i18n-title]").forEach((el) => {
      const key = el.getAttribute("data-i18n-title");
      if (I18N[currentLang][key]) {
        el.setAttribute("title", I18N[currentLang][key]);
      }
    });

    document.querySelectorAll(".lang-btn").forEach((btn) => {
      btn.classList.toggle("active", btn.dataset.lang === currentLang);
    });

    chipNav.textContent = t(navVisible ? "mock.ctrl.navOn" : "mock.ctrl.navOff");
    const readmeLink = $("#readmeLink");
    if (readmeLink) readmeLink.href = I18N[currentLang].readmeHref;

    try {
      localStorage.setItem("androidpane-lang", currentLang);
    } catch (_) {}

    updateClock();
  }

  function toggleRotate() {
    const isLand = paneWindow.classList.toggle("landscape");
    btnRotate.classList.toggle("active", isLand);
    chipRotate.classList.toggle("active", isLand);
    showToast(t(isLand ? "toast.rotateLand" : "toast.rotatePort"));
  }

  function setPanel(kind) {
    if (activePanel === kind) {
      activePanel = null;
    } else {
      activePanel = kind;
    }

    const open = activePanel !== null;
    paneWindow.classList.toggle("has-panel", open);
    btnFiles.classList.toggle("active", activePanel === "files");
    chipFiles.classList.toggle("active", activePanel === "files");
    btnQR.classList.toggle("active", activePanel === "qr");
    panelFiles.hidden = activePanel !== "files";
    panelQR.hidden = activePanel !== "qr";
  }

  function toggleNavbar() {
    navVisible = !navVisible;
    androidNavbar.classList.toggle("hidden", !navVisible);
    paneWindow.classList.toggle("no-nav", !navVisible);
    chipNav.classList.toggle("active", navVisible);
    chipNav.textContent = t(navVisible ? "mock.ctrl.navOn" : "mock.ctrl.navOff");
  }

  function triggerScreenshot() {
    shutterFlash.classList.remove("run");
    void shutterFlash.offsetWidth;
    shutterFlash.classList.add("run");
    showToast(t("toast.shot"));
  }

  function triggerFingerprint() {
    btnFinger.classList.add("active");
    fpOverlay.classList.add("show");
    setTimeout(() => {
      fpOverlay.classList.remove("show");
      btnFinger.classList.remove("active");
    }, 1150);
  }

  // Bind interactive controls
  btnRotate.addEventListener("click", toggleRotate);
  chipRotate.addEventListener("click", toggleRotate);
  btnFiles.addEventListener("click", () => setPanel("files"));
  chipFiles.addEventListener("click", () => setPanel("files"));
  btnQR.addEventListener("click", () => setPanel("qr"));
  btnShot.addEventListener("click", triggerScreenshot);
  btnFinger.addEventListener("click", triggerFingerprint);
  chipNav.addEventListener("click", toggleNavbar);

  document.querySelectorAll("[data-close-panel]").forEach((btn) => {
    btn.addEventListener("click", () => setPanel(null));
  });

  document.querySelectorAll("[data-toast-key]").forEach((btn) => {
    btn.addEventListener("click", () => showToast(t(btn.dataset.toastKey)));
  });

  document.querySelectorAll(".lang-btn").forEach((btn) => {
    btn.addEventListener("click", () => applyLang(btn.dataset.lang));
  });

  // Copy build command
  const copyBtn = $("#copyBuildBtn");
  copyBtn.addEventListener("click", async () => {
    const cmd = $("#buildCmd").textContent.trim();
    try {
      await navigator.clipboard.writeText(cmd);
      copyBtn.textContent = t("dl.copied");
      setTimeout(() => {
        copyBtn.textContent = t("dl.copy");
      }, 1500);
    } catch (_) {
      copyBtn.textContent = cmd;
    }
  });

  // Header scroll polish
  window.addEventListener(
    "scroll",
    () => {
      siteHeader.classList.toggle("scrolled", window.scrollY > 18);
    },
    { passive: true }
  );

  // Scroll reveal observer
  const reveals = document.querySelectorAll(".reveal");
  if ("IntersectionObserver" in window) {
    const io = new IntersectionObserver(
      (entries) => {
        entries.forEach((entry) => {
          if (entry.isIntersecting) {
            entry.target.classList.add("in-view");
            io.unobserve(entry.target);
          }
        });
      },
      { threshold: 0.08 }
    );
    reveals.forEach((el) => io.observe(el));
  } else {
    reveals.forEach((el) => el.classList.add("in-view"));
  }

  // Initialize language (default Chinese)
  let saved = null;
  try {
    saved = localStorage.getItem("androidpane-lang");
  } catch (_) {}
  applyLang(saved === "en" ? "en" : "zh");
  setInterval(updateClock, 30000);
})();
