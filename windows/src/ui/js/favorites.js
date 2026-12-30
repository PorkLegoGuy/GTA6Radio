import { compactGameTitle } from "./catalog.js";

// 自建台也出现在第六代目录里。同一台只显示一次，按收藏顺序排布。
export function favoriteCatalog(games, ids) {
  const stations = new Map();
  for (const game of games) {
    for (const station of game.stations) {
      if (station.gameID === game.id) stations.set(station.id, { station, game });
    }
  }
  const favorites = Array.from(new Set(ids || []), id => stations.get(id)).filter(Boolean);
  return { stations, favorites };
}

export class FavoriteWheel {
  constructor(hud, send) {
    this.hud = hud;
    this.send = send;
    this.root = document.getElementById("favoriteWheel");
    this.dial = document.getElementById("favoriteDial");
    this.list = document.getElementById("favoriteSlots");
    this.opened = false;
    this.items = [];
    this.index = 0;
    this.dial.onmouseenter = () => send({type: "pointer-on-hud", active: true});
    this.dial.onmouseleave = () => send({type: "pointer-on-hud", active: false});
    this.root.onclick = event => {
      if (event.target === this.root) send({ type: "hide-hud" });
    };
    this.dial.onmousemove = e => {
      if (e.target.closest(".fav-core") || !this.items.length) return;
      const rect = this.dial.getBoundingClientRect();
      const x = e.clientX - rect.left - rect.width / 2;
      const y = e.clientY - rect.top - rect.height / 2;
      if (Math.hypot(x, y) < rect.width * 0.29) return;
      const n = this.list.childElementCount;
      const pos = Math.round((Math.atan2(x, -y) / (Math.PI * 2) + 1) * n) % n;
      this.focus(this.page * this.size + pos);
    };
    document.getElementById("favClose").onclick = () => send({type:"hide-hud"});
    document.getElementById("favManage").onclick = () => send({type:"manage-favorites"});
    document.getElementById("favPrev").onclick = () => this.changePage(-1);
    document.getElementById("favNext").onclick = () => this.changePage(1);
    document.getElementById("favTune").onclick = () => this.confirm();
  }

  get page() { return Math.floor(this.index / this.size); }
  get pages() { return Math.ceil(this.items.length / this.size); }

  open() {
    if (!this.hud.config.favoritesWheelEnabled || this.hud.disclaimerVisible) return;
    this.opened = true;
    this.root.classList.remove("hidden");
    this.root.tabIndex = -1;
    this.root.focus({ preventScroll: true });
    document.getElementById("app").classList.add("show-favorites");
    this.refresh(this.hud.controller.currentStation?.id);
  }

  close() {
    this.opened = false;
    this.root.classList.add("hidden");
    document.getElementById("app").classList.remove("show-favorites");
  }

  refresh(id = this.items[this.index]?.station.id) {
    if (!this.opened) return;
    const {config, games, zh} = this.hud;
    if (!config.favoritesWheelEnabled) { this.close(); return; }
    this.items = favoriteCatalog(games, config.favoriteStationIDs).favorites;
    this.index = Math.max(0, this.items.findIndex(x => x.station.id === id));
    this.size = [8, 12, 16].includes(config.favoritesPerPage) ? config.favoritesPerPage : 12;
    document.getElementById("favManage").textContent = zh ? "管理收藏" : "Edit favorites";
    document.getElementById("favHint").textContent = zh ? "滚轮或方向键选择　·　回车确认　·　Esc 返回" : "Scroll or use arrows to select  ·  Enter to tune  ·  Esc to close";
    this.renderPage();
  }

  renderPage() {
    const start = this.page * this.size;
    const page = this.items.slice(start, start + this.size);
    this.list.replaceChildren();
    this.dial.style.setProperty("--slot", page.length > 12 ? "12%" : page.length > 8 ? "14%" : "16%");
    page.forEach(({station, game}, i) => {
      const a = i * Math.PI * 2 / page.length;
      const btn = document.createElement("button");
      btn.style.left = (50 + 40 * Math.sin(a)) + "%";
      btn.style.top = (50 - 40 * Math.cos(a)) + "%";
      const img = document.createElement("img");
      img.src = station.logoUrl;
      img.alt = compactGameTitle(game, this.hud.zh) + " · " + this.hud.stationDisplayName(station);
      btn.appendChild(img);
      btn.onclick = () => { this.index = start + i; this.confirm(); };
      btn.onfocus = () => this.focus(start + i);
      this.list.appendChild(btn);
    });
    document.getElementById("favPages").classList.toggle("hidden", this.pages < 2);
    document.getElementById("favPage").textContent = (this.page + 1) + " / " + this.pages;
    this.renderFocus();
  }

  renderFocus() {
    const selected = this.items[this.index];
    const zh = this.hud.zh;
    Array.from(this.list.children).forEach((button,i) => button.classList.toggle("selected", i === this.index % this.size));
    document.getElementById("favEra").textContent = selected ? compactGameTitle(selected.game, zh) : (zh ? "跨作品收藏" : "Favorites");
    document.getElementById("favTitle").textContent = selected ? this.hud.stationDisplayName(selected.station) : (zh ? "还没有收藏电台" : "No favorites yet");
    document.getElementById("favFrequency").textContent = selected ? selected.station.frequency : (zh ? "在设置里添加，或点横排上的星标" : "Add one in settings or star a station");
    const tune = document.getElementById("favTune");
    tune.classList.toggle("hidden", !selected);
    tune.textContent = zh ? "收听" : "Tune in";
  }

  focus(index) {
    const n = this.items.length;
    if (!n) return;
    const previous = this.page;
    const next = (index % n + n) % n;
    if (next === this.index) return;
    this.index = next;
    if (previous !== this.page) this.renderPage();
    else this.renderFocus();
  }

  changePage(delta) {
    if (this.pages > 1) this.focus(((this.page + delta + this.pages) % this.pages) * this.size);
  }

  key(event) {
    const k = event.key;
    if (k === "Tab") return;
    if (k === "Enter" && event.target.closest?.("button") && event.target.matches(":focus-visible")) return;
    if (k.startsWith("Arrow") || k.startsWith("Page")) document.activeElement?.blur?.();
    event.preventDefault();
    if (k === "Escape") this.send({type: "hide-hud"});
    else if (k === "ArrowLeft" || k === "ArrowUp") this.focus(this.index - 1);
    else if (k === "ArrowRight" || k === "ArrowDown") this.focus(this.index + 1);
    else if (k === "PageUp" || k === "PageDown") this.changePage(k === "PageUp" ? -1 : 1);
    else if (k === "Enter" || k === " ") this.confirm();
  }

  confirm() {
    const item = this.items[this.index];
    if (!item) return;
    this.hud.tuneFromCatalog(item.station);
    this.send({ type: "hide-hud" });
  }
}
