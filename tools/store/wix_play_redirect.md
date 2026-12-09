# Wix setup for https://lunarent.gg/play

Do not publish this redirect, and do not fill `UNIVERSAL_DOWNLOAD_URL` in `scripts/share/store_links.gd`, until both store listings are public.

`APP_STORE_URL` and `PLAY_STORE_URL` are empty on purpose. Do not invent an Apple numeric ID. A Play listing URL looks like `https://play.google.com/store/apps/details?id=com.lunarentertainment.reefrun` only after that listing exists.

## After both listings are public

1. Copy the live Apple App Store URL into `APP_STORE_URL`.
2. Copy the live Google Play URL into `PLAY_STORE_URL`.
3. In the Wix dashboard for lunarent.gg, add a page whose address is `/play`.
4. Add two buttons on that page: one to the Apple URL, one to the Play URL. This is the desktop page.
5. Turn on Velo for the site. In the page's code, redirect phones before the page is shown:

```javascript
import wixLocationFrontend from 'wix-location-frontend';

$w.onReady(function () {
  const agent = navigator.userAgent || '';
  const apple = 'PASTE_THE_APP_STORE_URL';
  const play = 'PASTE_THE_PLAY_STORE_URL';
  if (/iPad|iPhone|iPod/.test(agent)) {
    wixLocationFrontend.to(apple);
    return;
  }
  if (/Android/.test(agent)) {
    wixLocationFrontend.to(play);
  }
});
```

6. Publish the Wix site.
7. Open `https://lunarent.gg/play` on an iPhone, an Android phone, and a desktop browser.
   - The iPhone must land on the Apple listing.
   - The Android phone must land on the Play listing.
   - The desktop browser must stay on the page and show both buttons.
8. Only after those three checks, set `UNIVERSAL_DOWNLOAD_URL` to `https://lunarent.gg/play`.

Until step 8, ReefRun shares the score image with no download link.
