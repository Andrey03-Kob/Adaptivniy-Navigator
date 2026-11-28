/* Экраны приложения: вход и кабинет, мой рейс, навигатор, цифровой паспорт, уведомления, сотрудник, диспетчер. */
(function () {
  "use strict";
  var D = null, N = null, ST = null, screen = "home", view = null, lastSeen = null, form = null, lastSig = "";
  var $ = function (id) { return document.getElementById(id); };
  function esc(s) { return String(s == null ? "" : s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/"/g, "&quot;"); }

  var overviewSVG, planSVG;   // появятся после загрузки схемы (js/renderers.js)

  /* ---------------- связь с бэкендом (js/api.js) ---------------- */
  var API = window.OvzApi;
  var ACTIONS = {
    select_passenger: function (d) { return API.selectPassenger(d.code); },
    set_start: function (d) { return API.setStart(d.node); },
    set_dest: function (d) { return API.setDestination(d.dest); },
    step: function () { return API.step(); },
    reset: function () { return API.reset(); },
    sos: function () { return API.sos(); },
    staff_select: function (d) { return API.selectStaff(d.i); },
    open_card: function (d) { return API.scanCard(d.code); },
    sos_accept: function (d) { return API.acceptSos(d.id); },
    sos_resolve: function (d) { return API.resolveSos(d.id); },
    flight: function (d) { return API.flight(d.fid, d.op, d.gate); },
    create_profile: function (d) { return API.createPassenger(d); }
  };
  function act(action, data) {
    return ACTIONS[action](data || {}).then(function (res) {
      if (res.state) setState(res.state);
      else if (res.error && action !== "create_profile") toast(res.error);
      return res;
    });
  }
  function toast(msg) {
    var t = document.createElement("div");
    t.className = "toast"; t.setAttribute("role", "alert"); t.textContent = msg;
    document.body.appendChild(t);
    setTimeout(function () { t.remove(); }, 4000);
  }
  function setState(st) {
    var newNotes = [];
    if (lastSeen === null) lastSeen = st.note_seq;
    else {
      st.notes.forEach(function (n) { if (n.id > lastSeen) newNotes.push(n); });
      lastSeen = Math.max(lastSeen, st.note_seq);
    }
    var changedPassenger = ST && ST.current !== st.current;
    var sig = JSON.stringify(st);
    if (sig === lastSig && !newNotes.length) return;   // ничего не изменилось – не перерисовываем
    lastSig = sig;
    ST = st;
    if (ACC && st.current !== ACC.code) reattach();
    if (changedPassenger) view = null;
    render();
    if (newNotes.length) deliver(newNotes[0], st.p.comm);
  }

  /* ---------------- уведомление в формате профиля ---------------- */
  var COLORS = { gate: "#D92D20", cancel: "#D92D20", delay: "#F79009", boarding: "#079455", arrive: "#079455", sos: "#7A2E9E", info: "#1A56DB" };
  function speak(text) {
    if (!("speechSynthesis" in window)) return false;
    var u = new SpeechSynthesisUtterance(text); u.lang = "ru-RU"; u.rate = .95;
    speechSynthesis.cancel(); speechSynthesis.speak(u); return true;
  }
  var shownNote = 0;
  function deliver(n, comm) {
    shownNote = n.id;
    $("modalBar").style.background = COLORS[n.kind] || "#1A56DB";
    $("modalText").textContent = n.text;
    var m = document.querySelector(".modal"); m.classList.remove("shake");
    if (comm === "voice") $("modalHint").textContent = speak(n.text) ? "🔊 Сообщение озвучено голосом" : "🔊 Сообщение будет озвучено голосом";
    else if (comm === "vibration") {
      $("modalHint").textContent = "📳 Вибросигнал: " + (D.VIBRO_NAMES[n.kind] || "короткий") + " + вспышка экрана";
      void m.offsetWidth; m.classList.add("shake");
      var bg = $("modal"), i = 0, t = setInterval(function () { bg.style.background = i % 2 ? "" : "rgba(255,210,0,.55)"; if (++i > 6) { clearInterval(t); bg.style.background = ""; } }, 170);
      if (navigator.vibrate) navigator.vibrate([300, 150, 300, 150, 900]);
    } else $("modalHint").textContent = "💬 Текстовое уведомление крупным шрифтом";
    $("modal").hidden = false; $("modalOk").focus();
  }
  function closeModal() {
    if ($("modal").hidden) return;
    $("modal").hidden = true;
    if (shownNote) { markRead(shownNote); shownNote = 0; refreshBadge(); render(); }
  }
  $("modalOk").addEventListener("click", closeModal);
  document.addEventListener("keydown", function (e) { if (e.key === "Escape") closeModal(); });

  /* ---------------- общие кусочки ---------------- */
  function head(title, sub) { return '<div class="page-head"><h1>' + esc(title) + "</h1>" + (sub ? "<p>" + esc(sub) + "</p>" : "") + "</div>"; }
  function chipRow(items, current, action, key) {
    return '<div class="chips">' + items.map(function (it) {
      return '<button type="button" aria-pressed="' + (it[0] === current) + '" data-act="' + action + '" data-' + key + '="' + esc(it[0]) + '">' + esc(it[1]) + "</button>";
    }).join("") + "</div>";
  }
  function noteRow(n, isNew) { return '<div class="note k-' + n.kind + (isNew ? " is-new" : "") + '"><i></i><time>' + n.time + (isNew ? ' · <b class="note-new">новое</b>' : "") + "</time><p>" + esc(n.text) + "</p></div>"; }

  /* Прочитанные и очищенные уведомления помним в браузере отдельно для каждого пассажира */
  function nkey(k) { return "ovz_" + k + "_" + (ST && ST.p ? ST.p.code : "x"); }
  function nget(k) { var v = +pref(nkey(k)) || 0; return ST && v > ST.note_seq ? 0 : v; }   // сервер перезапущен – счет начался заново
  function nset(k, v) { pref(nkey(k), String(v)); }
  function visibleNotes() { var c = nget("nc"); return ST.notes.filter(function (n) { return n.id > c; }); }
  function unreadCount() { var r = nget("nr"); return visibleNotes().filter(function (n) { return n.id > r; }).length; }
  function markRead(upTo) { if (upTo > nget("nr")) nset("nr", upTo); }
  function markAllRead() { var v = visibleNotes(); if (v.length) markRead(Math.max.apply(null, v.map(function (n) { return n.id; }))); }
  function refreshBadge() { var u = unreadCount(); $("noteBadge").hidden = !u; $("noteBadge").textContent = u; }

  /* ---------------- экран: Мой рейс ---------------- */
  function scrHome() {
    var p = ST.p, f = ST.flight, r = ST.nav.route, h = head("Здравствуйте, " + p.first + "!", p.label + " · уведомления: " + p.comm_label.toLowerCase());
    var msg = "", warn = false;
    if (ST.nav.dest === "gate" && r) {
      if (!r.path || r.path.length < 2) msg = "Вы у выхода на посадку. Сотрудник выхода знает о вас.";
      else {
        msg = "До выхода " + r.meters + " м пешком" + (r.train ? " через межтерминальный поезд" : "") + ", около " + r.minutes + " мин в вашем темпе. " +
              (f.to_boarding > 0 ? "До посадки " + f.to_boarding + " мин." : "Посадка уже идет!");
        warn = f.to_boarding < r.minutes + 10;
      }
    }
    var term = D.TERMINALS[f.term];
    h += '<div class="grid-2"><div class="stack">';
    h += '<section class="card pass"><div class="pass-top"><span>' + esc(f.airline.toUpperCase()) + " · " + f.number + '</span><span class="chip-status ' + f.status + '">' + f.status + "</span></div>" +
         '<div class="pass-route"><div class="pass-city"><b>Москва</b><span>SVO</span></div><div class="pass-plane"></div><div class="pass-city"><b>' + esc(f.dest) + "</b><span>" + (f.intl ? "международный рейс" : "внутренний рейс") + "</span></div></div>" +
         '<div class="pass-cells"><div><small>ТЕРМИНАЛ</small><span class="big-tile">' + f.term + '</span></div><div><small>ВЫХОД</small><span class="big-tile">' + f.gate + "</span></div>" +
         "<div><small>ПОСАДКА</small><b>" + f.boarding + "</b></div><div><small>ВЫЛЕТ</small><b>" + f.departure + "</b></div></div>" +
         (msg ? '<p class="pass-msg' + (warn ? " warn" : "") + '">' + (warn ? "⚠ " : "") + esc(msg) + "</p>" : "") +
         '<div class="row"><button class="btn btn-accent" data-screen="nav">Открыть навигатор →</button></div>' +
         (term.open ? "" : '<p class="pass-msg">Внимание: ' + esc(term.status.toLowerCase()) + ". Маршрут показан для демонстрации.</p>") + "</section>";
    h += '<section class="card"><h3>Нужна помощь?</h3><p class="muted">Ближайший свободный сотрудник получит ваше точное место внутри терминала и сведения из профиля.</p>' +
         '<button class="btn sos-btn" data-act="sos">SOS – позвать сотрудника</button>' +
         (ST.my_sos ? '<div class="sos-state">' + (ST.my_sos.status === "new" ? "Сотрудник получил вызов" : "Сотрудник принял вызов и идет к вам") + ": " +
                      esc(ST.my_sos.staff) + " (" + esc(ST.my_sos.role) + "), примерно " + ST.my_sos.eta + " мин. Оставайтесь на месте: " + esc(ST.my_sos.place) + ".</div>" : "") + "</section>";
    var vn = visibleNotes();   // карточка видна, только пока последнее уведомление не прочитано
    if (vn.length && vn[0].id > nget("nr")) h += '<section class="card"><h3>Новое уведомление</h3>' + noteRow(vn[0], true) +
      '<div class="row"><button class="btn btn-sm" data-act="notes_read_all">Прочитать все</button><button class="btn btn-ghost btn-sm" data-screen="notes">Открыть уведомления</button></div></section>';
    h += '</div><div class="stack"><section class="card"><h3>Цифровая карта</h3><div class="qr-box">' +
         (ST.qr ? '<img alt="QR-код карты ' + p.code + '" src="' + API.qrUrl(p.code) + '">' : '<div class="qr-ph"><div><b>QR</b>pip install segno –<br>появится QR-код</div></div>') +
         '</div><div class="code">' + p.code + '</div><p class="muted" style="text-align:center;font-size:.88rem">Покажите на любом посту – сотрудник сразу увидит, как вам помочь. Тот же код записан на NFC-карте.</p></section>';
    h += '<section class="card"><h3>Мой профиль</h3><div class="kv">' +
         "<div><small>Помощь</small><b>" + esc(p.help.join(", ") || "не требуется") + "</b></div>" +
         "<div><small>Уведомления</small><b>" + esc(p.comm_label) + "</b></div>" +
         "<div><small>Средства</small><b>" + esc(p.equipment) + "</b></div>" +
         "<div><small>Откуда еду</small><b>" + esc(p.start_name) + "</b></div></div></section></div></div>";
    return h;
  }

  /* ---------------- экран: Навигатор ---------------- */
  function scrNav() {
    var p = ST.p, f = ST.flight, r = ST.nav.route, steps = ST.nav.steps;
    var h = head("Навигатор по терминалам Шереметьево", "Маршрут для профиля «" + p.label + "». Схемы терминалов упрощенные, номера выходов условные.");
    var starts = D.STARTS.map(function (s) { return [s, N[s].name.split(" (")[0]]; });
    var dests = [["gate", "Мой выход " + f.gate + " (терминал " + f.term + ")"]].concat(Object.keys(D.PLACES).map(function (k) { return [k, D.PLACES[k].label]; }));
    h += '<section class="card planner"><div><span class="label">Откуда</span>' + chipRow(starts, D.STARTS.indexOf(p.location) >= 0 ? p.location : null, "set_start", "node") + "</div>" +
         '<div><span class="label">Куда</span>' + chipRow(dests, ST.nav.dest, "set_dest", "dest") + "</div></section>";
    if (!r) return h + '<section class="card"><b>Не удалось построить доступный маршрут. Нажмите SOS на экране «Мой рейс».</b></section>';
    var v = view || N[p.location].t;
    var now = steps.length ? steps[0].text : "✓ Вы на месте: " + N[r.dest].name + ".";
    h += '<div class="nav-grid"><div class="nav-side">' +
         '<div class="now card" aria-live="polite"><span class="pl-label">Сейчас</span><p>' + esc(now) + '</p><div class="row">' +
         '<button class="btn" data-act="step"' + (steps.length ? "" : " disabled") + '>Дальше →</button><button class="btn btn-ghost" data-act="reset">↺ С начала</button></div>' +
         '<div class="row"><button class="btn btn-ghost" data-speak="1">🔊 Озвучить</button></div></div>' +
         '<div class="stats"><div class="stat card"><small>Пешком</small><b>' + r.meters + ' м</b></div><div class="stat card"><small>В пути</small><b>' + (r.minutes ? "~" + r.minutes + " мин" : "на месте") + "</b></div>" +
         '<div class="stat card"><small>Терминалы</small><b>' + r.terms.map(function (t) { return t === "S" ? "узел" : t; }).join(" → ") + "</b></div>" +
         '<div class="stat card"><small>' + (ST.nav.dest === "gate" ? "До посадки" : "Уведомления") + "</small><b>" +
         (ST.nav.dest === "gate" ? (f.to_boarding > 0 ? f.to_boarding + " мин" : "идет") : esc(p.comm_label.split(" ")[0])) + "</b></div></div>" +
         '<div class="card"><span class="pl-label">Подсказка</span><p class="muted" style="margin:0">Нажимайте «Дальше» – так в демо имитируется движение по сигналам BLE-маяков. Синяя линия – ваш маршрут, зеленый круг – цель.</p></div>' +
         "</div><div class=\"nav-main\">" +
         '<div class="card map-card"><div class="map-title"><b>Схема аэропорта</b><span class="muted">' + (r.train ? "через межтерминальный поезд" : "без пересадки на поезд") + "</span></div>" +
         overviewSVG(r, p.location, N[r.dest].t, false) + "</div>" +
         '<div class="card map-card"><div class="tabs" role="tablist">' + D.TERM_ORDER.map(function (t) {
           return '<button role="tab" aria-selected="' + (t === v) + '" data-view="' + t + '">' + (r.terms.indexOf(t) >= 0 ? '<span class="on"></span>' : "") + (t === "S" ? "Транспортный узел" : "Терминал " + t) + "</button>";
         }).join("") + "</div>";
    var tm = D.TERMINALS[v];
    h += '<div class="term-head">' + (v !== "S" ? '<span class="tile">' + v + "</span>" : "") + "<div><b>" + esc(tm.name + " · " + tm.complex) + '</b><small class="' + (tm.open ? "open" : "closed") + '">' + esc(tm.status) + "</small></div></div>" +
         '<div id="termPlan">' + planSVG(v, r.path, p.location, r.dest) + '</div><div class="legend">' + legendHTML() + "</div></div>";
    var curT = N[p.location].t, list = "";
    steps.forEach(function (s, i) {
      if (N[s.node].t !== curT) { curT = N[s.node].t; list += '<li class="term">' + esc(D.TERMINALS[curT].name.toUpperCase()) + "</li>"; }
      list += '<li class="' + s.kind + (i === 0 ? " next" : "") + '">' + esc(s.text) + "</li>";
    });
    h += '<div class="card"><h3>Маршрут по шагам</h3><ol class="steps">' + (list || '<li class="action">Вы на месте. Выберите другую точку «Откуда» или «Куда».</li>') + "</ol></div></div></div>";
    return h;
  }
  function legendHTML() {
    var h = '<span><i style="border-color:#1A56DB"></i>ваш маршрут</span>';
    Object.keys(D.EDGE_STYLE).forEach(function (k) {
      var s = D.EDGE_STYLE[k];
      h += '<span><i style="border-color:' + s.color + (s.dash ? ";border-top-style:dashed" : "") + '"></i>' + s.name + "</span>";
    });
    return h;
  }

  /* ---------------- экран: Цифровой паспорт ---------------- */
  function scrProfile() {
    if (ACC) return head("Цифровой паспорт пассажира", "Вы вошли как " + ACC.full_name + ".") +
      '<section class="card"><p>Ваш цифровой паспорт хранится в базе данных. Его данные и QR-код – в личном кабинете. Чтобы посмотреть готовых демо-пассажиров, выйдите из кабинета.</p>' +
      '<div class="row"><button class="btn" data-screen="account">Открыть личный кабинет</button><button class="btn btn-ghost" data-act="do_logout">Выйти</button></div></section>';
    var h = head("Цифровой паспорт пассажира", "Профиль заполняется один раз. Дальше его видят сотрудники на каждом посту – объяснять свои потребности заново не нужно.");
    h += '<section class="card"><h3>Готовые демо-пассажиры</h3><div class="grid-auto">' + ST.passengers.map(function (q) {
      return '<button class="card pcard' + (q.code === ST.current ? " on" : "") + '" data-act="select_passenger" data-code="' + q.code + '"><span class="tile">' + q.term + "</span><span><b>" +
             esc(q.name) + "</b><small>" + esc(q.label) + "</small><small>" + q.flight + " · выход " + q.gate + "</small></span></button>";
    }).join("") + "</div></section>";
    if (!form) form = { name: "", dtype: "", comm: "", flight: 1, start: "aex_S", help: [], equipment: "", notes: "", companion: false, consent: false, error: "" };
    var cats = Object.keys(D.CATS).map(function (k) { return [k, D.CATS[k].label]; });
    h += '<section class="card" style="margin-top:18px"><h3>Быстрый демо-профиль (без входа, в базе не сохраняется)</h3>' +
         '<div class="field"><label class="label" for="fName">Имя и фамилия</label><input id="fName" value="' + esc(form.name) + '" autocomplete="name"></div>' +
         '<div class="field"><span class="label">Особенности передвижения или восприятия</span>' + chipRow(cats, form.dtype, "f_dtype", "v") + "</div>" +
         '<div class="field"><span class="label">Как сообщать об изменениях рейса</span>' + chipRow(Object.keys(D.COMM_MODES).map(function (k) { return [k, D.COMM_MODES[k]]; }), form.comm, "f_comm", "v") + "</div>" +
         '<div class="field"><span class="label">Рейс</span>' + chipRow(D.FLIGHTS.map(function (x) { return [String(x.id), x.label]; }), String(form.flight), "f_flight", "v") + "</div>" +
         '<div class="field"><span class="label">Откуда вы приедете в аэропорт</span>' + chipRow(D.STARTS.map(function (s) { return [s, N[s].name.split(" (")[0]]; }), form.start, "f_start", "v") + "</div>" +
         '<div class="field"><span class="label">Какая помощь нужна</span><div class="checks">' + Object.keys(D.HELP_OPTIONS).map(function (k) {
           return '<label><input type="checkbox" data-help="' + k + '"' + (form.help.indexOf(k) >= 0 ? " checked" : "") + "> " + esc(D.HELP_OPTIONS[k]) + "</label>";
         }).join("") + "</div></div>" +
         '<div class="field"><label class="label" for="fEquip">Средства реабилитации (необязательно)</label><input id="fEquip" value="' + esc(form.equipment) + '" placeholder="Например: собственная коляска, собака-проводник"></div>' +
         '<div class="field"><label class="label" for="fNotes">Что еще важно знать сотрудникам (необязательно)</label><textarea id="fNotes">' + esc(form.notes) + "</textarea></div>" +
         '<label class="check"><input type="checkbox" id="fComp"' + (form.companion ? " checked" : "") + "> Со мной путешествует сопровождающий</label>" +
         '<label class="check"><input type="checkbox" id="fConsent"' + (form.consent ? " checked" : "") + "> Согласен(на) на обработку персональных данных, включая сведения о здоровье (ФЗ-152). Сотрудники видят только нужную им часть профиля.</label>" +
         '<p class="form-error">' + esc(form.error) + '</p><button class="btn" data-act="create">Создать цифровой паспорт</button></section>';
    return h;
  }
  function readForm() {
    if (!form || !$("fName")) return;
    form.name = $("fName").value; form.equipment = $("fEquip").value; form.notes = $("fNotes").value;
    form.companion = $("fComp").checked; form.consent = $("fConsent").checked;
    form.help = Array.prototype.filter.call(document.querySelectorAll("[data-help]"), function (c) { return c.checked; }).map(function (c) { return c.getAttribute("data-help"); });
  }

  /* ---------------- экран: Вход и регистрация / Личный кабинет ---------------- */
  var ACC = null;                       // профиль вошедшего пассажира (с сервера) или null
  var OPT = { regions: ["Москва", "Московская область", "Санкт-Петербург", "Другой регион России"] };
  var accTab = "reg", reg = null, lg = { phone: "", password: "", error: "" }, reattaching = false;

  function scrAccount() { return ACC ? scrCabinet() : scrAuth(); }

  function scrCabinet() {
    var h = head("Личный кабинет", "Здравствуйте, " + ACC.first_name + "! Ваш цифровой паспорт хранится в базе данных и доступен в приложении и на сайте.");
    h += '<div class="grid-2"><section class="card"><h3>Данные цифрового паспорта</h3><dl class="rows">' +
         ACC.rows.map(function (r) { return "<dt>" + esc(r[1]) + "</dt><dd>" + esc(r[2]) + "</dd>"; }).join("") + "</dl></section>";
    h += '<div class="stack"><section class="card" style="text-align:center"><h3>Цифровая карта</h3><div class="qr-box">' +
         (ST && ST.qr ? '<img alt="QR-код карты ' + ACC.code + '" src="' + API.qrUrl(ACC.code) + '">' : '<div class="qr-ph"><div><b>QR</b></div></div>') +
         '</div><div class="code">' + esc(ACC.code) + '</div><p class="muted" style="font-size:.9rem">Покажите QR-код сотруднику аэропорта: он сразу увидит, как вам помочь.</p></section>' +
         '<section class="card"><h3>Где хранятся данные</h3><p class="muted" style="margin:0">База PostgreSQL ovz_airport: профиль в таблице passengers (№ ' + ACC.passenger_id +
         '), логин и хеш пароля в accounts. Сам пароль нигде не хранится.</p></section>' +
         '<div class="row"><button class="btn btn-accent" data-screen="nav">Открыть навигатор →</button><button class="btn btn-ghost" data-act="do_logout">Выйти</button></div></div></div>';
    return h;
  }

  function newReg() {
    return { name: "", birth: "", gender: "", region: "", phone: "", email: "", dtype: "", group: "", until: "", comm: "", help: [], equip: "",
             comp: false, flight: 1, start: "aex_S", pass: "", pass2: "", consent: false, emias: false, error: "", busy: false };
  }
  function scrAuth() {
    var h = head("Вход и регистрация", "Создайте цифровой паспорт один раз: он сохранится в базе данных, и с тем же телефоном и паролем можно войти и в приложении, и на сайте.");
    h += '<div class="tabs acc-tabs" role="tablist"><button role="tab" aria-selected="' + (accTab === "reg") + '" data-act="acc_tab" data-v="reg">Регистрация</button>' +
         '<button role="tab" aria-selected="' + (accTab === "login") + '" data-act="acc_tab" data-v="login">Вход</button></div>';
    if (accTab === "login") {
      return h + '<section class="card acc-narrow"><h3>Вход в личный кабинет</h3>' +
        '<div class="field"><label for="lgPhone">Телефон</label><input id="lgPhone" type="tel" inputmode="tel" autocomplete="username" placeholder="8 925 555-00-11" value="' + esc(lg.phone) + '"></div>' +
        '<div class="field"><label for="lgPass">Пароль</label><input id="lgPass" type="password" autocomplete="current-password" value="' + esc(lg.password) + '"></div>' +
        '<p class="form-error" role="alert">' + esc(lg.error) + '</p><button class="btn" data-act="do_login">Войти</button>' +
        '<p class="hint-line">Еще нет аккаунта? <a href="#" data-act="acc_tab" data-v="reg">Зарегистрироваться</a></p></section>';
    }
    if (!reg) reg = newReg();
    var cats = Object.keys(D.CATS).map(function (k) { return [k, D.CATS[k].label]; });
    var comms = Object.keys(D.COMM_MODES).map(function (k) { return [k, D.COMM_MODES[k]]; });
    var inp = function (id, label, val, extra) { return '<div class="field' + (extra && extra.full ? " full" : "") + '"><label for="' + id + '">' + label + '</label><input id="' + id + '" value="' + esc(val) + '"' + ((extra && extra.attrs) || "") + "></div>"; };
    var opt = function (items, cur) { return items.map(function (o) { return '<option value="' + esc(o[0]) + '"' + (o[0] === cur ? " selected" : "") + ">" + esc(o[1]) + "</option>"; }).join(""); };
    h += '<section class="card"><h3>1. Личные данные</h3><div class="fgrid">' +
         inp("rName", "ФИО *", reg.name, { full: 1, attrs: ' autocomplete="name" placeholder="Фамилия Имя Отчество"' }) +
         inp("rBirth", "Дата рождения *", reg.birth, { attrs: ' type="date" min="1901-01-01"' }) +
         '<div class="field"><label for="rGender">Пол *</label><select id="rGender">' + opt([["", "– выберите –"], ["Ж", "Женский"], ["М", "Мужской"]], reg.gender) + "</select></div>" +
         '<div class="field"><label for="rRegion">Регион *</label><select id="rRegion">' + opt([["", "– выберите –"]].concat(OPT.regions.map(function (r) { return [r, r]; })), reg.region) + "</select></div>" +
         inp("rPhone", "Телефон * (это ваш логин)", reg.phone, { attrs: ' type="tel" inputmode="tel" autocomplete="tel" placeholder="8 925 555-00-11"' }) +
         inp("rEmail", "Почта (необязательно)", reg.email, { full: 1, attrs: ' type="email" autocomplete="email"' }) + "</div></section>";
    h += '<section class="card" style="margin-top:18px"><h3>2. Особенности и помощь</h3>' +
         '<div class="field"><span class="label">Особенности передвижения или восприятия *</span>' + chipRow(cats, reg.dtype, "r_dtype", "v") + "</div>" +
         '<div class="fgrid"><div class="field"><label for="rGroup">Группа инвалидности</label><select id="rGroup">' + opt([["", "нет / не указывать"], ["1", "I группа"], ["2", "II группа"], ["3", "III группа"]], reg.group) + "</select></div>" +
         inp("rUntil", "Установлена до (пусто, если бессрочно)", reg.until, { attrs: ' type="date"' }) + "</div>" +
         '<div class="field"><span class="label">Как сообщать об изменениях рейса *</span>' + chipRow(comms, reg.comm, "r_comm", "v") + "</div>" +
         '<div class="field"><span class="label">Какая помощь нужна</span><div class="checks">' + Object.keys(D.HELP_OPTIONS).map(function (k) {
           return '<label><input type="checkbox" data-rhelp="' + k + '"' + (reg.help.indexOf(k) >= 0 ? " checked" : "") + "> " + esc(D.HELP_OPTIONS[k]) + "</label>";
         }).join("") + "</div></div>" +
         inp("rEquip", "Средства реабилитации", reg.equip, { attrs: ' placeholder="Например: собственная коляска, собака-проводник"' }) +
         '<label class="check"><input type="checkbox" id="rComp"' + (reg.comp ? " checked" : "") + "> Со мной путешествует сопровождающий</label></section>";
    h += '<section class="card" style="margin-top:18px"><h3>3. Поездка в демо-версии</h3>' +
         '<div class="field"><span class="label">Рейс</span>' + chipRow(D.FLIGHTS.map(function (x) { return [String(x.id), x.label]; }), String(reg.flight), "r_flight", "v") + "</div>" +
         '<div class="field"><span class="label">Откуда вы приедете в аэропорт</span>' + chipRow(D.STARTS.map(function (s) { return [s, N[s].name.split(" (")[0]]; }), reg.start, "r_start", "v") + "</div></section>";
    h += '<section class="card" style="margin-top:18px"><h3>4. Пароль и согласие</h3><div class="fgrid">' +
         inp("rPass", "Пароль * (не короче 8 символов, буквы и цифры)", reg.pass, { attrs: ' type="password" autocomplete="new-password"' }) +
         inp("rPass2", "Повторите пароль *", reg.pass2, { attrs: ' type="password" autocomplete="new-password"' }) + "</div>" +
         '<label class="check"><input type="checkbox" id="rConsent"' + (reg.consent ? " checked" : "") + "> Согласен(на) на обработку персональных данных, включая сведения о здоровье (ФЗ-152). Сотрудники видят только нужную им часть профиля. *</label>" +
         '<label class="check"><input type="checkbox" id="rEmias"' + (reg.emias ? " checked" : "") + "> Разрешаю получать актуальные сведения об инвалидности из ЕМИАС и Федерального реестра инвалидов</label>" +
         '<p class="form-error" role="alert">' + esc(reg.error) + '</p><button class="btn" data-act="do_register"' + (reg.busy ? " disabled" : "") + ">" + (reg.busy ? "Подождите…" : "Зарегистрироваться") + "</button>" +
         '<p class="hint-line">Уже есть аккаунт? <a href="#" data-act="acc_tab" data-v="login">Войти</a>. Все данные вымышленные: не вводите настоящие сведения о здоровье.</p></section>';
    return h;
  }
  function readAcc() {
    if (ACC) return;
    if (accTab === "login" && $("lgPhone")) { lg.phone = $("lgPhone").value; lg.password = $("lgPass").value; return; }
    if (!reg || !$("rName")) return;
    reg.name = $("rName").value; reg.birth = $("rBirth").value; reg.gender = $("rGender").value; reg.region = $("rRegion").value;
    reg.phone = $("rPhone").value; reg.email = $("rEmail").value; reg.group = $("rGroup").value; reg.until = $("rUntil").value;
    reg.equip = $("rEquip").value; reg.comp = $("rComp").checked; reg.pass = $("rPass").value; reg.pass2 = $("rPass2").value;
    reg.consent = $("rConsent").checked; reg.emias = $("rEmias").checked;
    reg.help = Array.prototype.filter.call(document.querySelectorAll("[data-rhelp]"), function (c) { return c.checked; }).map(function (c) { return c.getAttribute("data-rhelp"); });
  }
  function adopt(res) {                 // вход или регистрация прошли
    API.setToken(res.token || API.token()); ACC = res.profile; reg = null; lg = { phone: "", password: "", error: "" };
    lastSig = ""; setState(res.state); go("account");
  }
  function doRegister() {
    readAcc(); reg.error = ""; reg.busy = true; render();
    var f = reg;
    API.register({ full_name: f.name, birth_date: f.birth, gender: f.gender, region: f.region, phone: f.phone, email: f.email, dtype: f.dtype,
      disability_group: f.group || null, group_valid_until: f.until, comm: f.comm, help: f.help, equipment: f.equip, companion: f.comp,
      password: f.pass, password_repeat: f.pass2, consent_pd: f.consent, consent_emias: f.emias, flight: f.flight, start: f.start })
      .then(function (res) { if (res.error) { reg.busy = false; reg.error = res.error; render(); } else adopt(res); });
  }
  function doLogin() {
    readAcc(); lg.error = "";
    API.login(lg.phone, lg.password).then(function (res) { if (res.error) { lg.error = res.error; render(); } else adopt(res); });
  }
  function doLogout() {
    API.logout().then(function (res) {
      API.setToken(null); ACC = null; accTab = "login"; lastSig = "";
      if (res && res.state) setState(res.state);
      go("account");
    });
  }
  function reattach() {                 // сервер перезапускали или состояние потерялось: возвращаем вошедшего пассажира
    if (reattaching) return;
    reattaching = true;
    API.me().then(function (res) {
      reattaching = false;
      if (res.profile) { ACC = res.profile; lastSig = ""; setState(res.state); }
      else if (res.status === 401) { API.setToken(null); ACC = null; render(); }
    });
  }
  function topAuthHTML() {
    return ACC ? '<button class="btn btn-sm" data-screen="account">👤 ' + esc(ACC.first_name) + '</button><button class="btn btn-ghost btn-sm" data-act="do_logout">Выйти</button>'
               : '<button class="btn btn-sm" data-act="acc_tab" data-v="login">Войти</button><button class="btn btn-accent btn-sm" data-act="acc_tab" data-v="reg">Регистрация</button>';
  }

  /* ---------------- экран: Уведомления ---------------- */
  /* Уведомления становятся прочитанными по кнопке «Прочитать все» (или «Понятно» во всплывающем окне). */
  function scrNotes() {
    var rd = nget("nr"), tools = (unreadCount() ? '<button class="btn btn-sm" data-act="notes_read_all">Прочитать все</button>' : "") +
                                '<button class="btn btn-ghost btn-sm" data-act="notes_clear">Очистить все</button>';
    return head("Уведомления", "Способ доставки из профиля: " + ST.p.comm_label.toLowerCase() + ". Пассажиры с ОВЗ узнают об изменениях раньше, чем обновится общее табло.") +
      '<section class="card">' + (visibleNotes().length ? '<div class="note-tools">' + tools + '</div>' + visibleNotes().map(function (n) { return noteRow(n, n.id > rd); }).join("") : '<p class="muted">Пока уведомлений нет. Попробуйте на экране «Диспетчер» сменить выход рейса ' + ST.flight.number + ".</p>") + "</section>";
  }

  /* ---------------- экран: Сотрудник ---------------- */
  function scrStaff() {
    var h = head("Рабочее место сотрудника", "Сотрудник сканирует цифровую карту пассажира и за секунды видит, как ему помочь. Каждая роль видит только свои поля (ФЗ-152).");
    h += '<section class="card"><span class="label">Кто вы</span>' + chipRow(ST.staff.map(function (s, i) { return [String(i), s.name + " · " + s.role + " · " + s.term]; }), String(ST.staff_me), "staff_select", "i") + "</section>";
    h += '<div class="grid-2" style="margin-top:18px"><div class="stack"><section class="card"><h3>Сканировать карту пассажира</h3><div class="scan"><input id="scanCode" value="' + ST.current + '" aria-label="Код карты">' +
         '<button class="btn" data-act="scan">📷 Сканировать</button></div><p class="muted" style="margin:10px 0 0;font-size:.88rem">Код подставлен из текущего пассажира. Можно ввести любой: OVZ-DEMO01 … OVZ-DEMO05.</p></section>';
    var c = ST.card;
    if (c && c.error) h += '<section class="card"><b style="color:var(--danger)">' + esc(c.error) + "</b></section>";
    else if (c) {
      h += '<section class="card"><h3>' + esc(c.name) + '</h3><p class="muted">' + esc(c.dtype) + '</p><dl class="rows">' + c.rows.map(function (r) { return "<dt>" + esc(r[0]) + "</dt><dd>" + esc(r[1]) + "</dd>"; }).join("") + "</dl>" +
           (c.hidden.length ? '<p class="muted" style="margin:14px 0 0;font-size:.88rem">🔒 Скрыто для вашей роли: ' + esc(c.hidden.join(", ")) + ".</p>" : "") + "</section>" +
           '<section class="card tips"><h3>Как помочь этому пассажиру</h3><ul>' + c.tips.map(function (t) { return "<li>" + esc(t) + "</li>"; }).join("") + "</ul></section>";
    }
    h += '</div><div class="stack"><section class="card"><h3>Вызовы SOS</h3>' + (ST.calls.length ? ST.calls.map(function (s) {
      return '<div class="call ' + s.status + '"><b>🆘 ' + esc(s.name) + "</b> · " + esc(s.dtype) + " · " + s.time + "<br>📍 " + esc(s.place) + " (" + esc(s.term) + ") – ~" + s.meters + " м от вас<br>" +
             '<span class="muted">Назначен: ' + esc(s.staff) + "</span><ul>" + s.tips.map(function (t) { return "<li>" + esc(t) + "</li>"; }).join("") + '</ul><div class="row">' +
             (s.status === "new" ? '<button class="btn btn-sm" data-act="sos_accept" data-id="' + s.id + '">Принять вызов</button>' : "") +
             '<button class="btn btn-sm" style="background:var(--ok)" data-act="sos_resolve" data-id="' + s.id + '">Помощь оказана</button></div></div>';
    }).join("") : '<p class="muted">Активных вызовов нет. Нажмите SOS на экране «Мой рейс», чтобы проверить.</p>') + "</section></div></div>";
    return h;
  }

  /* ---------------- экран: Диспетчер ---------------- */
  function scrControl() {
    var s = ST.stats, h = head("Панель диспетчера", "Имитация системы управления рейсами аэропорта. Любое изменение сразу уходит пассажирам с ОВЗ в их формате, маршруты перестраиваются сами.");
    h += '<div class="statgrid"><div class="card"><small>Цифровых паспортов</small><b>' + s.passports + '</b></div><div class="card"><small>Уведомлений</small><b>' + s.notes +
         '</b></div><div class="card"><small>Вызовов SOS</small><b>' + s.sos + '</b></div><div class="card"><small>Реакция на SOS</small><b>' + s.reaction + "</b></div></div>";
    h += '<section class="card"><h3>Рейсы</h3>' + ST.flights.map(function (f) {
      return '<div class="flight"><span class="tile">' + f.term + "</span><div><b>" + f.number + " → " + esc(f.dest) + '</b> <span class="muted">· ' + esc(f.airline) + " · вылет " + f.departure +
             " · выход " + f.gate + " · " + f.status + " · пассажиров с ОВЗ: " + f.pax + '</span></div><div class="acts"><span class="label" style="margin:0 6px 0 0">Новый выход</span>' +
             '<div class="chips">' + f.gates.map(function (g) { return '<button aria-pressed="' + (g === f.gate) + '" data-act="flight" data-fid="' + f.id + '" data-op="gate" data-gate="' + g + '">' + g + "</button>"; }).join("") + "</div>" +
             '<button class="btn btn-ghost btn-sm" data-act="flight" data-fid="' + f.id + '" data-op="delay">Задержка 30 мин</button>' +
             '<button class="btn btn-sm" style="background:var(--ok)" data-act="flight" data-fid="' + f.id + '" data-op="boarding">Посадка</button>' +
             '<button class="btn btn-danger btn-sm" data-act="flight" data-fid="' + f.id + '" data-op="cancel">Отмена</button></div></div>';
    }).join("") + "</section>";
    h += '<section class="card" style="margin-top:18px"><h3>Где сейчас пассажиры с ОВЗ</h3>' + overviewSVG(null, null, null, false, ST.counts) +
         ST.calls.map(function (c) { return '<p style="color:var(--danger);font-weight:700;margin:10px 0 0">🆘 ' + esc(c.name) + " – " + esc(c.place) + " (" + esc(c.term) + ")</p>"; }).join("") + "</section>";
    h += '<section class="card" style="margin-top:18px"><h3>Журнал доступа к профилям (ФЗ-152)</h3>' + (ST.log.length ? ST.log.map(function (l) {
      return '<div class="log"><b>' + l.time + "</b> · " + esc(l.who) + " (" + esc(l.role) + ") открыл(а) профиль «" + esc(l.pas) + "»: " + esc(l.fields) + "</div>";
    }).join("") : '<p class="muted">Пока никто не открывал профили.</p>') + "</section>";
    return h;
  }

  /* ---------------- отрисовка ---------------- */
  var SCREENS = { account: scrAccount, home: scrHome, nav: scrNav, profile: scrProfile, notes: scrNotes, staff: scrStaff, control: scrControl };
  function render() {
    if (!ST) return;
    var focusId = document.activeElement && document.activeElement.id, sel = focusId && document.activeElement.selectionStart;
    if (screen === "profile") readForm();
    if (screen === "account") readAcc();
    var scrollTop = $("view").scrollTop;
    $("topAuth").innerHTML = topAuthHTML();
    $("navAccountText").textContent = ACC ? "Личный кабинет" : "Вход и регистрация";
    $("whoName").textContent = ST.p.name;
    $("whoSub").textContent = ST.p.label + " · карта " + ST.p.code;
    Array.prototype.forEach.call(document.querySelectorAll(".side-nav button"), function (b) { b.classList.toggle("on", b.getAttribute("data-screen") === screen); });
    $("view").innerHTML = SCREENS[screen]();
    refreshBadge();
    $("view").scrollTop = scrollTop;
    if (focusId && $(focusId)) { $(focusId).focus(); try { if (sel != null) $(focusId).setSelectionRange(sel, sel); } catch (e) {} }
  }
  function go(s) { screen = s; if (s === "nav") view = null; render(); $("view").scrollTop = 0; }

  document.addEventListener("click", function (e) {
    var el = e.target.closest("[data-screen],[data-act],[data-view],[data-speak]");
    if (!el) return;
    if (el.hasAttribute("data-screen")) return go(el.getAttribute("data-screen"));
    if (el.hasAttribute("data-view")) { view = el.getAttribute("data-view"); return render(); }
    if (el.hasAttribute("data-speak")) {
      var t = ST.nav.steps.slice(0, 3).map(function (s) { return s.text; }).join(" ");
      if (!speak(t || "Вы на месте.")) alert("Озвучивание недоступно в этом окне.");
      return;
    }
    var a = el.getAttribute("data-act"), g = function (k) { return el.getAttribute("data-" + k); };
    if (a === "acc_tab") { e.preventDefault(); readAcc(); accTab = g("v"); return go("account"); }
    if (a.indexOf("r_") === 0) { readAcc(); reg.error = ""; reg[a.slice(2)] = a === "r_flight" ? +g("v") : g("v");
      if (a === "r_dtype" && !reg.comm) reg.comm = D.CATS[g("v")].comm; return render(); }
    if (a === "notes_read_all") { markAllRead(); return render(); }
    if (a === "notes_clear") { var vv = visibleNotes(); if (vv.length) nset("nc", Math.max.apply(null, vv.map(function (n) { return n.id; }))); return render(); }
    if (a === "do_register") return doRegister();
    if (a === "do_login") return doLogin();
    if (a === "do_logout") return doLogout();
    if (a.indexOf("f_") === 0) { readForm(); form.error = ""; form[a.slice(2)] = a === "f_flight" ? +g("v") : g("v");
      if (a === "f_dtype" && !form.comm) form.comm = D.CATS[g("v")].comm; return render(); }
    if (a === "create") { readForm(); var b = JSON.parse(JSON.stringify(form));
      return act("create_profile", b).then(function (res) { if (res.error) { form.error = res.error; render(); } else { form = null; go("home"); } }); }
    if (a === "scan") return act("open_card", { code: $("scanCode").value });
    if (a === "set_start" || a === "set_dest" || a === "step" || a === "reset" || a === "select_passenger") view = null;
    act(a, { node: g("node"), dest: g("dest"), code: g("code"), i: g("i"), id: g("id"), fid: g("fid"), op: g("op"), gate: g("gate") })
      .then(function () { if (a === "select_passenger") go("home"); });
  });
  document.addEventListener("keydown", function (e) { if (e.key === "Enter" && (e.target.id === "lgPhone" || e.target.id === "lgPass")) doLogin(); });
  document.addEventListener("keydown", function (e) { if (e.key === "Enter" && e.target.id === "scanCode") act("open_card", { code: e.target.value }); });

  /* ---------------- доступность ---------------- */
  var prefMem = {};   // запасное хранилище, если localStorage недоступен (приватный режим, file://)
  function pref(k, v) {
    if (v === undefined) { if (prefMem.hasOwnProperty(k)) return prefMem[k]; try { return localStorage.getItem(k); } catch (e) { return null; } }
    prefMem[k] = v; try { localStorage.setItem(k, v); } catch (e) {}
  }
  [["fontBtn", "large", document.documentElement], ["contrastBtn", "contrast", document.body]].forEach(function (x) {
    var btn = $(x[0]), cls = x[1], el = x[2];
    if (pref("ovzapp-" + cls) === "1") el.classList.add(cls);
    btn.setAttribute("aria-pressed", el.classList.contains(cls));
    btn.addEventListener("click", function () { var on = el.classList.toggle(cls); btn.setAttribute("aria-pressed", on); pref("ovzapp-" + cls, on ? "1" : "0"); render(); });
  });

  /* ---------------- запуск ---------------- */
  API.meta().then(function (d) {
    if (d.error) throw new Error(d.error);
    D = d; N = d.NODES;
    var R = window.createRenderers(D);
    overviewSVG = R.overviewSVG; planSVG = R.planSVG;
    return API.regOptions();
  }).then(function (o) {
    if (o && o.regions) OPT = o;
    return API.token() ? API.me() : null;                   // уже входили (на сайте или здесь) – возвращаем кабинет
  }).then(function (res) {
    if (res && res.profile) { ACC = res.profile; screen = "account"; return res.state; }
    if (res && res.status === 401) API.setToken(null);
    return API.state();
  }).then(function (st) { setState(st); })
    .catch(function () { $("view").innerHTML = '<section class="card"><h3>Нет связи с сервером</h3><p>Проверьте, что запущен бэкенд (контейнер backend или uvicorn).</p></section>'; });
  setInterval(function () { if (D) API.state().then(function (st) { if (st.current) setState(st); }); }, 2500);
  window.OVZ_APP = { go: go, act: act, state: function () { return ST; } };
})();
