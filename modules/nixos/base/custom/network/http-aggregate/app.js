// Directory page for modules.http-aggregate. The data and the locale catalogs
// are embedded in index.html (generated from myvars.networking.services and
// modules.homepage's locales), so this file only renders them and stores the
// chosen language.
;(function () {
  "use strict"

  var data = JSON.parse(document.getElementById("http-aggregate-data").textContent)
  var catalogs = JSON.parse(document.getElementById("http-aggregate-i18n").textContent)
  var storageKey = "httpAggregateLang"
  var state = { lang: initialLanguage() }

  function initialLanguage() {
    var fromUrl = new URLSearchParams(window.location.search).get("lang")
    if (fromUrl && catalogs[fromUrl]) {
      return fromUrl
    }
    try {
      var stored = window.localStorage.getItem(storageKey)
      if (stored && catalogs[stored]) {
        return stored
      }
    } catch (error) {
      // Storage can be disabled; fall through to the browser preference.
    }
    var preferred = navigator.languages?.[0] || navigator.language || ""
    var short = preferred.slice(0, 2).toLowerCase()
    if (catalogs[short]) {
      return short
    }
    return catalogs[data.defaultLanguage] ? data.defaultLanguage : Object.keys(catalogs)[0]
  }

  function t(key, vars) {
    var table = catalogs[state.lang] || {}
    var text = typeof table[key] === "string" ? table[key] : key
    if (vars) {
      Object.keys(vars).forEach(function (name) {
        text = text.split("{" + name + "}").join(vars[name])
      })
    }
    return text
  }

  function escapeHtml(value) {
    return String(value)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
  }

  function noteText(service) {
    if (!service.note) {
      return ""
    }
    var key = "note." + service.note
    var table = catalogs[state.lang] || {}
    return typeof table[key] === "string" ? table[key] : ""
  }

  function languageOptions() {
    return data.languages
      .filter(function (lang) {
        return catalogs[lang]
      })
      .map(function (lang) {
        var name = catalogs[lang]["language.name"] || lang
        var selected = lang === state.lang ? " selected" : ""
        return (
          '<option value="' +
          escapeHtml(lang) +
          '"' +
          selected +
          ">" +
          escapeHtml(name) +
          "</option>"
        )
      })
      .join("")
  }

  function renderCard(service) {
    var note = noteText(service)
    return (
      '<li class="card">' +
      '<a href="' +
      escapeHtml(service.pathPrefix) +
      '/">' +
      escapeHtml(service.label) +
      "</a>" +
      (note ? "<p>" + escapeHtml(note) + "</p>" : "") +
      "<code>/" +
      escapeHtml(service.pathPrefix) +
      "/ → 127.0.0.1:" +
      escapeHtml(service.port) +
      "</code>" +
      "</li>"
    )
  }

  function render() {
    document.documentElement.lang = state.lang
    document.title = t("aggregate.title")

    var cards = data.services.map(renderCard).join("")
    var body = cards
      ? '<ul class="cards">' + cards + "</ul>"
      : '<p class="muted">' + escapeHtml(t("aggregate.empty")) + "</p>"

    document.getElementById("app").innerHTML =
      '<div class="toolbar">' +
      "<h1>" +
      escapeHtml(t("aggregate.title")) +
      "</h1>" +
      '<label class="muted">' +
      escapeHtml(t("aggregate.language")) +
      ' <select id="lang">' +
      languageOptions() +
      "</select></label>" +
      "</div>" +
      '<p class="muted">' +
      escapeHtml(t("aggregate.subtitle")) +
      "</p>" +
      body

    document.getElementById("lang").addEventListener("change", function (event) {
      state.lang = event.target.value
      try {
        window.localStorage.setItem(storageKey, state.lang)
      } catch (error) {
        // Rendering still works without persistence.
      }
      render()
    })
  }

  render()
})()
