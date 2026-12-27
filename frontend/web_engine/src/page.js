// What web/engine.js runs: Flutter draws with whatever the page has put here
// before it starts, and only without it fetches CanvasKit.

import { engine } from './index.js';

window.flutterCanvasKit = engine;
