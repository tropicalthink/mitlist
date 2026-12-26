// Moving pictures (GIF, WebP) where Flutter leaves them to the engine: in every
// browser but Chromium's family. It wants the first frame at once, which no
// browser gives. So a picture is see-through until its frames come, a moment
// later, and says it has more than one, so that Flutter asks again.

import { Native } from './native.js';
import { Image, imageFromSource, newCanvas } from './surface.js';

const SOON = 40;

const sizeOf = (b) => b[0] === 0x47 // "GIF"
  ? [b[6] | b[7] << 8, b[8] | b[9] << 8]
  : [1 + (b[24] | b[25] << 8 | b[26] << 16), 1 + (b[27] | b[28] << 8 | b[29] << 16)];

class AnimatedImage extends Native {
  constructor(bytes) {
    super();
    [this.w, this.h] = sizeOf(bytes);
    this.shown = imageFromSource(newCanvas(this.w, this.h));
    this.lasts = SOON;
    this.next = 0;
    this.open(bytes, bytes[0] === 0x47 ? 'image/gif' : 'image/webp').catch(() => { this.count = 1; });
  }
  async open(bytes, type) {
    if (typeof ImageDecoder === 'function') {
      const decoder = new ImageDecoder({ data: bytes.slice(), type });
      await decoder.tracks.ready;
      await decoder.completed;
      this.decoder = decoder;
      this.count = decoder.tracks.selectedTrack.frameCount;
      return this.read();
    }
    // Stands still in a browser that cannot say what the frames are.
    this.shown = imageFromSource(await createImageBitmap(new Blob([bytes], { type })));
    this.count = 1;
  }
  async read() {
    const { image } = await this.decoder.decode({ frameIndex: this.next });
    this.ready = [imageFromSource(image), (image.duration || 100000) / 1000];
    image.close();
    this.next = (this.next + 1) % this.count;
  }
  getFrameCount() { return 2; }
  getRepetitionCount() { return -1; }
  currentFrameDuration() { return this.count === 1 && !this.ready ? 1e6 : this.lasts; }
  /// Takes the frame that is ready, if it is, and has the one after it read.
  decodeNextFrame() {
    if (this.ready) {
      [this.shown, this.lasts] = this.ready;
      this.ready = null;
      if (this.count > 1) this.read().catch(() => {});
    }
    return this.lasts;
  }
  makeImageAtCurrentFrame() { return new Image(this.shown.source, this.w, this.h); }
  width() { return this.w; }
  height() { return this.h; }
  delete() { this.decoder?.close(); super.delete(); }
}

export const animatedImage = (bytes) => new AnimatedImage(bytes);
