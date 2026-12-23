// Captures the prototype's entrance at exact times and at the simulator's viewport.
// Usage: node capture-prototype.js <output folder> <pixel width> <pixel height>
const { webkit, chromium } = require('playwright');
const fs = require('fs');
const path = require('path');

const [, , out, pixelWidth, pixelHeight] = process.argv;
const scale = 3;
const viewport = { width: pixelWidth / scale, height: pixelHeight / scale };
const html = fs.readFileSync(path.join(__dirname, '../Reference/journey-readable.txt'), 'utf8');

(async () => {
  for (const [name, launch] of [['webkit', () => webkit.launch()], ['chrome', () => chromium.launch({ channel: 'chrome' })]]) {
    try {
      const browser = await launch();
      const page = await browser.newPage({ viewport, deviceScaleFactor: scale });
      // Drive the prototype's own render loop from a clock we control.
      await page.addInitScript(() => {
        window.__now = 0;
        // Browsers report an idle pointer at 0,0, which would lean the light to one side.
        window.addEventListener('pointermove', event => event.stopImmediatePropagation(), true);
        performance.now = () => window.__now;
        const real = window.requestAnimationFrame.bind(window);
        window.requestAnimationFrame = callback => real(() => callback(window.__now));
      });
      await page.setContent('<!DOCTYPE html>');
      await page.route('http://prototype.test/', route => route.fulfill({ contentType: 'text/html', body: html }));
      await page.goto('http://prototype.test/');
      await page.addStyleTag({ content: '#tryMusic{visibility:hidden}' });
      const gl = await page.evaluate(() => !!document.querySelector('#godray-canvas').getContext('webgl'));
      console.log(name, browser.version(), viewport, 'webgl', gl);
      for (const t of [0, 2, 5, 10]) {
        await page.evaluate(ms => { window.__now = ms; }, t * 1000);
        await page.waitForTimeout(700);
        await page.screenshot({ path: path.join(out, `${name}-${t}.png`) });
      }
      await browser.close();
    } catch (error) {
      console.error(name, error);
      if (name === 'webkit') process.exitCode = 1;
    }
  }
})();
