/*
 * Reveals the "Download" buttons only once a signed release actually exists.
 *
 * The page ships with build-from-source as its default content and every download element hidden.
 * This asks GitHub for the latest published release; if it has a .dmg asset, the elements marked
 * [data-release] are filled in and shown. No release (404), a rate limit, an offline visitor or no
 * JavaScript all leave the page exactly as shipped, so it can never point at a file that isn't there.
 */
(function () {
  var API = "https://api.github.com/repos/nelitow/ultrabass9000/releases/latest";

  function show(release, dmg) {
    var version = String(release.tag_name || "").replace(/^v/, "");
    document.querySelectorAll("[data-release-link]").forEach(function (el) {
      el.setAttribute("href", dmg.browser_download_url);
    });
    document.querySelectorAll("[data-release-page]").forEach(function (el) {
      el.setAttribute("href", release.html_url);
    });
    document.querySelectorAll("[data-release-version]").forEach(function (el) {
      el.textContent = version;
    });
    document.querySelectorAll("[data-release]").forEach(function (el) {
      el.hidden = false;
    });
    document.querySelectorAll("[data-no-release]").forEach(function (el) {
      el.hidden = true;
    });
  }

  if (!window.fetch) return;
  fetch(API, { headers: { Accept: "application/vnd.github+json" } })
    .then(function (response) { return response.ok ? response.json() : null; })
    .then(function (release) {
      if (!release || release.draft || release.prerelease) return;
      var dmg = (release.assets || []).filter(function (asset) {
        return /\.dmg$/i.test(asset.name);
      })[0];
      if (dmg) show(release, dmg);
    })
    .catch(function () { /* keep the shipped, build-from-source page */ });
})();
