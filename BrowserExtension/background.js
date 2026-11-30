const api = globalThis.browser ?? globalThis.chrome;

const LINK_MENU_ID = "open-link-in-kaset";
const PAGE_MENU_ID = "open-page-in-kaset";
const DEFAULT_TITLE = "Open in Kaset";
const UNSUPPORTED_TITLE = "Open a YouTube or YouTube Music video to send it to Kaset";

const VIDEO_URL_PATTERNS = [
  "*://youtube.com/watch*",
  "*://www.youtube.com/watch*",
  "*://m.youtube.com/watch*",
  "*://music.youtube.com/watch*",
  "*://youtu.be/*",
];

const WATCH_HOSTS = new Set(["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com"]);

function isSupportedVideoURL(value) {
  let url;
  try {
    url = new URL(value);
  } catch {
    return false;
  }
  if (url.protocol !== "https:" && url.protocol !== "http:") {
    return false;
  }
  const host = url.hostname.toLowerCase();
  if (host === "youtu.be") {
    return url.pathname.length > 1;
  }
  return WATCH_HOSTS.has(host) && url.pathname === "/watch" && Boolean(url.searchParams.get("v"));
}

function kasetURL(videoURL) {
  return `kaset://open?url=${encodeURIComponent(videoURL)}`;
}

function usesNativeMessaging() {
  return api.runtime.getManifest().permissions?.includes("nativeMessaging") ?? false;
}

async function pauseMedia(tabId) {
  try {
    await api.scripting.executeScript({
      target: { tabId },
      func: () => {
        for (const media of document.querySelectorAll("video, audio")) {
          media.pause();
        }
      },
    });
  } catch {
    return;
  }
}

async function dispatch(link, tab) {
  if (usesNativeMessaging()) {
    const response = await api.runtime.sendNativeMessage("com.sertacozercan.Kaset", { url: link });
    return response?.ok === true;
  }
  if (tab?.id !== undefined) {
    await api.tabs.update(tab.id, { url: link });
  } else {
    await api.tabs.create({ url: link });
  }
  return true;
}

async function flagUnsupported(tab) {
  if (tab?.id === undefined) {
    return;
  }
  await api.action.setBadgeText({ tabId: tab.id, text: "!" });
  await api.action.setTitle({ tabId: tab.id, title: UNSUPPORTED_TITLE });
  setTimeout(() => {
    api.action.setBadgeText({ tabId: tab.id, text: "" }).catch(() => {});
    api.action.setTitle({ tabId: tab.id, title: DEFAULT_TITLE }).catch(() => {});
  }, 3000);
}

async function openInKaset(videoURL, tab, { pausePage }) {
  if (!isSupportedVideoURL(videoURL)) {
    await flagUnsupported(tab);
    return;
  }
  if (pausePage && tab?.id !== undefined) {
    await pauseMedia(tab.id);
  }
  try {
    if (!(await dispatch(kasetURL(videoURL), tab))) {
      await flagUnsupported(tab);
    }
  } catch (error) {
    console.error("Open in Kaset failed", error);
    await flagUnsupported(tab);
  }
}

async function createMenus() {
  await api.contextMenus.removeAll();
  api.contextMenus.create({
    id: LINK_MENU_ID,
    title: "Open Link in Kaset",
    contexts: ["link"],
    targetUrlPatterns: VIDEO_URL_PATTERNS,
  });
  api.contextMenus.create({
    id: PAGE_MENU_ID,
    title: "Open in Kaset",
    contexts: ["page"],
    documentUrlPatterns: VIDEO_URL_PATTERNS,
  });
}

api.runtime.onInstalled.addListener(createMenus);
api.runtime.onStartup.addListener(createMenus);

api.contextMenus.onClicked.addListener((info, tab) => {
  if (info.menuItemId === LINK_MENU_ID && info.linkUrl) {
    openInKaset(info.linkUrl, tab, { pausePage: false });
  } else if (info.menuItemId === PAGE_MENU_ID) {
    openInKaset(info.pageUrl ?? tab?.url ?? "", tab, { pausePage: true });
  }
});

api.action.onClicked.addListener((tab) => {
  openInKaset(tab.url ?? "", tab, { pausePage: true });
});
