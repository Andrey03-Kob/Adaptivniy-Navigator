/* Отрисовка схем аэропорта в SVG: обзор всех терминалов и подробный план терминала.
   Данные схемы (узлы, проходы, оформление) приходят с бэкенда: GET /api/meta. */
window.createRenderers = function (D) {
  "use strict";
  var N = D.NODES;
  function esc(s) { return String(s == null ? "" : s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/"/g, "&quot;"); }

  /* ---------------- обзорная схема ---------------- */
  function overviewSVG(route, current, destT, clickable, counts) {
    var O = D.OVERVIEW, o = ['<svg viewBox="0 0 1100 410" xmlns="http://www.w3.org/2000/svg" font-family="Segoe UI, system-ui, sans-serif">'];
    o.push('<rect x="0" y="0" width="1100" height="410" rx="18" fill="var(--map-bg)"/>');
    o.push('<text x="40" y="36" font-size="13" font-weight="800" letter-spacing="1.5" fill="var(--muted)">СЕВЕРНЫЙ КОМПЛЕКС</text>');
    o.push('<text x="40" y="392" font-size="13" font-weight="800" letter-spacing="1.5" fill="var(--muted)">ЮЖНЫЙ КОМПЛЕКС</text>');
    var bx = (O.B[0] + O.B[2]) / 2 + 60, sx = (O.S[0] + O.S[2]) / 2;
    o.push('<line x1="' + bx + '" y1="165" x2="' + sx + '" y2="262" stroke="var(--map-text)" stroke-width="6" stroke-dasharray="10 6"/>');
    o.push('<text x="' + ((bx + sx) / 2 + 16) + '" y="218" font-size="14" fill="var(--map-text)">межтерминальный поезд · ~2 км · ~4 мин</text>');
    [["B", "C", 112], ["D", "S", 302], ["S", "E", 302], ["E", "F", 302]].forEach(function (g) {
      o.push('<line x1="' + O[g[0]][2] + '" y1="' + g[2] + '" x2="' + O[g[1]][0] + '" y2="' + g[2] + '" stroke="var(--map-line)" stroke-width="8"/>');
    });
    D.TERM_ORDER.forEach(function (t) {
      var b = O[t], tm = D.TERMINALS[t], on = route && route.terms.indexOf(t) >= 0;
      o.push('<g' + (clickable ? ' class="ov-term" data-t="' + t + '" style="cursor:pointer"' : '') + '>');
      o.push('<rect x="' + b[0] + '" y="' + b[1] + '" width="' + (b[2] - b[0]) + '" height="' + (b[3] - b[1]) + '" rx="14" fill="' +
             (tm.open ? "var(--surface)" : "var(--closed)") + '" stroke="' + (on ? "var(--primary)" : "var(--map-line)") +
             '" stroke-width="' + (on ? 3.5 : 1.5) + '"/>');
      if (t === "S") {
        o.push('<text x="' + (b[0] + b[2]) / 2 + '" y="' + (b[1] + 28) + '" text-anchor="middle" font-size="14" font-weight="700" fill="var(--map-text)">Аэроэкспресс</text>');
        o.push('<text x="' + (b[0] + b[2]) / 2 + '" y="' + (b[1] + 48) + '" text-anchor="middle" font-size="13" fill="var(--muted)">и поезд</text>');
      } else {
        o.push('<rect x="' + (b[0] + 14) + '" y="' + (b[1] + 14) + '" width="40" height="40" rx="9" fill="' + (tm.open ? "#FFD200" : "#98A2B3") + '"/>');
        o.push('<text x="' + (b[0] + 34) + '" y="' + (b[1] + 42) + '" text-anchor="middle" font-size="22" font-weight="800" fill="#111">' + t + '</text>');
        o.push('<text x="' + (b[0] + 64) + '" y="' + (b[1] + 30) + '" font-size="15" font-weight="700" fill="var(--ink)">' + esc(tm.name) + '</text>');
        o.push('<text x="' + (b[0] + 64) + '" y="' + (b[1] + 50) + '" font-size="13" fill="' + (tm.open ? "var(--muted)" : "var(--danger)") + '">' +
               esc(tm.short) + '</text>');
      }
      o.push("</g>");
    });
    if (route && route.terms.length > 1) {
      var pts = [], pv = null;
      route.terms.forEach(function (t) {
        var b = O[t], pt = [(b[0] + b[2]) / 2, b[3] - 20];
        if (pv && ((pv === "B" && t === "S") || (pv === "S" && t === "B")))
          pts = pts.concat(t === "S" ? [[bx, 165], [sx, 262]] : [[sx, 262], [bx, 165]]);
        pts.push(pt); pv = t;
      });
      o.push('<defs><marker id="oa" viewBox="0 0 10 10" refX="6" refY="5" markerWidth="16" markerHeight="16" markerUnits="userSpaceOnUse" orient="auto"><path d="M0,0 L10,5 L0,10 z" fill="#1A56DB"/></marker></defs>');
      o.push('<polyline points="' + pts.map(function (p) { return p.join(","); }).join(" ") +
             '" fill="none" stroke="#1A56DB" stroke-width="6" stroke-linecap="round" stroke-linejoin="round" marker-end="url(#oa)"/>');
    }
    if (current) { var c = O[N[current].t]; o.push('<circle cx="' + (c[0] + c[2]) / 2 + '" cy="' + (c[3] - 20) + '" r="10" fill="#D92D20" stroke="#fff" stroke-width="3"/>'); }
    if (destT) { var d = O[destT]; o.push('<circle cx="' + (d[0] + d[2]) / 2 + '" cy="' + (d[3] - 20) + '" r="15" fill="none" stroke="#079455" stroke-width="4"/>'); }
    if (counts) D.TERM_ORDER.forEach(function (t) {
      if (!counts[t]) return;
      var b = O[t];
      o.push('<rect x="' + (b[2] - 70) + '" y="' + (b[3] - 34) + '" width="58" height="24" rx="12" fill="#1A56DB"/>');
      o.push('<text x="' + (b[2] - 41) + '" y="' + (b[3] - 17) + '" text-anchor="middle" font-size="14" font-weight="800" fill="#fff">' + counts[t] + ' чел.</text>');
    });
    o.push("</svg>");
    return o.join("");
  }

  /* ---------------- план терминала (поэтажный, с объектами) ---------------- */
  function rr(x, y, w, h, r, fill, stroke, sw, extra) {
    return '<rect x="' + x + '" y="' + y + '" width="' + w + '" height="' + h + '" rx="' + r + '" fill="' + fill +
           '" stroke="' + stroke + '" stroke-width="' + (sw || 1) + '"' + (extra || "") + "/>";
  }
  function iconSVG(x, y, kind) {
    var st = D.ICON_STYLE[kind], h = 24, sym = st[1];
    return rr(x - h / 2, y - h / 2, h, h, 6, st[0], "#fff", 1.5) +
      '<text x="' + x + '" y="' + (y + (sym.length > 1 ? 4 : 5)) + '" text-anchor="middle" font-size="' + (sym.length > 1 ? 10 : 14) +
      '" font-weight="800" fill="' + (kind === "taxi" ? "#111" : "#fff") + '">' + esc(sym) + "</text>";
  }
  function planSVG(t, path, current, dest) {
    var hc = document.body.classList.contains("contrast");
    var floors = Object.keys(D.TERMINALS[t].floors).map(Number).sort(function (a, b) { return b - a; });
    var band = 330, top = {}, o = [];
    floors.forEach(function (f, i) { top[f] = i * band; });
    function P(x, y, f) { return [x + 20, y + top[f] + 44]; }
    function xy(k) { var n = N[k]; return P(n.x, n.y, n.f); }
    o.push('<svg viewBox="0 0 1360 ' + floors.length * band + '" xmlns="http://www.w3.org/2000/svg" font-family="Segoe UI, system-ui, sans-serif">');
    o.push('<defs><marker id="pa" viewBox="0 0 10 10" refX="7" refY="5" markerWidth="18" markerHeight="18" markerUnits="userSpaceOnUse" orient="auto"><path d="M0,0 L10,5 L0,10 z" fill="#1A56DB"/></marker>' +
           '<pattern id="hatch" width="14" height="14" patternUnits="userSpaceOnUse" patternTransform="rotate(45)"><line x1="0" y1="0" x2="0" y2="14" stroke="#DDE2EA" stroke-width="2"/></pattern></defs>');
    floors.forEach(function (f) {
      o.push(rr(2, top[f] + 4, 1356, band - 10, 16, "var(--map-bg)", "var(--map-line)"));
      o.push('<text x="22" y="' + (top[f] + 27) + '" font-size="16" font-weight="800" fill="var(--muted)">' + esc(D.TERMINALS[t].floors[f]) + "</text>");
      ((D.DECOR[t] || {})[f] || []).forEach(function (it) {
        var p, q, i, r, c;
        switch (it.t_) {
          case "zone":
            var st = hc ? ["#000", "#FFE600", "#FFF"] : D.ZONE_STYLE[it.s];
            p = P(it.x, it.y, f);
            o.push(rr(p[0], p[1], it.w, it.h, 10, st[0], st[1], it.s === "building" ? 2 : 1));
            if (it.s === "tech" && !hc) o.push(rr(p[0], p[1], it.w, it.h, 10, "url(#hatch)", "none", 0));
            if (it.label) o.push('<text x="' + (p[0] + 9) + '" y="' + (p[1] + 18) + '" font-size="13.5" font-weight="700" fill="' + st[2] + '">' + esc(it.label) + "</text>");
            break;
          case "desks":
            for (i = 0; i < it.n; i++) {
              p = P(it.x + (it.d === "h" ? i * (it.w + it.gap) : 0), it.y + (it.d === "v" ? i * (it.h + it.gap) : 0), f);
              o.push('<rect x="' + p[0] + '" y="' + p[1] + '" width="' + it.w + '" height="' + it.h + '" rx="2" fill="' + (hc ? "#FFE600" : it.color) + '"/>');
            }
            break;
          case "seats":
            for (r = 0; r < it.rows; r++) for (c = 0; c < it.cols; c++) {
              p = P(it.x + c * 12, it.y + r * 12, f);
              o.push('<rect x="' + p[0] + '" y="' + p[1] + '" width="8" height="8" rx="2" fill="' + (hc ? "#666" : "#C3CCDA") + '"/>');
            }
            break;
          case "belt":
            p = P(it.x, it.y, f);
            o.push(rr(p[0], p[1], it.w, it.h, it.h / 2, "#98A2B3", "#667085", 2));
            o.push(rr(p[0] + 9, p[1] + 9, it.w - 18, it.h - 18, it.h / 2 - 9, hc ? "#000" : "#F2F4F7", "none", 0));
            break;
          case "line":
            p = P(it.x1, it.y1, f); q = P(it.x2, it.y2, f);
            o.push('<line x1="' + p[0] + '" y1="' + p[1] + '" x2="' + q[0] + '" y2="' + q[1] + '" stroke="#98A2B3" stroke-width="3"/>');
            break;
          case "track":
            [-6, 6].forEach(function (dy) {
              p = P(it.x1, it.y + dy, f); q = P(it.x2, it.y + dy, f);
              o.push('<line x1="' + p[0] + '" y1="' + p[1] + '" x2="' + q[0] + '" y2="' + q[1] + '" stroke="' + (hc ? "#fff" : "#667085") + '" stroke-width="2"/>');
            });
            for (var xx = it.x1; xx < it.x2; xx += 16) {
              p = P(xx, it.y - 9, f);
              o.push('<line x1="' + p[0] + '" y1="' + p[1] + '" x2="' + p[0] + '" y2="' + (p[1] + 18) + '" stroke="' + (hc ? "#888" : "#B8C2D0") + '"/>');
            }
            break;
          case "train":
            var cw = it.w / 3;
            for (i = 0; i < 3; i++) {
              p = P(it.x + i * cw + 3, it.y, f);
              o.push(rr(p[0], p[1], cw - 6, it.h, 8, it.color, "none", 0));
              for (var wx = 0; wx < 4; wx++)
                o.push('<rect x="' + (p[0] + 11 + wx * (cw - 20) / 4) + '" y="' + (p[1] + 7) + '" width="' + ((cw - 40) / 4) + '" height="9" rx="2" fill="#BFD2FB"/>');
            }
            if (it.label) { p = P(it.x + it.w + 12, it.y + it.h / 2 + 5, f);
              o.push('<text x="' + p[0] + '" y="' + p[1] + '" font-size="13.5" font-weight="700" fill="var(--ink)">' + esc(it.label) + "</text>"); }
            break;
          case "icon":
            p = P(it.x, it.y, f); o.push(iconSVG(p[0], p[1], it.kind));
            break;
          case "text":
            p = P(it.x, it.y, f);
            o.push('<text x="' + p[0] + '" y="' + (p[1] + 5) + '" text-anchor="' + it.anchor + '" font-size="13.5" font-weight="' + (it.bold ? 700 : 400) +
                   '" fill="var(--ink)">' + esc(it.text) + "</text>");
            break;
        }
      });
    });
    var mine = {};
    Object.keys(N).forEach(function (k) { if (N[k].t === t) mine[k] = 1; });
    D.EDGES.forEach(function (e) {
      if (!mine[e[0]] || !mine[e[1]]) return;
      var p1 = xy(e[0]), p2 = xy(e[1]), st = D.EDGE_STYLE[e[2]], vert = N[e[0]].f !== N[e[1]].f;
      if (e[2] === "walk")
        o.push('<line x1="' + p1[0] + '" y1="' + p1[1] + '" x2="' + p2[0] + '" y2="' + p2[1] + '" stroke="' + (hc ? "#fff" : "#B8C2D0") + '" stroke-width="3" stroke-dasharray="4 4" stroke-linecap="round"/>');
      else
        o.push('<line x1="' + p1[0] + '" y1="' + p1[1] + '" x2="' + p2[0] + '" y2="' + p2[1] + '" stroke="' + st.color + '" stroke-width="' +
               (vert ? 2.5 : 5) + '" stroke-dasharray="' + st.dash + '" stroke-linecap="round"/>');
    });
    for (var i = 0; i + 1 < path.length; i++) {
      if (!mine[path[i]] || !mine[path[i + 1]]) continue;
      var a = xy(path[i]), b = xy(path[i + 1]), vert = N[path[i]].f !== N[path[i + 1]].f;
      o.push('<line x1="' + a[0] + '" y1="' + a[1] + '" x2="' + b[0] + '" y2="' + b[1] + '" stroke="' + (hc ? "#FFE600" : "#1A56DB") + '" stroke-width="' + (vert ? 4 : 10) +
             '" stroke-dasharray="' + (vert ? "7 6" : "") + '" stroke-linecap="round" opacity=".92" marker-end="url(#pa)"/>');
    }
    var named = { "Зал регистрации": 1, "Зона вылета": 1, "Дальние выходы": 1, "Переход D ↔ E": 1 };
    Object.keys(mine).forEach(function (k) {
      var n = N[k], p = xy(k);
      if (n.kind === "gate") {
        var w = n.short.length * 10 + 18;
        o.push(rr(p[0] - w / 2, p[1] - 15, w, 30, 7, "#FFD200", "#B88A00", 1));
        o.push('<text x="' + p[0] + '" y="' + (p[1] + 5) + '" text-anchor="middle" font-size="15" font-weight="800" fill="#111">' + n.short + "</text>");
        return;
      }
      var ic = D.ICONS[k];
      if (ic) o.push(iconSVG(p[0], p[1], ic));
      else o.push('<circle cx="' + p[0] + '" cy="' + p[1] + '" r="5" fill="' + D.NODE_COLORS[n.kind] + '" stroke="#fff" stroke-width="2"/>');
      if ((n.kind !== "hall" && n.kind !== "link") || named[n.short])
        o.push('<text x="' + p[0] + '" y="' + (p[1] + 27) + '" text-anchor="middle" font-size="13" fill="var(--map-text)">' + esc(n.short) + "</text>");
    });
    if (dest && N[dest].t === t) { var d = xy(dest); o.push('<circle cx="' + d[0] + '" cy="' + d[1] + '" r="25" fill="none" stroke="#079455" stroke-width="4"/>'); }
    if (current && N[current].t === t) {
      var c = xy(current);
      o.push('<circle cx="' + c[0] + '" cy="' + c[1] + '" r="16" fill="#D92D20" opacity=".25"><animate attributeName="r" values="12;26;12" dur="1.6s" repeatCount="indefinite"/></circle>');
      o.push('<circle cx="' + c[0] + '" cy="' + c[1] + '" r="9" fill="#D92D20" stroke="#fff" stroke-width="3"/>');
      o.push('<text x="' + c[0] + '" y="' + (c[1] - 22) + '" text-anchor="middle" font-size="15" font-weight="800" fill="#D92D20">Вы здесь</text>');
    }
    if (!D.TERMINALS[t].open)
      o.push('<text x="1340" y="27" text-anchor="end" font-size="15" font-weight="800" fill="var(--danger)">ТЕРМИНАЛ НЕ РАБОТАЕТ – СХЕМА ДЛЯ ДЕМОНСТРАЦИИ</text>');
    o.push("</svg>");
    return o.join("");
  }

  return { overviewSVG: overviewSVG, planSVG: planSVG };
};
