/* Клиент REST API бэкенда. Все адреса начинаются с /api:
   в Docker их проксирует nginx в контейнер backend, без Docker – отдает сам uvicorn. */
window.OvzApi = (function () {
  "use strict";
  var BASE = "/api";
  var TOKEN_KEY = "ovz_token", CLIENT_KEY = "ovz_client", mem = {};   // те же ключи использует сайт: вход общий

  function keep(k, v) {
    try { if (v === undefined) return localStorage.getItem(k) || mem[k] || null; if (v === null) { localStorage.removeItem(k); delete mem[k]; } else localStorage.setItem(k, v); }
    catch (e) { if (v === undefined) return mem[k] || null; if (v === null) delete mem[k]; else mem[k] = v; }
  }
  function clientId() {   // у каждого браузера свое состояние на сервере (вошедший пассажир, маршрут)
    var id = keep(CLIENT_KEY);
    if (!id) { id = Math.random().toString(36).slice(2) + Date.now().toString(36); keep(CLIENT_KEY, id); }
    return id;
  }

  function request(method, path, body) {
    var opt = { method: method, headers: { "X-Client-Id": clientId() } };
    var t = keep(TOKEN_KEY);
    if (t) opt.headers.Authorization = "Bearer " + t;
    if (body !== undefined) { opt.headers["Content-Type"] = "application/json"; opt.body = JSON.stringify(body); }
    return fetch(BASE + path, opt).then(function (r) {
      return r.json().catch(function () { return {}; }).then(function (data) {
        if (r.ok) return data;
        var msg = data && data.detail;
        if (Array.isArray(msg)) msg = "Проверьте форму: некорректные данные.";
        return { error: msg || ("Ошибка сервера " + r.status), status: r.status };
      });
    }, function () { return { error: "Нет связи с сервером.", status: 0 }; });
  }
  var get = function (p) { return request("GET", p); };
  var post = function (p, b) { return request("POST", p, b || {}); };

  return {
    meta: function () { return get("/meta"); },
    state: function () { return get("/state"); },
    qrUrl: function (code) { return BASE + "/passengers/" + encodeURIComponent(code) + "/qr.svg"; },

    token: function () { return keep(TOKEN_KEY); },
    setToken: function (t) { keep(TOKEN_KEY, t); },
    regOptions: function () { return get("/registration/options"); },
    register: function (form) { return post("/auth/register", form); },
    login: function (phone, password) { return post("/auth/login", { phone: phone, password: password }); },
    me: function () { return get("/auth/me"); },
    logout: function () { return post("/auth/logout"); },

    createPassenger: function (form) { return post("/passengers", form); },
    selectPassenger: function (code) { return post("/session/passenger", { code: code }); },

    setStart: function (node) { return post("/navigation/start", { node: node }); },
    setDestination: function (dest) { return post("/navigation/destination", { dest: dest }); },
    step: function () { return post("/navigation/step"); },
    reset: function () { return post("/navigation/reset"); },

    sos: function () { return post("/sos"); },
    acceptSos: function (id) { return post("/sos/" + id + "/accept"); },
    resolveSos: function (id) { return post("/sos/" + id + "/resolve"); },
    selectStaff: function (index) { return post("/staff/select", { index: +index }); },
    scanCard: function (code) { return post("/staff/scan", { code: code || "" }); },

    flight: function (fid, op, gate) { return post("/flights/" + fid + "/" + op, op === "gate" ? { gate: gate } : {}); }
  };
})();
